import asyncio
import logging

from fastapi import APIRouter, HTTPException, status
from sqlmodel import select

from app.deps import SessionDep

router = APIRouter(prefix="/api", tags=["health"])
log = logging.getLogger("app.health")


@router.get("/health")
async def health() -> dict[str, str]:
    """Liveness: the process answers. It does not touch the database."""
    return {"status": "ok"}


@router.get("/ready")
async def ready(session: SessionDep) -> dict[str, str]:
    """Readiness: the database answers too."""
    try:
        async with asyncio.timeout(3):
            await session.exec(select(1))
    except Exception as error:
        log.warning("database check failed: %s", type(error).__name__)
        raise HTTPException(status.HTTP_503_SERVICE_UNAVAILABLE, "Database not ready") from None
    return {"status": "ready"}
