"""What the API accepts and returns. Kept apart from the tables on purpose."""

import uuid
from datetime import date, datetime
from enum import StrEnum
from typing import Annotated

from pydantic import AfterValidator, BaseModel, ConfigDict, EmailStr, Field, StringConstraints

from app.models import Priority

Email = Annotated[EmailStr, AfterValidator(str.lower)]
Title = Annotated[str, StringConstraints(strip_whitespace=True, min_length=1, max_length=200)]
Description = Annotated[str, StringConstraints(max_length=5000)]


class SignUp(BaseModel):
    email: Email
    name: Annotated[str, StringConstraints(strip_whitespace=True, min_length=1, max_length=100)]
    password: str = Field(min_length=8, max_length=128)


class LogIn(BaseModel):
    email: Email
    password: str = Field(min_length=1, max_length=128)


class FromRow(BaseModel):
    model_config = ConfigDict(from_attributes=True)


class UserPublic(FromRow):
    id: uuid.UUID
    email: str
    name: str


class TodoStatus(StrEnum):
    all = "all"
    active = "active"
    done = "done"


class TodoSort(StrEnum):
    """A leading minus means descending."""

    newest = "-created_at"
    oldest = "created_at"
    due_soonest = "due_date"
    due_latest = "-due_date"
    priority_high = "-priority"
    priority_low = "priority"
    title_az = "title"
    title_za = "-title"


class TodoCreate(BaseModel):
    title: Title
    description: Description = ""
    due_date: date | None = None
    priority: Priority = Priority.medium


class TodoUpdate(BaseModel):
    """PATCH: only the fields that are sent are changed."""

    title: Title | None = None
    description: Description | None = None
    done: bool | None = None
    due_date: date | None = None
    priority: Priority | None = None


class TodoPublic(FromRow):
    id: uuid.UUID
    title: str
    description: str
    done: bool
    due_date: date | None
    priority: Priority
    created_at: datetime
    updated_at: datetime
    attachment_count: int = 0


class TodoPage(BaseModel):
    items: list[TodoPublic]
    total: int
    limit: int
    offset: int


class AttachmentPublic(FromRow):
    id: uuid.UUID
    filename: str
    content_type: str
    size: int
    created_at: datetime
