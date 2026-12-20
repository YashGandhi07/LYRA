"""Administrator access, tenant isolation of the encrypted vault, the append-only audit log, and suspension."""
import base64
import os
import secrets
import uuid

import pyotp
import pytest
from sqlalchemy import create_engine, text

from .conftest import OWNER, bearer


def promote(email):
    e = create_engine(OWNER, isolation_level="AUTOCOMMIT")
    with e.connect() as c:
        c.execute(text("update users set role = 'admin' where email = :e"), {"e": email})
    e.dispose()


def with_mfa(client, tokens):
    s = client.post("/v1/me/mfa/setup", headers=bearer(tokens)).json()
    r = client.post("/v1/me/mfa/confirm", headers=bearer(tokens), json={"code": pyotp.TOTP(s["secret"]).now()})
    assert r.status_code == 200, r.text
    return s["secret"]


@pytest.fixture
def admin(client, account):
    email, pw, t = account("owner@example.com")
    promote(email)
    with_mfa(client, t)
    return t


def test_customers_are_refused(client, account):
    _, _, t = account()
    for method, path in [("GET", "/v1/admin/health"), ("GET", "/v1/admin/accounts"), ("GET", "/v1/admin/events"),
                         ("GET", "/v1/admin/audit"), ("GET", "/v1/admin/settings")]:
        assert client.request(method, path, headers=bearer(t)).status_code == 403
    assert client.get("/v1/admin/health").status_code == 401


def test_admin_needs_second_factor(client, account):
    email, _, t = account("owner@example.com")
    promote(email)
    r = client.get("/v1/admin/health", headers=bearer(t))
    assert r.status_code == 403 and r.json()["detail"] == "admin_mfa_required"


def test_admin_session_without_fresh_mfa_is_refused(client, account):
    """Two-factor on for the account, but this session never proved it: refused."""
    email, pw, t = account("owner@example.com")
    promote(email)
    with_mfa(client, t)
    other = client.post("/v1/auth/login", json={"email": email, "password": pw, "device": {"name": "Mac"}}).json()
    assert other.get("mfa_required")          # password alone can't even start a session now


def test_admin_sees_metadata_never_secrets(client, account, admin):
    account("customer@example.com")
    rows = client.get("/v1/admin/accounts", headers=bearer(admin)).json()
    assert {r["email"] for r in rows} == {"owner@example.com", "customer@example.com"}
    blob = str(rows)
    for secret_field in ("password", "mfa_secret", "preferences", "refresh", "code_hash", "argon2"):
        assert secret_field not in blob
    h = client.get("/v1/admin/health", headers=bearer(admin)).json()
    assert h["database"] is True and h["accounts"] == 2 and h["two_factor"] == 1


def test_suspend_signs_out_and_blocks(client, account, admin):
    email, pw, t = account("customer@example.com")
    uid = next(r["id"] for r in client.get("/v1/admin/accounts", headers=bearer(admin)).json() if r["email"] == email)
    r = client.post(f"/v1/admin/accounts/{uid}/suspend", headers=bearer(admin), json={"reason": "abuse report"})
    assert r.status_code == 200 and r.json()["sessions_revoked"] == 1
    assert client.get("/v1/me", headers=bearer(t)).status_code == 401
    assert client.post("/v1/auth/login", json={"email": email, "password": pw, "device": {"name": "x"}}).status_code == 403
    client.post(f"/v1/admin/accounts/{uid}/reinstate", headers=bearer(admin), json={"reason": "resolved"})
    assert client.post("/v1/auth/login", json={"email": email, "password": pw, "device": {"name": "x"}}).status_code == 200
    actions = [a["action"] for a in client.get("/v1/admin/audit", headers=bearer(admin)).json()]
    assert actions[:2] == ["account_reinstated", "account_suspended"]


def test_admin_cannot_suspend_self(client, admin):
    me = client.get("/v1/me", headers=bearer(admin)).json()
    assert client.post(f"/v1/admin/accounts/{me['id']}/suspend", headers=bearer(admin), json={"reason": "test"}).status_code == 400


def test_registration_switch(client, admin):
    client.patch("/v1/admin/settings", headers=bearer(admin), json={"registration_open": False, "maintenance_notice": "Upgrade at 9"})
    assert client.get("/v1/status").json() == {"registration_open": False, "maintenance_notice": "Upgrade at 9"}
    assert client.post("/v1/auth/email", json={"email": "new@example.net"}).status_code == 403
    assert client.post("/v1/auth/email", json={"email": "owner@example.com"}).status_code == 202   # existing accounts still sign in


def test_audit_log_is_append_only(client, admin):
    client.patch("/v1/admin/settings", headers=bearer(admin), json={"registration_open": True})
    app_engine = create_engine(os.environ["LYRA_DATABASE_URL"])
    with app_engine.connect() as c:
        with pytest.raises(Exception):
            c.execute(text("update admin_audit set action = 'x'")); c.commit()
        c.rollback()
        with pytest.raises(Exception):
            c.execute(text("delete from admin_audit")); c.commit()
    app_engine.dispose()


def blob(n=64):
    return base64.b64encode(secrets.token_bytes(n)).decode()


def test_vault_isolation_and_versions(client, account):
    _, _, a = account("a@example.com")
    _, _, b = account("b@example.com")
    item = str(uuid.uuid4())
    r = client.put(f"/v1/vault/{item}", headers=bearer(a), json={"kind": "note", "ciphertext": blob(), "version": 0})
    assert r.status_code == 200 and r.json()["version"] == 1
    assert client.get("/v1/vault", headers=bearer(b)).json() == []                     # another customer sees nothing
    assert client.put(f"/v1/vault/{item}", headers=bearer(b), json={"kind": "note", "ciphertext": blob(), "version": 1}).status_code == 409
    assert client.put(f"/v1/vault/{item}", headers=bearer(b), json={"kind": "note", "ciphertext": blob(), "version": 0}).status_code == 409
    assert client.put(f"/v1/vault/{item}", headers=bearer(a), json={"kind": "note", "ciphertext": blob(), "version": 0}).status_code == 409
    assert client.put(f"/v1/vault/{item}", headers=bearer(a), json={"kind": "note", "ciphertext": blob(), "version": 1}).json()["version"] == 2
    assert len(client.get("/v1/vault", headers=bearer(a)).json()) == 1


def test_vault_refuses_payment_credentials_and_plain_sizes(client, account):
    _, _, a = account()
    for kind in ("cvv", "pin", "pan", "bank_password"):
        assert client.put(f"/v1/vault/{uuid.uuid4()}", headers=bearer(a), json={"kind": kind, "ciphertext": blob(), "version": 0}).status_code == 422
    assert client.put(f"/v1/vault/{uuid.uuid4()}", headers=bearer(a), json={"kind": "note", "ciphertext": blob(8), "version": 0}).status_code == 422


def test_admin_role_cannot_read_vault_even_in_the_database(client, account):
    _, _, a = account()
    client.put(f"/v1/vault/{uuid.uuid4()}", headers=bearer(a), json={"kind": "note", "ciphertext": blob(), "version": 0})
    app_engine = create_engine(os.environ["LYRA_DATABASE_URL"])
    with app_engine.connect() as c:
        c.execute(text("select set_config('app.admin', 'on', false)"))
        assert c.execute(text("select count(*) from vault_items")).scalar() == 0
        assert c.execute(text("select count(*) from users")).scalar() == 1             # metadata visible, vault not
    app_engine.dispose()
