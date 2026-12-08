import logging
import re
import uuid
from typing import Annotated
from urllib.parse import quote

from botocore.exceptions import BotoCoreError, ClientError
from fastapi import APIRouter, Depends, File, HTTPException, UploadFile, status
from fastapi.responses import StreamingResponse
from sqlalchemy import func
from sqlmodel import col, select

from app.deps import CurrentUser, OwnTodo, SessionDep, SettingsDep, StorageDep
from app.models import Attachment
from app.schemas import AttachmentPublic

router = APIRouter(prefix="/api/todos/{todo_id}/attachments", tags=["attachments"])
log = logging.getLogger("app.attachments")

S3_ERRORS = (BotoCoreError, ClientError, RuntimeError)


def detect_type(data: bytes) -> str | None:
    """Read the type from the file's first bytes. The browser's claim could be a lie."""
    if data.startswith(b"\x89PNG\r\n\x1a\n"):
        return "image/png"
    if data.startswith(b"\xff\xd8\xff"):
        return "image/jpeg"
    if data.startswith((b"GIF87a", b"GIF89a")):
        return "image/gif"
    if data[:4] == b"RIFF" and data[8:12] == b"WEBP":
        return "image/webp"
    if data.startswith(b"%PDF-"):
        return "application/pdf"
    return None


def safe_filename(name: str | None) -> str:
    base = re.split(r"[\\/]", name or "")[-1]
    return re.sub(r"[^A-Za-z0-9._-]+", "_", base).strip("._")[-100:] or "file"


async def get_attachment(
    attachment_id: uuid.UUID, todo: OwnTodo, session: SessionDep
) -> Attachment:
    query = select(Attachment).where(Attachment.id == attachment_id, Attachment.todo_id == todo.id)
    attachment = (await session.exec(query)).first()
    if attachment is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Attachment not found")
    return attachment


OwnAttachment = Annotated[Attachment, Depends(get_attachment)]


@router.post("", status_code=status.HTTP_201_CREATED)
async def upload(
    todo: OwnTodo,
    user: CurrentUser,
    session: SessionDep,
    storage: StorageDep,
    settings: SettingsDep,
    file: Annotated[UploadFile, File()],
) -> AttachmentPublic:
    count_query = select(func.count()).where(col(Attachment.todo_id) == todo.id)
    if (await session.exec(count_query)).one() >= settings.max_attachments_per_todo:
        raise HTTPException(status.HTTP_409_CONFLICT, "This todo has too many attachments")
    # Read one byte more than allowed: enough to know the file is too big.
    data = await file.read(settings.max_upload_bytes + 1)
    if len(data) > settings.max_upload_bytes:
        limit_mb = settings.max_upload_bytes // (1024 * 1024)
        raise HTTPException(status.HTTP_413_CONTENT_TOO_LARGE, f"The limit is {limit_mb} MB")
    content_type = detect_type(data)
    if content_type is None:
        raise HTTPException(
            status.HTTP_415_UNSUPPORTED_MEDIA_TYPE, "Only PNG, JPEG, GIF, WebP and PDF files"
        )

    filename = safe_filename(file.filename)
    key = f"users/{user.id}/todos/{todo.id}/{uuid.uuid4()}-{filename}"
    try:
        await storage.put(key, data, content_type)
    except S3_ERRORS:
        log.exception("S3 upload failed")
        raise HTTPException(status.HTTP_502_BAD_GATEWAY, "File storage is unavailable") from None

    attachment = Attachment(
        todo_id=todo.id, s3_key=key, filename=filename, content_type=content_type, size=len(data)
    )
    session.add(attachment)
    try:
        await session.commit()
    except Exception:
        await storage.delete([key])  # do not leave a file nobody can see
        raise
    return AttachmentPublic.model_validate(attachment)


@router.get("")
async def list_attachments(todo: OwnTodo, session: SessionDep) -> list[AttachmentPublic]:
    query = (
        select(Attachment).where(Attachment.todo_id == todo.id).order_by(col(Attachment.created_at))
    )
    return [AttachmentPublic.model_validate(row) for row in (await session.exec(query)).all()]


@router.get("/{attachment_id}")
async def download(attachment: OwnAttachment, storage: StorageDep) -> StreamingResponse:
    try:
        chunks = await storage.open(attachment.s3_key)
    except S3_ERRORS:
        log.exception("S3 download failed")
        raise HTTPException(status.HTTP_502_BAD_GATEWAY, "File storage is unavailable") from None
    headers = {
        # "attachment" makes the browser save the file instead of opening it inside our site.
        "Content-Disposition": f"attachment; filename*=UTF-8''{quote(attachment.filename)}",
        "Content-Length": str(attachment.size),
        "X-Content-Type-Options": "nosniff",
        "Cache-Control": "private, no-store",
    }
    return StreamingResponse(chunks, media_type=attachment.content_type, headers=headers)


@router.delete("/{attachment_id}", status_code=status.HTTP_204_NO_CONTENT)
async def delete_attachment(
    attachment: OwnAttachment, session: SessionDep, storage: StorageDep
) -> None:
    key = attachment.s3_key
    await session.delete(attachment)
    await session.commit()
    try:
        await storage.delete([key])
    except S3_ERRORS:
        log.exception("could not delete S3 object", extra={"fields": {"keys": [key]}})
