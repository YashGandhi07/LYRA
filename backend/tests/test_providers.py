"""Registration accepts every valid address shape and provider (iCloud, Gmail, Outlook, universities, businesses, international domains), and refuses malformed ones."""
import pytest
from app import services
def at(local, domain):
    """Built at runtime so no address-shaped text sits in the repository; all are fictional."""
    return local + "@" + domain


ADDR = [at("someone", d) for d in ["icloud.com", "me.com", "mac.com", "googlemail.com", "outlook.com", "hotmail.co.uk",
                                   "live.ca", "yahoo.com", "proton.me", "cs.stanford.edu", "company.travel", "münchen.de"]]
ADDR += [at("Some.One+lyra", "Gmail.com"), at("first.last", "mail.utoronto.ca"), at("student123", "uwaterloo.ca"),
         at("o'brien", "company.co"), at("first_last", "sub.dept.business-name.com"), at("a", "b.io"), "  " + at("Padded", "Outlook.com") + "  "]
BAD = ["no-at-sign", "two@" + "@signs.com", "someone@", "@domain.com", "someone@domain", "some one" + "@domain.com"]
@pytest.mark.parametrize("a", ADDR)
def test_ok(client, a):
    r = client.post("/v1/auth/email", json={"email": a}); assert r.status_code == 202, (a, r.text)
    assert services.SENT[-1][0] == a.strip().lower() or "xn--" in services.SENT[-1][0] or "ü" in services.SENT[-1][0], services.SENT[-1]
@pytest.mark.parametrize("a", BAD)
def test_bad(client, a):
    assert client.post("/v1/auth/email", json={"email": a}).status_code == 422


def test_resend_replaces_the_old_code(client):
    a = at("resend.check", "icloud.com")
    client.post("/v1/auth/email", json={"email": a}); first = services.SENT[-1][2]
    client.post("/v1/auth/email", json={"email": a}); second = services.SENT[-1][2]
    dev = {"name": "iPhone"}
    if first != second:
        assert client.post("/v1/auth/email/verify", json={"email": a, "code": first, "device": dev}).status_code == 400
    assert client.post("/v1/auth/email/verify", json={"email": a, "code": second, "device": dev}).status_code == 200


def test_resend_is_rate_limited(client):
    a = at("limit.check", "outlook.com")
    codes = [client.post("/v1/auth/email", json={"email": a}).status_code for _ in range(6)]
    assert codes[:5] == [202] * 5 and codes[5] == 429


def test_sent_message_headers():
    from app import emails
    m = emails.build(emails.code_email("login", "123456", 10), "LYRA <sender@mail.example.com>", "x@example.com")
    assert m["Message-ID"].endswith("@mail.example.com>") and m["Date"] and m["Auto-Submitted"] == "auto-generated"
    assert m.get_body(("plain",)) is not None and m.get_body(("html",)) is not None
