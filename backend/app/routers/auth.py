"""Registration, sign-in (password, email code, Sign in with Apple), two-factor, refresh, recovery and sign-out.
Answers never reveal whether an email address has an account."""
import uuid

from fastapi import APIRouter, Depends, HTTPException, Request
from sqlalchemy import select, update

from .. import schemas as sc
from .. import security as sec
from .. import emails
from .. import services as sv
from ..db import scoped
from ..deps import UNAUTHORIZED, Caller, caller
from ..models import DeviceSession, RecoveryCode, User

router = APIRouter(prefix="/v1/auth", tags=["auth"])
ACCEPTED = {"status": "accepted", "detail": "If that address can be used, we've emailed it a code."}
BAD_CREDENTIALS = HTTPException(401, "That email and password don't match.")
BAD_CODE = HTTPException(400, "That code is wrong or has expired. Request a new one.")


def _per_ip(request: Request, name: str, n: int = 20, window: int = 600) -> None:
    sv.limit(f"{name}:ip:{sv.client_ip(request)}", n, window)


def _signed_in(s, user: User, device: sc.Device, request: Request, kind: str) -> dict:
    """A session, or a short-lived two-factor challenge when the account has two-factor on."""
    if user.mfa_enabled:
        return {"mfa_required": True, "mfa_token": sec.mfa_token(user.id, device.model_dump())}
    out = sv.start_session(s, user, device.model_dump())
    sv.event(kind, user.id, request, s)
    if kind == "email_verified":
        sv.notify(user.email, emails.welcome_email(user.display_name))
    else:
        sv.notify(user.email, emails.alert_email("new_sign_in", user.display_name, device.name))
    return out


@router.post("/register", status_code=202)
def register(body: sc.Register, request: Request):
    _per_ip(request, "register", 10, 3600)
    email = sc.norm(body.email)
    if problem := sec.password_problem(body.password, email):
        raise HTTPException(422, problem)
    sv.limit(f"code:{email}", 5, 3600)
    with scoped(auth=True) as s:
        user = s.execute(select(User).where(User.email == email)).scalar()
        if user is None:
            if not sv.registration_open(s):
                raise HTTPException(403, sv.CLOSED)
            s.add(User(email=email, password_hash=sec.hash_password(body.password), display_name=body.display_name.strip()))
            sv.issue_code(s, email, "verify_email")
        elif user.email_verified_at is None:
            sv.issue_code(s, email, "verify_email")        # same answer either way; an existing password is kept
    return ACCEPTED


@router.post("/code", status_code=202)
def request_code(body: sc.CodeRequest, request: Request):
    _per_ip(request, "code")
    email = sc.norm(body.email)
    sv.limit(f"code:{email}", 5, 3600)
    with scoped(auth=True) as s:
        user = s.execute(select(User).where(User.email == email)).scalar()
        wanted = {"verify_email": user is not None and user.email_verified_at is None,
                  "login": user is not None and user.email_verified_at is not None,
                  "reset_password": user is not None and user.email_verified_at is not None}[body.purpose]
        if wanted:
            sv.issue_code(s, email, body.purpose)
    return ACCEPTED


@router.post("/email", status_code=202)
def email_start(body: sc.EmailOnly, request: Request):
    """Email-first sign-in: a sign-in code for an existing account, or a confirmation code that creates one (no
    password needed; one can be added later). The answer is the same either way."""
    _per_ip(request, "code")
    email = sc.norm(body.email)
    sv.limit(f"code:{email}", 5, 3600)
    with scoped(auth=True) as s:
        user = s.execute(select(User).where(User.email == email)).scalar()
        if user is None:
            if not sv.registration_open(s):
                raise HTTPException(403, sv.CLOSED)
            s.add(User(email=email))
            sv.issue_code(s, email, "verify_email")
        else:
            sv.issue_code(s, email, "login" if user.email_verified_at else "verify_email")
    return ACCEPTED


@router.post("/email/verify")
def email_verify(body: sc.CodeSubmit, request: Request):
    """The code from /email, whichever kind it was."""
    _per_ip(request, "verify")
    email = sc.norm(body.email)
    if sv.check_code(email, "login", body.code):
        kind = "login_code"
    elif sv.check_code(email, "verify_email", body.code):
        kind = "email_verified"
    else:
        raise BAD_CODE
    with scoped(auth=True) as s:
        user = s.execute(select(User).where(User.email == email)).scalar_one()
        if user.email_verified_at is None:
            user.email_verified_at = sec.now()
        return _signed_in(s, user, body.device, request, kind)


@router.post("/verify-email")
def verify_email(body: sc.CodeSubmit, request: Request):
    _per_ip(request, "verify")
    email = sc.norm(body.email)
    if not sv.check_code(email, "verify_email", body.code):
        raise BAD_CODE
    with scoped(auth=True) as s:
        user = s.execute(select(User).where(User.email == email)).scalar_one()
        user.email_verified_at = sec.now()
        return _signed_in(s, user, body.device, request, "email_verified")


