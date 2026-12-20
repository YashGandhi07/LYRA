"""Email delivery, rate limits, one-time codes, the security log, Apple identity tokens and session issue."""
import logging
import smtplib
import uuid
from datetime import timedelta
from email.message import EmailMessage

import jwt
from fastapi import HTTPException, Request
from sqlalchemy import select, text, update
from sqlalchemy.orm import Session

from . import emails
from . import security as sec
from .config import settings
from .db import scoped
from .models import AuthEvent, DeviceSession, User, VerificationCode

log = logging.getLogger("lyra")
SENT: list[tuple[str, str, str]] = []        # memory backend (tests only): (email, purpose, code)

NOTICES: list[tuple[str, str]] = []      # memory backend (tests only): (email, subject) of non-code emails


def deliver(to: str, mail: "emails.Email") -> None:
    """Sends one email: HTML with the star inline, plus the plain-text part."""
    cfg = settings()
    if cfg.email_backend == "memory":
        return
    if cfg.email_backend == "console":
        log.warning("development email to %s***: %s", to[:2], mail.subject)
        return
    if cfg.email_backend == "resend":
        return send_resend(mail, cfg.email_from, to, cfg.resend_api_key)
    msg = emails.build(mail, cfg.smtp_from, to)
    with smtplib.SMTP(cfg.smtp_host, cfg.smtp_port, timeout=15) as s:
        s.starttls()
        if cfg.smtp_user:
            s.login(cfg.smtp_user, cfg.smtp_password)
        s.send_message(msg)


RESEND_URL = "https://api.resend.com/emails"


def resend_payload(mail: "emails.Email", sender: str, to: str) -> dict:
    import base64
    return {"from": sender, "to": [to], "subject": mail.subject, "html": mail.html, "text": mail.text,
            "headers": {"Auto-Submitted": "auto-generated"},
            "attachments": [{"filename": "lyra.png", "content": base64.b64encode(emails.STAR).decode(),
                             "content_id": "lyra-star", "content_type": "image/png"}]}


def send_resend(mail: "emails.Email", sender: str, to: str, key: str) -> None:
    """Resend's HTTP API (no SDK): the same branded HTML and text, the star attached inline as cid:lyra-star."""
    import json
    import urllib.error
    import urllib.request
    req = urllib.request.Request(RESEND_URL, data=json.dumps(resend_payload(mail, sender, to)).encode(), method="POST",
                                 headers={"Authorization": f"Bearer {key}", "Content-Type": "application/json",
                                          "User-Agent": "lyra-account-server/1.0"})
    try:
        with urllib.request.urlopen(req, timeout=15) as r:  # nosec B310: fixed https:// constant
            if r.status >= 300:
                raise RuntimeError(f"Resend answered {r.status}")
    except urllib.error.HTTPError as e:            # the body names the problem (unverified domain, quota); no secrets in it
        raise RuntimeError(f"Resend answered {e.code}: {e.read()[:200].decode(errors='replace')}") from None


def send_code(email: str, purpose: str, code: str, name: str | None = None) -> None:
    cfg = settings()
    if cfg.email_backend == "memory":
        SENT.append((email, purpose, code))
        return
    if cfg.email_backend == "console":
        log.warning("development email to %s***: %s code %s", email[:2], purpose, code)   # never in production
        if cfg.dev_notify:                     # development on a Mac: also show the code as a local notification
            import subprocess
            subprocess.run(["osascript", "-e", f'display notification "Code {code}" with title "LYRA development email"'],
                           check=False, timeout=5)
        return
    deliver(email, emails.code_email(purpose, code, cfg.code_minutes, name))     # synchronous: a failure is reported


def notify(to: str | None, mail: "emails.Email") -> None:
    """Welcome and security emails: sent in the background so the request never waits on the mail server. A failed
    send is logged (without the address) and never breaks the request."""
    if not to:
        return
    if settings().email_backend == "memory":
        NOTICES.append((to, mail.subject))
        return
    def run():
        try:
            deliver(to, mail)
        except Exception as e:                  # noqa: BLE001
            log.warning("notification email not sent: %s", type(e).__name__)
    import threading
    threading.Thread(target=run, daemon=True).start()


def client_ip(request: Request) -> str:
    if settings().trust_proxy_headers and (fwd := request.headers.get("x-forwarded-for")):
        return fwd.split(",")[0].strip()
    return request.client.host if request.client else "unknown"


