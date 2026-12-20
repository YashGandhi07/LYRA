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
