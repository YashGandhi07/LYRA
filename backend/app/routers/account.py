"""The signed-in customer's account: profile, preferences, password, two-factor, devices, security log, export and
deletion. Every query here runs under row-level security for this customer only."""
import uuid
from datetime import timedelta

import pyotp
from fastapi import APIRouter, Depends, HTTPException, Request
from sqlalchemy import delete, select, update

from .. import schemas as sc
from .. import security as sec
from .. import emails
from .. import services as sv
from ..config import settings
from ..deps import Caller, caller
from ..models import AuthEvent, DeviceSession, RecoveryCode

router = APIRouter(prefix="/v1/me", tags=["account"])


def _profile(c: Caller) -> dict:
    u = c.user
    return {"id": str(u.id), "email": u.email, "email_verified": u.email_verified_at is not None,
            "display_name": u.display_name, "preferences": u.preferences or {}, "has_password": u.password_hash is not None,
            "apple_linked": u.apple_sub is not None, "mfa_enabled": u.mfa_enabled, "created_at": u.created_at.isoformat()}


def _session(s: DeviceSession, current: uuid.UUID) -> dict:
    return {"id": str(s.id), "device_name": s.device_name, "platform": s.platform, "created_at": s.created_at.isoformat(),
            "last_seen_at": s.last_seen_at.isoformat(), "current": s.id == current}


def _require_totp(c: Caller, code: str) -> None:
    sv.limit(f"mfa:{c.user.id}", 5, 300)
    step = sec.totp_step(sec.decrypt(c.user.mfa_secret), code.strip(), c.user.mfa_last_step) if c.user.mfa_secret else None
    if step is None:
        raise HTTPException(400, "That code isn't right.")
    c.user.mfa_last_step = step


def _new_recovery(c: Caller) -> list[str]:
    c.db.execute(delete(RecoveryCode).where(RecoveryCode.user_id == c.user.id))
    codes = sec.new_recovery_codes()
    c.db.add_all(RecoveryCode(user_id=c.user.id, code_hash=sec.keyed(f"recovery:{x}")) for x in codes)
    return codes


@router.get("")
def me(c: Caller = Depends(caller)):
    return _profile(c)


@router.patch("")
def patch(body: sc.AccountPatch, c: Caller = Depends(caller)):
    if body.display_name is not None:
        c.user.display_name = body.display_name.strip()
    if body.preferences is not None:
        c.user.preferences = body.preferences
    c.db.flush()
    return _profile(c)


@router.post("/password")
def change_password(body: sc.PasswordChange, request: Request, c: Caller = Depends(caller)):
    sv.limit(f"password:{c.user.id}", 5, 900)
    if c.user.password_hash and not sec.verify_password(c.user.password_hash, body.current_password or ""):
        raise HTTPException(400, "Your current password isn't right.")
    if problem := sec.password_problem(body.new_password, c.user.email):
        raise HTTPException(422, problem)
    c.user.password_hash = sec.hash_password(body.new_password)
    c.db.execute(update(DeviceSession).where(DeviceSession.user_id == c.user.id, DeviceSession.id != c.session.id,
                                             DeviceSession.revoked_at.is_(None)).values(revoked_at=sec.now()))
    c.db.flush()
    sv.event("password_changed", c.user.id, request, c.db)
    sv.notify(c.user.email, emails.alert_email("password_changed", c.user.display_name))
    return {"status": "ok", "detail": "Password changed. Other devices have been signed out."}


@router.get("/sessions")
def sessions(c: Caller = Depends(caller)):
    rows = c.db.execute(select(DeviceSession).where(DeviceSession.revoked_at.is_(None), DeviceSession.refresh_expires_at > sec.now())
                        .order_by(DeviceSession.last_seen_at.desc())).scalars()
    return [_session(s, c.session.id) for s in rows]


@router.delete("/sessions/{session_id}", status_code=204)
def revoke(session_id: uuid.UUID, request: Request, c: Caller = Depends(caller)):
    sess = c.db.get(DeviceSession, session_id)            # row-level security hides other customers' sessions
    if sess is None or sess.revoked_at:
        raise HTTPException(404, "That device isn't signed in.")
    sess.revoked_at = sec.now()
    c.db.flush()
    sv.event("session_revoked", c.user.id, request, c.db)


