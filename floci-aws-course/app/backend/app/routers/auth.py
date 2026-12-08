import uuid
from datetime import timedelta
from typing import Annotated, Any

from fastapi import APIRouter, Cookie, HTTPException, Response, status
from sqlalchemy import update
from sqlalchemy.exc import IntegrityError
from sqlmodel import col, select

from app.deps import CurrentUser, SessionDep, SettingsDep
from app.models import RefreshToken, User, utcnow
from app.schemas import LogIn, SignUp, UserPublic
from app.security import (
    access_expiry,
    create_token,
    hash_password,
    read_token,
    refresh_expiry,
    verify_password,
)

router = APIRouter(prefix="/api/auth", tags=["auth"])

REFRESH_PATH = "/api/auth"  # the refresh cookie is sent to these routes only
# Two browser tabs may refresh at the same moment with the same token. That is not theft.
ROTATION_GRACE = timedelta(seconds=10)


async def start_session(
    response: Response, session: SessionDep, settings: SettingsDep, user_id: uuid.UUID
) -> None:
    """Store a new refresh token and set both cookies."""
    refresh = RefreshToken(user_id=user_id, expires_at=refresh_expiry())
    session.add(refresh)
    await session.commit()
    # httponly: JavaScript cannot read the cookies.
    # samesite=strict: the browser does not send them on requests that other sites start.
    common: dict[str, Any] = {
        "httponly": True,
        "secure": settings.cookie_secure,
        "samesite": "strict",
    }
    response.set_cookie(
        "access_token",
        create_token(user_id, "access", uuid.uuid4(), access_expiry()),
        max_age=settings.access_token_minutes * 60,
        path="/api",
        **common,
    )
    response.set_cookie(
        "refresh_token",
        create_token(user_id, "refresh", refresh.id, refresh.expires_at),
        max_age=settings.refresh_token_days * 86400,
        path=REFRESH_PATH,
        **common,
    )


async def revoke(session: SessionDep, *which: Any) -> None:
    query = update(RefreshToken).where(col(RefreshToken.revoked_at).is_(None), *which)
    await session.exec(query.values(revoked_at=utcnow()))
    await session.commit()


@router.post("/signup", status_code=status.HTTP_201_CREATED)
async def sign_up(
    body: SignUp, response: Response, session: SessionDep, settings: SettingsDep
) -> UserPublic:
    user = User(email=body.email, name=body.name, hashed_password=hash_password(body.password))
    session.add(user)
    try:
        await session.commit()
    except IntegrityError:
        await session.rollback()
        raise HTTPException(status.HTTP_409_CONFLICT, "Email already registered") from None
    await start_session(response, session, settings, user.id)
    return UserPublic.model_validate(user)


@router.post("/login")
async def log_in(
    body: LogIn, response: Response, session: SessionDep, settings: SettingsDep
) -> UserPublic:
    user = (await session.exec(select(User).where(User.email == body.email))).first()
    if not verify_password(body.password, user.hashed_password if user else None) or user is None:
        raise HTTPException(status.HTTP_401_UNAUTHORIZED, "Wrong email or password")
    await start_session(response, session, settings, user.id)
    return UserPublic.model_validate(user)


@router.post("/refresh")
async def refresh(
    response: Response,
    session: SessionDep,
    settings: SettingsDep,
    refresh_token: Annotated[str | None, Cookie()] = None,
) -> UserPublic:
    """Swap the refresh token for a new pair. Each refresh token works once."""
    denied = HTTPException(status.HTTP_401_UNAUTHORIZED, "Please log in again")
    ids = read_token(refresh_token, "refresh") if refresh_token else None
    if ids is None:
        raise denied
    user_id, token_id = ids
    # FOR UPDATE locks the row, so two requests cannot rotate it at the same time.
    row = await session.get(RefreshToken, token_id, with_for_update=True)
    user = await session.get(User, user_id)
    if row is None or user is None or row.user_id != user_id or row.revoked_at is not None:
        raise denied
    if row.rotated_at is not None and utcnow() - row.rotated_at > ROTATION_GRACE:
        # An old token came back: it may have been stolen. End every session of this user.
        await revoke(session, col(RefreshToken.user_id) == user_id)
        raise denied
    if row.rotated_at is None:
        row.rotated_at = utcnow()
        session.add(row)
    await start_session(response, session, settings, user_id)
    return UserPublic.model_validate(user)


@router.post("/logout", status_code=status.HTTP_204_NO_CONTENT)
async def log_out(
    response: Response,
    session: SessionDep,
    refresh_token: Annotated[str | None, Cookie()] = None,
) -> None:
    ids = read_token(refresh_token, "refresh") if refresh_token else None
    if ids is not None:
        await revoke(session, col(RefreshToken.id) == ids[1])
    response.delete_cookie("access_token", path="/api")
    response.delete_cookie("refresh_token", path=REFRESH_PATH)


@router.get("/me")
async def me(user: CurrentUser) -> UserPublic:
    return UserPublic.model_validate(user)