@router.post("/login")
def login(body: sc.Login, request: Request):
    _per_ip(request, "login", 30)
    email = sc.norm(body.email)
    sv.limit(f"login:{email}", 10, 900)
    failed = None
    with scoped(auth=True) as s:
        user = s.execute(select(User).where(User.email == email)).scalar()
        if not sec.verify_password(user.password_hash if user else None, body.password):
            failed = user.id if user else None
        elif user.email_verified_at is None:
            raise HTTPException(403, "Verify your email address first. We can send a new code.")
        else:
            if sec.needs_rehash(user.password_hash):
                user.password_hash = sec.hash_password(body.password)
            return _signed_in(s, user, body.device, request, "login_password")
    sv.event("login_failed", failed, request)            # after the transaction, so the failure stays logged
    raise BAD_CREDENTIALS



@router.post("/login/code")
def login_code(body: sc.CodeSubmit, request: Request):
    _per_ip(request, "login", 30)
    email = sc.norm(body.email)
    if not sv.check_code(email, "login", body.code):
        raise BAD_CODE
    with scoped(auth=True) as s:
        user = s.execute(select(User).where(User.email == email)).scalar_one()
        return _signed_in(s, user, body.device, request, "login_code")


@router.post("/mfa")
def mfa(body: sc.MfaLogin, request: Request):
    _per_ip(request, "mfa", 30)
    claims = sec.decode(body.mfa_token, "mfa")
    if not claims:
        raise HTTPException(401, "That sign-in took too long. Please start again.")
    uid = uuid.UUID(claims["sub"])
    sv.limit(f"mfa-login:{uid}", 10, 300)
    code = body.code.strip().lower()
    with scoped(auth=True) as s:
        user = s.get(User, uid, with_for_update=True)
        if user is None or not user.mfa_enabled:
            raise UNAUTHORIZED
        step = sec.totp_step(sec.decrypt(user.mfa_secret), code, user.mfa_last_step)
        if step is not None:
            user.mfa_last_step = step
            kind = "login_mfa"
        else:
            rc = s.execute(select(RecoveryCode).where(RecoveryCode.user_id == uid, RecoveryCode.used_at.is_(None),
                                                       RecoveryCode.code_hash == sec.keyed(f"recovery:{code}"))).scalar()
            if rc is not None:
                rc.used_at = sec.now()
                kind = "login_recovery_code"
            else:
                kind = None
        if kind:
            out = sv.start_session(s, user, claims.get("dev") or {}, mfa=True)
            sv.event(kind, uid, request, s)
            sv.notify(user.email, emails.alert_email("new_sign_in", user.display_name, (claims.get("dev") or {}).get("name")))
            return out
    sv.event("mfa_failed", uid, request)
    raise HTTPException(401, "That code isn't right.")


@router.post("/refresh")
def refresh(body: sc.Refresh, request: Request):
    """Each refresh token works once. Presenting an already-used one means it was copied, so that session ends."""
    _per_ip(request, "refresh", 120)
    h = sec.token_hash(body.refresh_token)
    with scoped(auth=True) as s:                         # commits the revocation below before answering 401
        sess = s.execute(select(DeviceSession).where(DeviceSession.refresh_hash == h).with_for_update()).scalar()
        if sess is None:
            reused = s.execute(select(DeviceSession).where(DeviceSession.previous_refresh_hash == h).with_for_update()).scalar()
            if reused and reused.revoked_at is None:
                reused.revoked_at = sec.now()
                sv.event("refresh_reuse_revoked", reused.user_id, request, s)
        elif not sess.revoked_at and sess.refresh_expires_at > sec.now():
            new = sec.new_refresh_token()
            sess.previous_refresh_hash, sess.refresh_hash, sess.last_seen_at = h, sec.token_hash(new), sec.now()
            return sv.tokens(sess.user_id, sess.id, new)
    raise UNAUTHORIZED


@router.post("/reset-password")
def reset_password(body: sc.Reset, request: Request):
    _per_ip(request, "reset")
    email = sc.norm(body.email)
    if problem := sec.password_problem(body.new_password, email):
        raise HTTPException(422, problem)
    if not sv.check_code(email, "reset_password", body.code):
        raise BAD_CODE
    with scoped(auth=True) as s:
        user = s.execute(select(User).where(User.email == email)).scalar_one()
        user.password_hash = sec.hash_password(body.new_password)
        s.execute(update(DeviceSession).where(DeviceSession.user_id == user.id, DeviceSession.revoked_at.is_(None))
                  .values(revoked_at=sec.now()))
        sv.event("password_reset", user.id, request, s)
        sv.notify(user.email, emails.alert_email("password_reset", user.display_name))
    return {"status": "ok", "detail": "Password changed. You've been signed out everywhere."}


@router.post("/apple")
def apple(body: sc.Apple, request: Request):
    _per_ip(request, "apple", 30)
    claims = sv.verify_apple(body.identity_token)
    sub = claims["sub"]
    email = sc.norm(claims["email"]) if claims.get("email") and str(claims.get("email_verified")).lower() == "true" else None
    with scoped(auth=True) as s:
        user = s.execute(select(User).where(User.apple_sub == sub)).scalar()
        if user is None:
            # An email that already has an account isn't linked automatically: that account must sign in itself.
            taken = email and s.execute(select(User.id).where(User.email == email)).scalar()
            user = User(apple_sub=sub, email=None if taken else email, email_verified_at=None if taken or not email else sec.now(),
                        display_name=body.display_name.strip())
            s.add(user)
            s.flush()
        return _signed_in(s, user, body.device, request, "login_apple")


@router.post("/logout", status_code=204)
def logout(c: Caller = Depends(caller)):
    c.session.revoked_at = sec.now()
    c.db.flush()
