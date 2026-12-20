"""End-to-end encrypted storage. The app encrypts on the device with a key the server never receives (AES-GCM,
key in the device Keychain); the server keeps opaque ciphertext, its size and a version for conflict detection.
Row-level security limits each item to its owner, and no administrator policy exists for this table.
LYRA's wallet and health data are NOT synced by default: they stay on the device. This is for data the customer
explicitly chooses to keep across devices."""
import base64
import binascii
import uuid

from fastapi import APIRouter, Depends, HTTPException, Response
from pydantic import BaseModel, Field
from sqlalchemy import func, select
from sqlalchemy.exc import IntegrityError

from .. import security as sec
from ..deps import Caller, caller
from ..models import VaultItem

router = APIRouter(prefix="/v1/vault", tags=["vault"])
MAX_ITEMS, MAX_BYTES = 200, 48 * 1024
# Kinds that must never be stored, even encrypted: raw payment credentials.
FORBIDDEN_KINDS = {"pan", "card_number", "cvv", "cvc", "pin", "bank_password"}


class Put(BaseModel):
    kind: str = Field(pattern=r"^[a-z][a-z0-9_]{1,31}$")
    ciphertext: str = Field(max_length=MAX_BYTES * 4 // 3 + 4)          # base64
    version: int = Field(ge=0, description="The version you last saw; 0 to create.")


def _out(v: VaultItem) -> dict:
    return {"id": str(v.id), "kind": v.kind, "ciphertext": base64.b64encode(v.ciphertext).decode(),
            "version": v.version, "updated_at": v.updated_at.isoformat()}


@router.get("")
def list_items(c: Caller = Depends(caller)):
    return [_out(v) for v in c.db.execute(select(VaultItem).order_by(VaultItem.updated_at)).scalars()]


@router.put("/{item_id}")
def put(item_id: uuid.UUID, body: Put, c: Caller = Depends(caller)):
    if body.kind in FORBIDDEN_KINDS:
        raise HTTPException(422, "Payment credentials, CVVs, PINs and banking passwords are never stored.")
    try:
        blob = base64.b64decode(body.ciphertext, validate=True)
    except (binascii.Error, ValueError):
        raise HTTPException(422, "ciphertext must be base64.") from None
    if not 28 <= len(blob) <= MAX_BYTES:                 # AES-GCM: 12-byte nonce + 16-byte tag at least
        raise HTTPException(422, "ciphertext size out of range.")
    item = c.db.execute(select(VaultItem).where(VaultItem.id == item_id).with_for_update()).scalar()
    if item is None:
        if body.version != 0:
            raise HTTPException(409, "That item no longer exists.")
        if c.db.execute(select(func.count()).select_from(VaultItem)).scalar() >= MAX_ITEMS:
            raise HTTPException(422, "Vault is full.")
        item = VaultItem(id=item_id, user_id=c.user.id, kind=body.kind, ciphertext=blob, version=1)
        try:
            with c.db.begin_nested():               # an id held by another customer: same answer as any conflict
                c.db.add(item)
                c.db.flush()
        except IntegrityError:
            raise HTTPException(409, "That item no longer exists.") from None
    else:
        if body.version != item.version:
            raise HTTPException(409, "Changed on another device. Fetch it and try again.")
        item.kind, item.ciphertext, item.version, item.updated_at = body.kind, blob, item.version + 1, sec.now()
    c.db.flush()
    return _out(item)


@router.delete("/{item_id}", status_code=204)
def delete(item_id: uuid.UUID, c: Caller = Depends(caller)):
    item = c.db.get(VaultItem, item_id)
    if item:
        c.db.delete(item)
    return Response(status_code=204)
