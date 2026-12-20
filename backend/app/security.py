"""Passwords (Argon2id), tokens, one-time codes, TOTP and field encryption."""
import base64
import hashlib
import hmac
import secrets
import uuid
from datetime import UTC, datetime, timedelta

import jwt
import pyotp
from argon2 import PasswordHasher
from argon2.exceptions import InvalidHashError, VerificationError
from cryptography.hazmat.primitives.ciphers.aead import AESGCM

from .config import settings

_hasher = PasswordHasher()                 # Argon2id with the library's current recommended parameters
_DUMMY = _hasher.hash("timing-equaliser-not-a-password")
COMMON = {"password", "password1", "password123", "1234567890", "qwertyuiop", "letmein123", "iloveyou12", "lyra123456"}


def now() -> datetime:
    return datetime.now(UTC)


def password_problem(password: str, email: str | None) -> str | None:
    if len(password) < 10:
        return "Use at least 10 characters."
    if len(password) > 128:
        return "Use at most 128 characters."
    if password.lower() in COMMON:
        return "That password is too common."
    local = (email or "").split("@")[0].lower()
    if len(local) >= 4 and local in password.lower():
        return "Don't include your email address in your password."
    return None


def hash_password(password: str) -> str:
    return _hasher.hash(password)


def verify_password(stored: str | None, password: str) -> bool:
    """Constant work whether or not the account exists."""
    try:
        return _hasher.verify(stored or _DUMMY, password) and stored is not None
    except (VerificationError, InvalidHashError):
        return False


def needs_rehash(stored: str) -> bool:
    return _hasher.check_needs_rehash(stored)


def keyed(value: str) -> str:
    return hmac.new(settings().hmac_key.encode(), value.encode(), hashlib.sha256).hexdigest()


def token_hash(token: str) -> str:
    return hashlib.sha256(token.encode()).hexdigest()


def new_refresh_token() -> str:
    return secrets.token_urlsafe(32)


def new_code() -> str:
    return f"{secrets.randbelow(1_000_000):06d}"


def code_hash(email: str, purpose: str, code: str) -> str:
    return keyed(f"{purpose}:{email}:{code}")


def access_token(user_id: uuid.UUID, session_id: uuid.UUID) -> str:
    t = now()
    return jwt.encode({"sub": str(user_id), "sid": str(session_id), "typ": "access", "iat": t,
                       "exp": t + timedelta(minutes=settings().access_minutes)}, settings().jwt_secret, algorithm="HS256")


def mfa_token(user_id: uuid.UUID, device: dict) -> str:
    t = now()
    return jwt.encode({"sub": str(user_id), "typ": "mfa", "dev": device, "iat": t, "exp": t + timedelta(minutes=5),
                       "jti": secrets.token_hex(8)}, settings().jwt_secret, algorithm="HS256")


def decode(token: str, typ: str) -> dict | None:
    try:
        claims = jwt.decode(token, settings().jwt_secret, algorithms=["HS256"], options={"require": ["exp", "sub", "typ"]})
    except jwt.PyJWTError:
        return None
    return claims if claims.get("typ") == typ else None


def _aes() -> AESGCM:
    return AESGCM(base64.b64decode(settings().data_key))


def encrypt(value: str) -> bytes:
    nonce = secrets.token_bytes(12)
    return nonce + _aes().encrypt(nonce, value.encode(), b"lyra-field-v1")


def decrypt(blob: bytes) -> str:
    return _aes().decrypt(blob[:12], blob[12:], b"lyra-field-v1").decode()


def totp_step(secret: str, code: str, last_step: int | None) -> int | None:
    """The time step a valid, unused TOTP code belongs to (one step of clock drift allowed), else None."""
    if not (code.isdigit() and len(code) == 6):
        return None
    totp = pyotp.TOTP(secret)
    current = int(now().timestamp()) // 30
    for step in (current - 1, current, current + 1):
        if hmac.compare_digest(totp.generate_otp(step), code) and (last_step is None or step > last_step):
            return step
    return None


def new_recovery_codes(n: int = 10) -> list[str]:
    return ["-".join(secrets.token_hex(2) for _ in range(3)) for _ in range(n)]
