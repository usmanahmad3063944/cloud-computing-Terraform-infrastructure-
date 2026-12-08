import uuid
from datetime import timedelta

from httpx import AsyncClient
from sqlalchemy import text
from sqlmodel.ext.asyncio.session import AsyncSession

from app.db import get_session
from app.main import app
from app.models import utcnow
from app.security import create_token
from tests.conftest import PASSWORD


async def test_health_and_ready(client: AsyncClient) -> None:
    assert (await client.get("/api/health")).json() == {"status": "ok"}
    assert (await client.get("/api/ready")).json() == {"status": "ready"}


async def test_sign_up_logs_in_with_safe_cookies(client: AsyncClient) -> None:
    body = {"email": "New@Example.com", "name": "New", "password": PASSWORD}
    response = await client.post("/api/auth/signup", json=body)
    assert response.status_code == 201
    assert response.json()["email"] == "new@example.com"
    assert "password" not in response.text
    cookies = response.headers.get_list("set-cookie")
    assert len(cookies) == 2
    for cookie in cookies:
        assert "HttpOnly" in cookie
        assert "samesite=strict" in cookie.lower()
    assert (await client.get("/api/auth/me")).json()["name"] == "New"


async def test_password_is_stored_as_argon2(alice: AsyncClient, session: AsyncSession) -> None:
    stored = (await session.execute(text("SELECT hashed_password FROM users"))).scalar_one()
    assert stored.startswith("$argon2id$")


async def test_duplicate_email_is_refused(alice: AsyncClient, client: AsyncClient) -> None:
    body = {"email": "ALICE@example.com", "name": "x", "password": PASSWORD}
    assert (await client.post("/api/auth/signup", json=body)).status_code == 409


async def test_weak_input_is_refused(client: AsyncClient) -> None:
    for change in ({"password": "short"}, {"email": "nope"}, {"name": "  "}):
        body = {"email": "a@example.com", "name": "A", "password": PASSWORD} | change
        assert (await client.post("/api/auth/signup", json=body)).status_code == 422


async def test_log_in(alice: AsyncClient, client: AsyncClient) -> None:
    good = {"email": "alice@example.com", "password": PASSWORD}
    wrong = await client.post("/api/auth/login", json=good | {"password": "wrong"})
    unknown = await client.post("/api/auth/login", json=good | {"email": "who@example.com"})
    assert wrong.status_code == unknown.status_code == 401
    assert wrong.json() == unknown.json()  # the answer does not reveal which emails exist
    assert (await client.post("/api/auth/login", json=good)).status_code == 200
    assert (await client.get("/api/auth/me")).status_code == 200


async def test_not_logged_in(client: AsyncClient) -> None:
    assert (await client.get("/api/auth/me")).status_code == 401
    assert (await client.get("/api/todos")).status_code == 401
    assert (await client.post("/api/auth/refresh")).status_code == 401


async def test_bad_access_tokens(alice: AsyncClient, client: AsyncClient) -> None:
    user_id = uuid.UUID((await alice.get("/api/auth/me")).json()["id"])
    expired = create_token(user_id, "access", uuid.uuid4(), utcnow() - timedelta(minutes=1))
    wrong_kind = create_token(user_id, "refresh", uuid.uuid4(), utcnow() + timedelta(minutes=1))
    for token in (expired, wrong_kind, "garbage"):
        response = await client.get("/api/auth/me", headers={"Cookie": f"access_token={token}"})
        assert response.status_code == 401


async def test_refresh_rotates_the_token(alice: AsyncClient) -> None:
    before = alice.cookies["refresh_token"]
    assert (await alice.post("/api/auth/refresh")).status_code == 200
    assert alice.cookies["refresh_token"] != before


async def test_reusing_an_old_refresh_token_ends_every_session(
    alice: AsyncClient, client: AsyncClient, session: AsyncSession
) -> None:
    stolen = {"Cookie": f"refresh_token={alice.cookies['refresh_token']}"}
    assert (await alice.post("/api/auth/refresh")).status_code == 200
    # Within the grace period (two tabs) the old token still works.
    async with AsyncClient(transport=client._transport, base_url="http://test") as tab:
        assert (await tab.post("/api/auth/refresh", headers=stolen)).status_code == 200
    age = "UPDATE refresh_tokens SET rotated_at = now() - interval '1 hour'"
    age += " WHERE rotated_at IS NOT NULL"
    await session.execute(text(age))
    await session.commit()
    assert (await client.post("/api/auth/refresh", headers=stolen)).status_code == 401
    assert (await alice.post("/api/auth/refresh")).status_code == 401


async def test_log_out_revokes_the_refresh_token(alice: AsyncClient, client: AsyncClient) -> None:
    old = {"Cookie": f"refresh_token={alice.cookies['refresh_token']}"}
    assert (await alice.post("/api/auth/logout")).status_code == 204
    assert (await alice.get("/api/auth/me")).status_code == 401
    assert (await client.post("/api/auth/refresh", headers=old)).status_code == 401


async def test_database_down_gives_503(client: AsyncClient) -> None:
    async def no_database() -> None:
        raise ConnectionRefusedError

    app.dependency_overrides[get_session] = no_database
    response = await client.get("/api/auth/me", headers={"Cookie": "access_token=x"})
    assert response.status_code == 503
    assert "database is unavailable" in response.json()["detail"]
