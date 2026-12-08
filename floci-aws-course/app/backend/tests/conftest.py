"""Tests run against a real Postgres, because search uses Postgres features (pg_trgm, ILIKE).

Start one first (see app/README.md). S3 is replaced by an in-memory fake.
"""

import os

# Set before any app module is imported. These are test values only.
os.environ.update(
    DB_HOST=os.environ.get("TEST_DB_HOST", "127.0.0.1"),
    DB_PORT=os.environ.get("TEST_DB_PORT", "55432"),
    DB_NAME="todo_test",
    DB_USER="todo",
    DB_PASSWORD="test-password",
    JWT_SECRET="test-secret-test-secret-test-secret-1234",
    COOKIE_SECURE="false",
    S3_BUCKET="test-bucket",
)

from collections.abc import AsyncIterator, Iterator  # noqa: E402

import pytest  # noqa: E402
from alembic import command  # noqa: E402
from alembic.config import Config  # noqa: E402
from httpx import ASGITransport, AsyncClient  # noqa: E402
from sqlalchemy import pool, text  # noqa: E402
from sqlalchemy.ext.asyncio import create_async_engine  # noqa: E402
from sqlmodel.ext.asyncio.session import AsyncSession  # noqa: E402

from app.config import get_settings  # noqa: E402
from app.db import get_session  # noqa: E402
from app.main import app  # noqa: E402
from app.storage import get_storage  # noqa: E402

PASSWORD = "correct horse battery"


class FakeStorage:
    def __init__(self) -> None:
        self.files: dict[str, bytes] = {}

    async def put(self, key: str, data: bytes, content_type: str) -> None:
        self.files[key] = data

    async def open(self, key: str) -> Iterator[bytes]:
        return iter([self.files[key]])

    async def delete(self, keys: list[str]) -> None:
        for key in keys:
            self.files.pop(key, None)


@pytest.fixture(scope="session")
def anyio_backend() -> str:
    return "asyncio"


@pytest.fixture(scope="session", autouse=True)
def migrated() -> None:
    """The real migrations build the test schema, so they are tested too."""
    command.upgrade(Config("alembic.ini"), "head")


@pytest.fixture
async def session() -> AsyncIterator[AsyncSession]:
    engine = create_async_engine(get_settings().database_url, poolclass=pool.NullPool)
    async with AsyncSession(engine, expire_on_commit=False) as db:
        await db.execute(text("TRUNCATE users CASCADE"))
        await db.commit()
        yield db
    await engine.dispose()


@pytest.fixture
async def storage(session: AsyncSession) -> AsyncIterator[FakeStorage]:
    fake = FakeStorage()
    engine = session.bind

    async def request_session() -> AsyncIterator[AsyncSession]:
        async with AsyncSession(engine, expire_on_commit=False) as db:
            yield db

    app.dependency_overrides[get_session] = request_session
    app.dependency_overrides[get_storage] = lambda: fake
    yield fake
    app.dependency_overrides.clear()


def new_client() -> AsyncClient:
    return AsyncClient(transport=ASGITransport(app=app), base_url="http://test")


@pytest.fixture
async def client(storage: FakeStorage) -> AsyncIterator[AsyncClient]:
    """A browser that is not logged in."""
    async with new_client() as c:
        yield c


async def sign_up(c: AsyncClient, email: str) -> None:
    body = {"email": email, "name": email.split("@")[0], "password": PASSWORD}
    assert (await c.post("/api/auth/signup", json=body)).status_code == 201


@pytest.fixture
async def alice(storage: FakeStorage) -> AsyncIterator[AsyncClient]:
    async with new_client() as c:
        await sign_up(c, "alice@example.com")
        yield c


@pytest.fixture
async def bob(storage: FakeStorage) -> AsyncIterator[AsyncClient]:
    async with new_client() as c:
        await sign_up(c, "bob@example.com")
        yield c