@router.post("/sessions/revoke-others")
def revoke_others(request: Request, c: Caller = Depends(caller)):
    n = c.db.execute(update(DeviceSession).where(DeviceSession.id != c.session.id, DeviceSession.revoked_at.is_(None))
                     .values(revoked_at=sec.now())).rowcount
    sv.event("sessions_revoked", c.user.id, request, c.db)
    return {"revoked": n}


@router.post("/mfa/setup")
def mfa_setup(c: Caller = Depends(caller)):
    if c.user.mfa_enabled:
        raise HTTPException(409, "Two-factor authentication is already on.")
    secret = pyotp.random_base32()
    c.user.mfa_pending_secret = sec.encrypt(secret)
    c.db.flush()
    label = c.user.email or "LYRA account"
    return {"secret": secret, "otpauth_uri": pyotp.TOTP(secret).provisioning_uri(name=label, issuer_name="LYRA")}


@router.post("/mfa/confirm")
def mfa_confirm(body: sc.Code, request: Request, c: Caller = Depends(caller)):
    if not c.user.mfa_pending_secret:
        raise HTTPException(400, "Start two-factor setup first.")
    sv.limit(f"mfa:{c.user.id}", 5, 300)
    secret = sec.decrypt(c.user.mfa_pending_secret)
    step = sec.totp_step(secret, body.code.strip(), None)
    if step is None:
        raise HTTPException(400, "That code isn't right. Check the time on your device and try again.")
    c.user.mfa_secret, c.user.mfa_pending_secret, c.user.mfa_enabled, c.user.mfa_last_step = c.user.mfa_pending_secret, None, True, step
    c.session.mfa_at = sec.now()                   # this session has just proved the second factor
    codes = _new_recovery(c)
    c.db.flush()
    sv.event("mfa_enabled", c.user.id, request, c.db)
    sv.notify(c.user.email, emails.alert_email("mfa_enabled", c.user.display_name))
    return {"recovery_codes": codes, "detail": "Save these recovery codes somewhere safe. Each works once."}


@router.post("/mfa/disable")
def mfa_disable(body: sc.Code, request: Request, c: Caller = Depends(caller)):
    if not c.user.mfa_enabled:
        raise HTTPException(400, "Two-factor authentication is off.")
    _require_totp(c, body.code)
    c.user.mfa_secret, c.user.mfa_enabled, c.user.mfa_last_step = None, False, None
    c.db.execute(delete(RecoveryCode).where(RecoveryCode.user_id == c.user.id))
    c.db.flush()
    sv.event("mfa_disabled", c.user.id, request, c.db)
    sv.notify(c.user.email, emails.alert_email("mfa_disabled", c.user.display_name))
    return {"status": "ok"}


@router.post("/mfa/recovery-codes")
def mfa_recovery_codes(body: sc.Code, request: Request, c: Caller = Depends(caller)):
    if not c.user.mfa_enabled:
        raise HTTPException(400, "Two-factor authentication is off.")
    _require_totp(c, body.code)
    codes = _new_recovery(c)
    c.db.flush()
    sv.event("recovery_codes_replaced", c.user.id, request, c.db)
    return {"recovery_codes": codes}


@router.get("/events")
def events(c: Caller = Depends(caller)):
    rows = c.db.execute(select(AuthEvent).order_by(AuthEvent.id.desc()).limit(50)).scalars()
    return [{"kind": e.kind, "at": e.created_at.isoformat()} for e in rows]


@router.get("/export")
def export(c: Caller = Depends(caller)):
    """Everything the server holds about this customer (secrets and hashes excluded)."""
    return {"account": _profile(c), "devices": sessions(c), "security_log": events(c),
            "note": "LYRA keeps wallet cards, health data, messages and assistant history on your devices; the server never receives them."}


@router.delete("", status_code=204)
def delete_account(body: sc.Delete, request: Request, c: Caller = Depends(caller)):
    if body.confirm != "DELETE":
        raise HTTPException(400, 'Type DELETE to confirm.')
    sv.limit(f"delete:{c.user.id}", 5, 900)
    recent = sec.now() - c.session.authenticated_at < timedelta(minutes=settings().reauth_minutes)
    if c.user.password_hash:
        if not sec.verify_password(c.user.password_hash, body.password or ""):
            raise HTTPException(400, "Your password isn't right.")
    elif not recent:
        raise HTTPException(403, "Sign in again to delete your account.")
    to, name = c.user.email, c.user.display_name
    c.db.delete(c.user)                   # sessions, recovery codes and the security log go with it (on delete cascade)
    c.db.flush()
    sv.notify(to, emails.alert_email("account_deleted", name))
