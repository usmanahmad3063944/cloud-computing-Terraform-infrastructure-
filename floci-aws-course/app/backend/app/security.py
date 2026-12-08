"""Password hashing (Argon2 through pwdlib) and JWTs (PyJWT), as in the FastAPI docs."""

import uuid
from datetime import datetime, timedelta
from typing import Literal

import jwt
from pwdlib import PasswordHash

from app.config import get_settings
from app.models import utcnow

ALGORITHM = "HS256"
TokenType = Literal["access", "refresh"]

_hasher = PasswordHash.recommended()
# Checked when the email is unknown, so both cases take the same time (no email guessing).
_DUMMY_HASH = _hasher.hash("not-a-real-password")


def hash_password(password: str) -> str:
    return _hasher.hash(password)


def verify_password(password: str, hashed: str | None) -> bool:
    ok = _hasher.verify(password, hashed or _DUMMY_HASH)
    return ok and hashed is not None


def create_token(user_id: uuid.UUID, kind: TokenType, jti: uuid.UUID, expires: datetime) -> str:
    claims = {"sub": str(user_id), "type": kind, "jti": str(jti), "iat": utcnow(), "exp": expires}
    return jwt.encode(claims, get_settings().jwt_secret.get_secret_value(), algorithm=ALGORITHM)


def read_token(token: str, kind: TokenType) -> tuple[uuid.UUID, uuid.UUID] | None:
    """Return (user id, token id), or None if the token is invalid, expired or the wrong kind."""
    try:
        claims = jwt.decode(
            token,
            get_settings().jwt_secret.get_secret_value(),
            algorithms=[ALGORITHM],
            options={"require": ["sub", "type", "jti", "exp"]},
        )
        if claims["type"] != kind:
            return None
        return uuid.UUID(claims["sub"]), uuid.UUID(claims["jti"])
    except (jwt.InvalidTokenError, ValueError):  # fmt: skip
        return None


def access_expiry() -> datetime:
    return utcnow() + timedelta(minutes=get_settings().access_token_minutes)


def refresh_expiry() -> datetime:
    return utcnow() + timedelta(days=get_settings().refresh_token_days)
