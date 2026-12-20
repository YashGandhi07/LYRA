"""Registration accepts every valid address shape and provider (iCloud, Gmail, Outlook, universities, businesses, international domains), and refuses malformed ones."""
import pytest
from app import services
ADDR = ["someone@icloud.com", "someone@me.com", "someone@mac.com", "Some.One+lyra@Gmail.com", "someone@googlemail.com",
        "someone@outlook.com", "someone@hotmail.co.uk", "someone@live.ca", "someone@yahoo.com", "someone@proton.me",
        "first.last@mail.utoronto.ca", "student123@uwaterloo.ca", "someone@cs.stanford.edu", "o'brien@company.co",
        "first_last@sub.dept.business-name.com", "a@b.io", "someone@münchen.de", "  Padded@Outlook.com  ", "someone@company.travel"]
BAD = ["no-at-sign", "two@@signs.com", "someone@", "@domain.com", "someone@domain", "some one@domain.com"]
@pytest.mark.parametrize("a", ADDR)
def test_ok(client, a):
    r = client.post("/v1/auth/email", json={"email": a}); assert r.status_code == 202, (a, r.text)
    assert services.SENT[-1][0] == a.strip().lower() or "xn--" in services.SENT[-1][0] or "ü" in services.SENT[-1][0], services.SENT[-1]
@pytest.mark.parametrize("a", BAD)
def test_bad(client, a):
    assert client.post("/v1/auth/email", json={"email": a}).status_code == 422


def test_resend_replaces_the_old_code(client):
    a = "resend.check@icloud.com"
    client.post("/v1/auth/email", json={"email": a}); first = services.SENT[-1][2]
    client.post("/v1/auth/email", json={"email": a}); second = services.SENT[-1][2]
    dev = {"name": "iPhone"}
    if first != second:
        assert client.post("/v1/auth/email/verify", json={"email": a, "code": first, "device": dev}).status_code == 400
    assert client.post("/v1/auth/email/verify", json={"email": a, "code": second, "device": dev}).status_code == 200


def test_resend_is_rate_limited(client):
    a = "limit.check@outlook.com"
    codes = [client.post("/v1/auth/email", json={"email": a}).status_code for _ in range(6)]
    assert codes[:5] == [202] * 5 and codes[5] == 429


def test_sent_message_headers():
    from app import emails
    m = emails.build(emails.code_email("login", "123456", 10), "LYRA <sender@gmail.com>", "x@icloud.com")
    assert m["Message-ID"].endswith("@gmail.com>") and m["Date"] and m["Auto-Submitted"] == "auto-generated"
    assert m.get_body(("plain",)) is not None and m.get_body(("html",)) is not None
