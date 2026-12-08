import logging
from typing import Annotated, Any

from fastapi import APIRouter, Query, status
from sqlalchemy import case, func, or_
from sqlmodel import col, select

from app.deps import CurrentUser, OwnTodo, SessionDep, StorageDep
from app.models import Attachment, Todo, utcnow
from app.schemas import TodoCreate, TodoPage, TodoPublic, TodoSort, TodoStatus, TodoUpdate

router = APIRouter(prefix="/api/todos", tags=["todos"])
log = logging.getLogger("app.todos")

PRIORITY_RANK = case({"low": 1, "medium": 2, "high": 3}, value=col(Todo.priority))
SORT_COLUMNS: dict[str, Any] = {
    "created_at": col(Todo.created_at),
    "due_date": col(Todo.due_date),
    "priority": PRIORITY_RANK,
    "title": func.lower(Todo.title),
}
ATTACHMENT_COUNT = (
    select(func.count())
    .where(col(Attachment.todo_id) == col(Todo.id))
    .correlate(Todo)
    .scalar_subquery()
)


def like_pattern(text: str) -> str:
    """Make %, _ and \\ in the search text match themselves."""
    escaped = text.replace("\\", "\\\\").replace("%", "\\%").replace("_", "\\_")
    return f"%{escaped}%"


def to_public(todo: Todo, attachment_count: int) -> TodoPublic:
    public = TodoPublic.model_validate(todo)
    public.attachment_count = attachment_count
    return public


async def count_attachments(session: SessionDep, todo: Todo) -> int:
    query = select(func.count()).where(col(Attachment.todo_id) == todo.id)
    return (await session.exec(query)).one()


@router.get("")
async def list_todos(
    session: SessionDep,
    user: CurrentUser,
    q: Annotated[str, Query(max_length=100)] = "",
    status: TodoStatus = TodoStatus.all,
    sort: TodoSort = TodoSort.newest,
    limit: Annotated[int, Query(ge=1, le=100)] = 20,
    offset: Annotated[int, Query(ge=0)] = 0,
) -> TodoPage:
    filters: list[Any] = [col(Todo.user_id) == user.id]
    if status is not TodoStatus.all:
        filters.append(col(Todo.done).is_(status is TodoStatus.done))
    if q.strip():
        pattern = like_pattern(q.strip())
        filters.append(or_(col(Todo.title).ilike(pattern), col(Todo.description).ilike(pattern)))

    column = SORT_COLUMNS[sort.value.lstrip("-")]
    order = column.desc() if sort.value.startswith("-") else column.asc()
    # Todos without a due date go last. The id keeps the order stable between pages.
    query = (
        select(Todo, ATTACHMENT_COUNT)
        .where(*filters)
        .order_by(order.nulls_last(), col(Todo.created_at).desc(), col(Todo.id))
        .limit(limit)
        .offset(offset)
    )
    rows = (await session.exec(query)).all()
    total = (await session.exec(select(func.count()).select_from(Todo).where(*filters))).one()
    items = [to_public(todo, count) for todo, count in rows]
    return TodoPage(items=items, total=total, limit=limit, offset=offset)


@router.post("", status_code=status.HTTP_201_CREATED)
async def create_todo(body: TodoCreate, session: SessionDep, user: CurrentUser) -> TodoPublic:
    todo = Todo(**body.model_dump(), user_id=user.id)
    session.add(todo)
    await session.commit()
    return to_public(todo, 0)


@router.get("/{todo_id}")
async def get_todo(todo: OwnTodo, session: SessionDep) -> TodoPublic:
    return to_public(todo, await count_attachments(session, todo))


@router.patch("/{todo_id}")
async def update_todo(body: TodoUpdate, todo: OwnTodo, session: SessionDep) -> TodoPublic:
    for field, value in body.model_dump(exclude_unset=True).items():
        # Only due_date may be cleared with null. For the other fields null means "no change".
        if value is not None or field == "due_date":
            setattr(todo, field, value)
    todo.updated_at = utcnow()
    session.add(todo)
    await session.commit()
    return to_public(todo, await count_attachments(session, todo))


@router.delete("/{todo_id}", status_code=status.HTTP_204_NO_CONTENT)
async def delete_todo(todo: OwnTodo, session: SessionDep, storage: StorageDep) -> None:
    query = select(Attachment.s3_key).where(Attachment.todo_id == todo.id)
    keys = list((await session.exec(query)).all())
    await session.delete(todo)  # the database deletes the attachment rows (ON DELETE CASCADE)
    await session.commit()
    try:
        await storage.delete(keys)
    except Exception:
        # The todo is gone for the user. Log the leftovers so they can be cleaned up.
        log.exception("could not delete S3 objects", extra={"fields": {"keys": keys}})
