from datetime import UTC, datetime, timedelta

import jwt
import pyotp
from cryptography.hazmat.primitives.asymmetric import rsa
from sqlalchemy import create_engine, text

from app import services
from app.config import settings

from .conftest import APP, bearer, last_code


def test_health(client):
    assert client.get("/healthz").json() == {"status": "ok"}


def test_register_verify_and_profile(client, account):
    _, _, tokens = account()
    me = client.get("/v1/me", headers=bearer(tokens)).json()
    assert me["email"] == "yash@example.com" and me["email_verified"] and me["display_name"] == "Yash Gandhi"
    assert "password_hash" not in me and "mfa_secret" not in me


def test_register_does_not_reveal_existing_accounts(client, account):
    account()
    r = client.post("/v1/auth/register", json={"email": "Yash@Example.com", "password": "another long password"})
    assert r.status_code == 202 and r.json() == {"status": "accepted", "detail": "If that address can be used, we've emailed it a code."}
    assert client.post("/v1/auth/login", json={"email": "yash@example.com", "password": "correct horse battery"}).status_code == 200


def test_weak_passwords_refused(client):
    for pw in ("short", "password123", "yashgandhi-secret"):
        assert client.post("/v1/auth/register", json={"email": "yashgandhi@example.com", "password": pw}).status_code == 422


def test_login_rules(client, account):
    account()
    assert client.post("/v1/auth/login", json={"email": "yash@example.com", "password": "wrong password!"}).status_code == 401
    assert client.post("/v1/auth/login", json={"email": "nobody@example.com", "password": "wrong password!"}).status_code == 401
    client.post("/v1/auth/register", json={"email": "new@example.com", "password": "a perfectly fine one"})
    assert client.post("/v1/auth/login", json={"email": "new@example.com", "password": "a perfectly fine one"}).status_code == 403


def test_passwordless_code(client, account):
    account()
    client.post("/v1/auth/code", json={"email": "yash@example.com", "purpose": "login"})
    r = client.post("/v1/auth/login/code", json={"email": "yash@example.com", "code": last_code("yash@example.com", "login")})
    assert r.status_code == 200 and r.json()["access_token"]
    # each code works once
    assert client.post("/v1/auth/login/code", json={"email": "yash@example.com", "code": last_code("yash@example.com", "login")}).status_code == 400


def test_code_dies_after_five_wrong_guesses(client, account):
    account()
    client.post("/v1/auth/code", json={"email": "yash@example.com", "purpose": "login"})
    good = last_code("yash@example.com", "login")
    bad = "000000" if good != "000000" else "111111"
    for _ in range(5):
        assert client.post("/v1/auth/login/code", json={"email": "yash@example.com", "code": bad}).status_code == 400
    assert client.post("/v1/auth/login/code", json={"email": "yash@example.com", "code": good}).status_code == 400


def test_refresh_rotation_and_reuse_detection(client, account):
    _, _, t = account()
    r = client.post("/v1/auth/refresh", json={"refresh_token": t["refresh_token"]})
    assert r.status_code == 200
    t2 = r.json()
    assert t2["refresh_token"] != t["refresh_token"]
    # the old token again: treated as stolen, the whole session ends
    assert client.post("/v1/auth/refresh", json={"refresh_token": t["refresh_token"]}).status_code == 401
    assert client.post("/v1/auth/refresh", json={"refresh_token": t2["refresh_token"]}).status_code == 401
    assert client.get("/v1/me", headers=bearer(t2)).status_code == 401


def test_logout_ends_session_immediately(client, account):
    _, _, t = account()
    assert client.post("/v1/auth/logout", headers=bearer(t)).status_code == 204
    assert client.get("/v1/me", headers=bearer(t)).status_code == 401


def test_devices_list_and_revoke(client, account):
    email, pw, phone = account(device="iPhone")
    mac = client.post("/v1/auth/login", json={"email": email, "password": pw, "device": {"name": "Mac", "platform": "macos"}}).json()
    devices = client.get("/v1/me/sessions", headers=bearer(phone)).json()
    assert {d["device_name"] for d in devices} == {"iPhone", "Mac"}
    mac_id = next(d["id"] for d in devices if d["device_name"] == "Mac")
    assert client.delete(f"/v1/me/sessions/{mac_id}", headers=bearer(phone)).status_code == 204
    assert client.get("/v1/me", headers=bearer(mac)).status_code == 401
    assert client.get("/v1/me", headers=bearer(phone)).status_code == 200


def test_cannot_touch_another_customers_session(client, account):
    _, _, a = account("a@example.com")
    _, _, b = account("b@example.com")
    assert client.delete(f"/v1/me/sessions/{b['session_id']}", headers=bearer(a)).status_code == 404
    assert client.get("/v1/me", headers=bearer(b)).status_code == 200


