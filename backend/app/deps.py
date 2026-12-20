from collections.abc import Iterator
from dataclasses import dataclass
from datetime import timedelta
import uuid

from fastapi import Depends, HTTPException
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer
from sqlalchemy.orm import Session

from . import security as sec
from .db import scoped
from .models import DeviceSession, User

_bearer = HTTPBearer(auto_error=False)
UNAUTHORIZED = HTTPException(401, "Your session has ended. Please sign in again.", headers={"WWW-Authenticate": "Bearer"})


@dataclass
class Caller:
    db: Session
    user: User
    session: DeviceSession


def caller(creds: HTTPAuthorizationCredentials | None = Depends(_bearer)) -> Iterator[Caller]:
    """The signed-in customer, in a transaction that can only see that customer's rows. The session is checked on
    every request, so revoking it takes effect immediately."""
    claims = sec.decode(creds.credentials, "access") if creds else None
    if not claims:
        raise UNAUTHORIZED
    try:
        uid, sid = uuid.UUID(claims["sub"]), uuid.UUID(claims["sid"])
    except (KeyError, ValueError):
        raise UNAUTHORIZED from None
    with scoped(user_id=str(uid)) as s:
        sess, user = s.get(DeviceSession, sid), s.get(User, uid)
        if (not sess or not user or sess.user_id != uid or sess.revoked_at or sess.refresh_expires_at < sec.now()
                or user.disabled_at):
            raise UNAUTHORIZED
        if sec.now() - sess.last_seen_at > timedelta(minutes=5):
            sess.last_seen_at = sec.now()
        yield Caller(s, user, sess)


@dataclass
class Admin:
    db: Session
    admin_id: uuid.UUID
    session_id: uuid.UUID


FORBIDDEN = HTTPException(403, "Administrator access only.")


def admin(creds: HTTPAuthorizationCredentials | None = Depends(_bearer)) -> Iterator[Admin]:
    """An administrator: role admin, two-factor on, and this session proved the second factor within
    admin_mfa_hours. Only then does the transaction get app.admin, which opens account metadata (never vault data)."""
    from .config import settings
    claims = sec.decode(creds.credentials, "access") if creds else None
    if not claims:
        raise UNAUTHORIZED
    try:
        uid, sid = uuid.UUID(claims["sub"]), uuid.UUID(claims["sid"])
    except (KeyError, ValueError):
        raise UNAUTHORIZED from None
    with scoped(user_id=str(uid)) as s:
        sess, user = s.get(DeviceSession, sid), s.get(User, uid)
        if (not sess or not user or sess.user_id != uid or sess.revoked_at or sess.refresh_expires_at < sec.now()
                or user.disabled_at):
            raise UNAUTHORIZED
        if user.role != "admin":
            raise FORBIDDEN
        if not user.mfa_enabled or not sess.mfa_at or sec.now() - sess.mfa_at > timedelta(hours=settings().admin_mfa_hours):
            raise HTTPException(403, "admin_mfa_required")
    with scoped(user_id=str(uid), admin=True) as s:
        yield Admin(s, uid, sid)
