"""Shared FastAPI dependencies."""

import uuid
from typing import Annotated

from fastapi import Cookie, Depends, HTTPException, status
from sqlmodel import select
from sqlmodel.ext.asyncio.session import AsyncSession

from app.config import Settings, get_settings
from app.db import get_session
from app.models import Todo, User
from app.security import read_token
from app.storage import Storage, get_storage

SessionDep = Annotated[AsyncSession, Depends(get_session)]
SettingsDep = Annotated[Settings, Depends(get_settings)]
StorageDep = Annotated[Storage, Depends(get_storage)]


async def get_current_user(
    session: SessionDep, access_token: Annotated[str | None, Cookie()] = None
) -> User:
    ids = read_token(access_token, "access") if access_token else None
    user = await session.get(User, ids[0]) if ids else None
    if user is None:
        raise HTTPException(status.HTTP_401_UNAUTHORIZED, "Not logged in")
    return user


CurrentUser = Annotated[User, Depends(get_current_user)]


async def get_own_todo(todo_id: uuid.UUID, session: SessionDep, user: CurrentUser) -> Todo:
    """Someone else's todo gives the same 404 as a missing one, so ids cannot be probed."""
    query = select(Todo).where(Todo.id == todo_id, Todo.user_id == user.id)
    todo = (await session.exec(query)).first()
    if todo is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Todo not found")
    return todo


OwnTodo = Annotated[Todo, Depends(get_own_todo)]