def test_row_level_security_in_the_database(client, account):
    _, _, a = account("a@example.com")
    account("b@example.com")
    uid = client.get("/v1/me", headers=bearer(a)).json()["id"]
    with create_engine(APP).connect() as c:
        assert c.execute(text("select count(*) from users")).scalar() == 0          # no scope: nothing visible
        c.execute(text("select set_config('app.user_id', :u, false)"), {"u": uid})
        assert c.execute(text("select count(*) from users")).scalar() == 1
        assert c.execute(text("select count(*) from sessions")).scalar() == 1
        assert c.execute(text("update users set display_name = 'x' where email = 'b@example.com'")).rowcount == 0


def _otp(secret: str, offset: int = 0) -> str:
    return pyotp.TOTP(secret).generate_otp(int(datetime.now(UTC).timestamp()) // 30 + offset)


def test_two_factor_and_recovery_codes(client, account):
    email, pw, t = account()
    secret = client.post("/v1/me/mfa/setup", headers=bearer(t)).json()["secret"]
    assert client.post("/v1/me/mfa/confirm", headers=bearer(t), json={"code": "123456" if _otp(secret) != "123456" else "654321"}).status_code == 400
    codes = client.post("/v1/me/mfa/confirm", headers=bearer(t), json={"code": _otp(secret)}).json()["recovery_codes"]
    assert len(codes) == 10

    step1 = client.post("/v1/auth/login", json={"email": email, "password": pw}).json()
    assert step1["mfa_required"] and "access_token" not in step1
    # the code used to switch it on can't be replayed
    assert client.post("/v1/auth/mfa", json={"mfa_token": step1["mfa_token"], "code": _otp(secret)}).status_code == 401
    assert client.post("/v1/auth/mfa", json={"mfa_token": step1["mfa_token"], "code": _otp(secret, 1)}).status_code == 200

    step2 = client.post("/v1/auth/login", json={"email": email, "password": pw}).json()
    assert client.post("/v1/auth/mfa", json={"mfa_token": step2["mfa_token"], "code": codes[0]}).status_code == 200
    step3 = client.post("/v1/auth/login", json={"email": email, "password": pw}).json()
    assert client.post("/v1/auth/mfa", json={"mfa_token": step3["mfa_token"], "code": codes[0]}).status_code == 401
    # passwordless codes also stop at the second factor
    client.post("/v1/auth/code", json={"email": email, "purpose": "login"})
    assert client.post("/v1/auth/login/code", json={"email": email, "code": last_code(email, "login")}).json()["mfa_required"]


def test_password_reset_signs_out_everywhere(client, account):
    email, _, t = account()
    client.post("/v1/auth/code", json={"email": email, "purpose": "reset_password"})
    r = client.post("/v1/auth/reset-password", json={"email": email, "code": last_code(email, "reset_password"), "new_password": "a brand new passphrase"})
    assert r.status_code == 200
    assert client.get("/v1/me", headers=bearer(t)).status_code == 401
    assert client.post("/v1/auth/login", json={"email": email, "password": "a brand new passphrase"}).status_code == 200


def test_change_password_keeps_this_device_only(client, account):
    email, pw, phone = account()
    mac = client.post("/v1/auth/login", json={"email": email, "password": pw}).json()
    assert client.post("/v1/me/password", headers=bearer(phone), json={"current_password": "nope nope nope", "new_password": "x" * 12}).status_code == 400
    assert client.post("/v1/me/password", headers=bearer(phone), json={"current_password": pw, "new_password": "another good passphrase"}).status_code == 200
    assert client.get("/v1/me", headers=bearer(phone)).status_code == 200
    assert client.get("/v1/me", headers=bearer(mac)).status_code == 401


def test_preferences_and_export(client, account):
    _, _, t = account()
    prefs = {"theme": "executive", "appearance": "auto", "accent": "champagne", "home_background": "toronto"}
    assert client.patch("/v1/me", headers=bearer(t), json={"preferences": prefs}).json()["preferences"] == prefs
    assert client.patch("/v1/me", headers=bearer(t), json={"preferences": {"x": "y" * 9000}}).status_code == 422
    dump = client.get("/v1/me/export", headers=bearer(t)).text
    assert "executive" in dump and "hash" not in dump and "secret" not in dump


def test_delete_account(client, account):
    email, pw, t = account()
    assert client.request("DELETE", "/v1/me", headers=bearer(t), json={"confirm": "yes", "password": pw}).status_code == 400
    assert client.request("DELETE", "/v1/me", headers=bearer(t), json={"confirm": "DELETE", "password": "wrong one!"}).status_code == 400
    assert client.request("DELETE", "/v1/me", headers=bearer(t), json={"confirm": "DELETE", "password": pw}).status_code == 204
    assert client.get("/v1/me", headers=bearer(t)).status_code == 401
    assert client.post("/v1/auth/login", json={"email": email, "password": pw}).status_code == 401


def test_rate_limit(client, account):
    account()
    codes = [client.post("/v1/auth/login", json={"email": "yash@example.com", "password": "wrong password!"}).status_code for _ in range(11)]
    assert codes[:10] == [401] * 10 and codes[10] == 429


def test_oversized_body_and_headers(client):
    r = client.post("/v1/auth/login", content=b"x" * 70000, headers={"content-type": "application/json"})
    assert r.status_code == 413
    h = client.get("/healthz").headers
    assert h["cache-control"] == "no-store" and h["x-frame-options"] == "DENY"


def test_forged_access_token_refused(client, account):
    _, _, t = account()
    claims = jwt.decode(t["access_token"], options={"verify_signature": False})
    forged = jwt.encode(claims, "not-the-secret-not-the-secret-123456", algorithm="HS256")
    assert client.get("/v1/me", headers={"Authorization": f"Bearer {forged}"}).status_code == 401
    none_alg = jwt.encode(claims, None, algorithm="none")
    assert client.get("/v1/me", headers={"Authorization": f"Bearer {none_alg}"}).status_code == 401


def _apple_token(key, **over):
    now = datetime.now(UTC)
    claims = {"iss": settings().apple_issuer, "aud": settings().apple_audience, "sub": "001234.abc", "iat": now,
              "exp": now + timedelta(minutes=5), "email": "yash@example.com", "email_verified": "true"} | over
    return jwt.encode(claims, key, algorithm="RS256")


def test_sign_in_with_apple(client, account, monkeypatch):
    key = rsa.generate_private_key(public_exponent=65537, key_size=2048)
    monkeypatch.setattr(services, "apple_key", lambda token: key.public_key())
    r = client.post("/v1/auth/apple", json={"identity_token": _apple_token(key), "display_name": "Yash Gandhi"})
    assert r.status_code == 200
    me = client.get("/v1/me", headers=bearer(r.json())).json()
    assert me["apple_linked"] and me["email"] == "yash@example.com"
    again = client.post("/v1/auth/apple", json={"identity_token": _apple_token(key)}).json()
    assert client.get("/v1/me", headers=bearer(again)).json()["id"] == me["id"]
    assert client.post("/v1/auth/apple", json={"identity_token": _apple_token(key, aud="someone.else")}).status_code == 401
    other = rsa.generate_private_key(public_exponent=65537, key_size=2048)
    assert client.post("/v1/auth/apple", json={"identity_token": _apple_token(other)}).status_code == 401


def test_apple_does_not_take_over_an_existing_email(client, account, monkeypatch):
    account("taken@example.com")
    key = rsa.generate_private_key(public_exponent=65537, key_size=2048)
    monkeypatch.setattr(services, "apple_key", lambda token: key.public_key())
    r = client.post("/v1/auth/apple", json={"identity_token": _apple_token(key, sub="999.x", email="taken@example.com")})
    me = client.get("/v1/me", headers=bearer(r.json())).json()
    assert me["email"] is None


def test_email_first_creates_then_signs_in(client):
    r = client.post("/v1/auth/email", json={"email": "first@example.com"})
    assert r.status_code == 202
    t = client.post("/v1/auth/email/verify", json={"email": "first@example.com", "code": last_code("first@example.com", "verify_email")}).json()
    me = client.get("/v1/me", headers=bearer(t)).json()
    assert me["email_verified"] and not me["has_password"]
    # second time: a sign-in code, same answer
    assert client.post("/v1/auth/email", json={"email": "first@example.com"}).json() == r.json()
    t2 = client.post("/v1/auth/email/verify", json={"email": "first@example.com", "code": last_code("first@example.com", "login")})
    assert t2.status_code == 200
    # a passwordless account can add a password, then sign in with it
    assert client.post("/v1/me/password", headers=bearer(t), json={"new_password": "added later passphrase"}).status_code == 200
    assert client.post("/v1/auth/login", json={"email": "first@example.com", "password": "added later passphrase"}).status_code == 200


def test_register_cannot_set_password_on_someone_elses_passwordless_account(client):
    client.post("/v1/auth/email", json={"email": "owner@example.com"})
    client.post("/v1/auth/email/verify", json={"email": "owner@example.com", "code": last_code("owner@example.com", "verify_email")})
    client.post("/v1/auth/register", json={"email": "owner@example.com", "password": "attacker passphrase"})
    assert client.post("/v1/auth/login", json={"email": "owner@example.com", "password": "attacker passphrase"}).status_code == 401


def test_email_verify_wrong_code(client):
    client.post("/v1/auth/email", json={"email": "x@example.com"})
    good = last_code("x@example.com", "verify_email")
    assert client.post("/v1/auth/email/verify", json={"email": "x@example.com", "code": "000000" if good != "000000" else "111111"}).status_code == 400
