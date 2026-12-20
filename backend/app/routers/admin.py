"""The owner's administration API. It manages accounts and operations without access to anything private: no
passwords, codes, tokens, two-factor secrets, preferences or vault data are ever returned, and vault_items has no
administrator policy in the database at all. Every change is written to the append-only admin_audit table."""
import json
import uuid
from datetime import timedelta
from pathlib import Path

from fastapi import APIRouter, Depends, HTTPException, Query
from pydantic import BaseModel, Field
from sqlalchemy import func, select, text, update

from .. import security as sec
from ..config import settings
from ..deps import Admin, admin
from ..models import AdminAudit, AuthEvent, DeviceSession, SystemSetting, User

router = APIRouter(prefix="/v1/admin", tags=["admin"])


def audit(a: Admin, action: str, target: uuid.UUID | None = None, **detail) -> None:
    a.db.add(AdminAudit(admin_id=a.admin_id, action=action, target_user_id=target, detail=detail))


@router.get("/health")
def health(a: Admin = Depends(admin)):
    db = a.db
    day = sec.now() - timedelta(days=1)
    count = lambda q: db.execute(q).scalar() or 0  # noqa: E731
    backup = None
    if settings().backup_status_path and Path(settings().backup_status_path).is_file():
        try:
            backup = json.loads(Path(settings().backup_status_path).read_text())
        except ValueError:
            backup = {"error": "unreadable"}
    return {
        "database": count(text("select 1")) == 1,
        "email": settings().email_backend,
        "environment": settings().env,
        "accounts": count(select(func.count()).select_from(User)),
        "verified": count(select(func.count()).select_from(User).where(User.email_verified_at.is_not(None))),
        "two_factor": count(select(func.count()).select_from(User).where(User.mfa_enabled)),
        "suspended": count(select(func.count()).select_from(User).where(User.disabled_at.is_not(None))),
        "active_sessions_24h": count(select(func.count()).select_from(DeviceSession)
                                     .where(DeviceSession.revoked_at.is_(None), DeviceSession.last_seen_at > day)),
        "failed_sign_ins_24h": count(select(func.count()).select_from(AuthEvent)
                                     .where(AuthEvent.kind.like("%fail%"), AuthEvent.created_at > day)),
        "last_backup": backup,
    }


def _account(u: User, sessions: int, last_seen) -> dict:
    return {"id": str(u.id), "email": u.email, "name": u.display_name, "role": u.role,
            "created_at": u.created_at.isoformat(), "verified": u.email_verified_at is not None,
            "two_factor": u.mfa_enabled, "apple": u.apple_sub is not None,
            "suspended_at": u.disabled_at.isoformat() if u.disabled_at else None,
            "active_sessions": sessions, "last_seen": last_seen.isoformat() if last_seen else None}


@router.get("/accounts")
def accounts(q: str = Query("", max_length=120), limit: int = Query(50, ge=1, le=200), a: Admin = Depends(admin)):
    active = (select(DeviceSession.user_id, func.count().label("n"), func.max(DeviceSession.last_seen_at).label("seen"))
              .where(DeviceSession.revoked_at.is_(None)).group_by(DeviceSession.user_id).subquery())
    stmt = (select(User, active.c.n, active.c.seen).outerjoin(active, active.c.user_id == User.id)
            .order_by(User.created_at.desc()).limit(limit))
    if q.strip():
        like = f"%{q.strip().lower()}%"
        stmt = stmt.where(func.lower(User.email).like(like) | func.lower(User.display_name).like(like))
    return [_account(u, n or 0, seen) for u, n, seen in a.db.execute(stmt).all()]


def _target(a: Admin, user_id: uuid.UUID) -> User:
    u = a.db.get(User, user_id)
    if u is None:
        raise HTTPException(404, "No such account.")
    return u


def _revoke_all(a: Admin, user_id: uuid.UUID) -> int:
    return a.db.execute(update(DeviceSession).where(DeviceSession.user_id == user_id, DeviceSession.revoked_at.is_(None))
                        .values(revoked_at=sec.now())).rowcount


class Reason(BaseModel):
    reason: str = Field(min_length=3, max_length=200)


@router.post("/accounts/{user_id}/suspend")
def suspend(user_id: uuid.UUID, body: Reason, a: Admin = Depends(admin)):
    if user_id == a.admin_id:
        raise HTTPException(400, "You can't suspend your own administrator account.")
    u = _target(a, user_id)
    u.disabled_at = u.disabled_at or sec.now()
    n = _revoke_all(a, user_id)
    audit(a, "account_suspended", user_id, reason=body.reason, sessions_revoked=n)
    return {"suspended": True, "sessions_revoked": n}


@router.post("/accounts/{user_id}/reinstate")
def reinstate(user_id: uuid.UUID, body: Reason, a: Admin = Depends(admin)):
    _target(a, user_id).disabled_at = None
    audit(a, "account_reinstated", user_id, reason=body.reason)
    return {"suspended": False}


@router.post("/accounts/{user_id}/sign-out")
def sign_out(user_id: uuid.UUID, body: Reason, a: Admin = Depends(admin)):
    _target(a, user_id)
    n = _revoke_all(a, user_id)
    audit(a, "account_signed_out", user_id, reason=body.reason, sessions_revoked=n)
    return {"sessions_revoked": n}


@router.get("/events")
def events(kind: str = Query("", max_length=48), limit: int = Query(100, ge=1, le=500), a: Admin = Depends(admin)):
    stmt = select(AuthEvent).order_by(AuthEvent.created_at.desc()).limit(limit)
    if kind:
        stmt = stmt.where(AuthEvent.kind == kind)
    return [{"kind": e.kind, "user_id": str(e.user_id) if e.user_id else None, "at": e.created_at.isoformat()}
            for e in a.db.execute(stmt).scalars()]


@router.get("/audit")
def audit_log(limit: int = Query(100, ge=1, le=500), a: Admin = Depends(admin)):
    rows = a.db.execute(select(AdminAudit).order_by(AdminAudit.id.desc()).limit(limit)).scalars()
    return [{"id": r.id, "admin_id": str(r.admin_id) if r.admin_id else None, "action": r.action,
             "target_user_id": str(r.target_user_id) if r.target_user_id else None, "detail": r.detail,
             "at": r.at.isoformat()} for r in rows]


class SettingsPatch(BaseModel):
    registration_open: bool | None = None
    maintenance_notice: str | None = Field(None, max_length=280)


@router.get("/settings")
def get_settings(a: Admin = Depends(admin)):
    return {r.key: r.value for r in a.db.execute(select(SystemSetting)).scalars()}


@router.patch("/settings")
def patch_settings(body: SettingsPatch, a: Admin = Depends(admin)):
    changes = body.model_dump(exclude_none=True)
    for key, value in changes.items():
        row = a.db.get(SystemSetting, key)
        row.value, row.updated_at = value, sec.now()
    if changes:
        audit(a, "settings_changed", None, **changes)
    return get_settings(a)
