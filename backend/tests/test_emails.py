from app import emails, services

from .conftest import bearer, last_code


def subjects(to):
    return [s for e, s in services.NOTICES if e == to]


def test_welcome_then_sign_in_alerts(client, account):
    email, pw, t = account()
    assert subjects(email) == ["Welcome to LYRA"]
    client.post("/v1/auth/login", json={"email": email, "password": pw, "device": {"name": "Mac"}})
    assert subjects(email)[-1] == "New sign-in to LYRA"


def test_security_emails(client, account):
    email, pw, t = account()
    client.post("/v1/me/password", headers=bearer(t), json={"current_password": pw, "new_password": "a fresh passphrase here"})
    assert "Your LYRA password was changed" in subjects(email)
    client.request("DELETE", "/v1/me", headers=bearer(t), json={"confirm": "DELETE", "password": "a fresh passphrase here"})
    assert subjects(email)[-1] == "Your LYRA account was deleted"


def test_templates_escape_and_personalise():
    e = emails.code_email("verify_email", "123456", 10, "<script>Yash</script> Gandhi")
    assert "<script>" not in e.html and "Hello &lt;script&gt;Yash&lt;/script&gt;," in e.html
    assert "cid:lyra-star" in e.html and "prefers-color-scheme: dark" in e.html
    assert "123456" not in e.subject and "123456" in e.text
    assert emails.welcome_email(None).text.startswith("Hello,")
    for kind in emails.ALERTS:
        a = emails.alert_email(kind, "Yash Gandhi", "iPhone")
        assert a.html.startswith("<!DOCTYPE html>") and "Hello Yash," in a.text


def test_resend_payload_keeps_branding():
    p = services.resend_payload(emails.code_email("verify_email", "123456", 10, "Yash"), "LYRA <hello@example.com>", "a@example.com")
    assert p["to"] == ["a@example.com"] and "cid:lyra-star" in p["html"] and p["text"].startswith("Hello Yash,")
    assert p["attachments"][0]["content_id"] == "lyra-star" and p["attachments"][0]["content"]


def test_resend_request(monkeypatch):
    import json
    import urllib.request
    seen = {}
    class R:
        status = 200
        def __enter__(self): return self
        def __exit__(self, *a): pass
    def fake(req, timeout):
        seen["auth"], seen["url"], seen["body"] = req.get_header("Authorization"), req.full_url, json.loads(req.data)
        return R()
    monkeypatch.setattr(urllib.request, "urlopen", fake)
    services.send_resend(emails.welcome_email("Yash"), "LYRA <hello@example.com>", "a@example.org", "re_test_key")
    assert seen["auth"] == "Bearer re_test_key" and seen["url"] == services.RESEND_URL and seen["body"]["subject"] == "Welcome to LYRA"


def test_production_needs_resend_key():
    import pytest
    from app.config import Settings
    with pytest.raises(ValueError):
        Settings(env="production", email_backend="resend", database_url="postgresql://x", jwt_secret="x" * 40,
                 data_key="x" * 44, hmac_key="x" * 40)