def limit(key: str, max_hits: int, window_s: int) -> None:
    """Fixed-window counter shared by every API process (it lives in PostgreSQL). Runs in its own transaction, so a
    failed request still counts."""
    with scoped(auth=True) as s:
        row = s.execute(text("""
            insert into rate_limits(key, window_start, count) values (:k, now(), 1)
            on conflict (key) do update set
              count = case when rate_limits.window_start < now() - make_interval(secs => :w) then 1 else rate_limits.count + 1 end,
              window_start = case when rate_limits.window_start < now() - make_interval(secs => :w) then now() else rate_limits.window_start end
            returning count"""), {"k": sec.keyed(key)[:128], "w": window_s}).one()
    if row.count > max_hits:
        raise HTTPException(429, "Too many attempts. Please wait a few minutes and try again.", headers={"Retry-After": str(window_s)})


def event(kind: str, user_id: uuid.UUID | None, request: Request | None, s: Session | None = None) -> None:
    """Pass the open session when the request holds locks on the user: a second transaction would wait on them."""
    row = AuthEvent(kind=kind, user_id=user_id, ip_hmac=sec.keyed(client_ip(request)) if request else None)
    if s is not None:
        s.add(row)
        return
    with scoped(auth=True) as own:
        own.add(row)


def issue_code(s: Session, email: str, purpose: str) -> None:
    s.execute(update(VerificationCode).where(VerificationCode.email == email, VerificationCode.purpose == purpose,
                                             VerificationCode.consumed_at.is_(None)).values(consumed_at=sec.now()))
    code = sec.new_code()
    s.add(VerificationCode(email=email, purpose=purpose, code_hash=sec.code_hash(email, purpose, code),
                           expires_at=sec.now() + timedelta(minutes=settings().code_minutes)))
    name = s.execute(select(User.display_name).where(User.email == email)).scalar()
    send_code(email, purpose, code, name or None)


def check_code(email: str, purpose: str, code: str) -> bool:
    """True once per code. Wrong guesses are counted in their own transaction; after five the code is dead."""
    with scoped(auth=True) as s:
        row = s.execute(select(VerificationCode).where(
            VerificationCode.email == email, VerificationCode.purpose == purpose, VerificationCode.consumed_at.is_(None),
            VerificationCode.expires_at > sec.now()).order_by(VerificationCode.created_at.desc()).limit(1).with_for_update()).scalar()
        if row is None:
            return False
        if row.attempts >= settings().code_attempts:
            row.consumed_at = sec.now()
            return False
        ok = len(code) == 6 and sec.hmac.compare_digest(row.code_hash, sec.code_hash(email, purpose, code))
        if ok:
            row.consumed_at = sec.now()
        else:
            row.attempts += 1
        return ok


def start_session(s: Session, user: User, device: dict, mfa: bool = False) -> dict:
    if user.disabled_at:
        raise HTTPException(403, "This account has been suspended. Contact LYRA support.")
    refresh = sec.new_refresh_token()
    sess = DeviceSession(user_id=user.id, device_name=device.get("name", "Unknown device")[:80],
                         platform=device.get("platform", "unknown")[:20], refresh_hash=sec.token_hash(refresh),
                         refresh_expires_at=sec.now() + timedelta(days=settings().refresh_days),
                         mfa_at=sec.now() if mfa else None)
    s.add(sess)
    s.flush()
    return tokens(user.id, sess.id, refresh)


def registration_open(s: Session) -> bool:
    from .models import SystemSetting
    row = s.get(SystemSetting, "registration_open")
    return row is None or row.value is not False


CLOSED = "LYRA isn't accepting new accounts right now. Please try again later."


def tokens(user_id: uuid.UUID, session_id: uuid.UUID, refresh: str) -> dict:
    return {"access_token": sec.access_token(user_id, session_id), "refresh_token": refresh, "token_type": "bearer",
            "expires_in": settings().access_minutes * 60, "session_id": str(session_id)}


# Apple's signing keys; tests replace this function with one that serves their own key.
def apple_key(token: str):
    return jwt.PyJWKClient(settings().apple_jwks_url, cache_keys=True).get_signing_key_from_jwt(token).key


def verify_apple(identity_token: str) -> dict:
    try:
        claims = jwt.decode(identity_token, apple_key(identity_token), algorithms=["RS256"],
                            audience=settings().apple_audience, issuer=settings().apple_issuer)
    except (jwt.PyJWTError, OSError) as e:
        raise HTTPException(401, "Sign in with Apple couldn't be verified. Please try again.") from e
    return claims
