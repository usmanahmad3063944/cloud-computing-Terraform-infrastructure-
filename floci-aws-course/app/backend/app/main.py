"""The API. Every route starts with /api, because the load balancer sends /api/* here."""

import logging
from collections.abc import AsyncIterator
from contextlib import asynccontextmanager

from fastapi import FastAPI, Request
from fastapi.responses import JSONResponse
from sqlalchemy.exc import InterfaceError, OperationalError

from app.config import get_settings
from app.db import get_engine
from app.logs import RequestLogMiddleware, setup_logging
from app.routers import attachments, auth, health, todos


@asynccontextmanager
async def lifespan(_: FastAPI) -> AsyncIterator[None]:
    setup_logging(get_settings().log_level)
    yield
    await get_engine().dispose()


app = FastAPI(
    title="Todo API",
    version="1.0.0",
    docs_url="/api/docs",
    redoc_url=None,
    openapi_url="/api/openapi.json",
    lifespan=lifespan,
)
app.add_middleware(RequestLogMiddleware)


async def database_unavailable(_: Request, error: Exception) -> JSONResponse:
    """Without this the user would get a plain 500 while the database is down."""
    logging.getLogger("app.db").error("database unavailable: %s", type(error).__name__)
    return JSONResponse({"detail": "The database is unavailable. Try again soon."}, 503)


# OSError: no connection could be opened (refused, timed out, host name not found).
for error_type in (OSError, OperationalError, InterfaceError):
    app.add_exception_handler(error_type, database_unavailable)

for module in (health, auth, todos, attachments):
    app.include_router(module.router)
