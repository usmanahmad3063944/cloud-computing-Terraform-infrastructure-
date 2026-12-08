from httpx import AsyncClient, Response

from app.config import get_settings
from app.routers.attachments import safe_filename
from tests.conftest import FakeStorage

PNG = b"\x89PNG\r\n\x1a\n" + b"0" * 20


async def new_todo(c: AsyncClient) -> str:
    return f"/api/todos/{(await c.post('/api/todos', json={'title': 'T'})).json()['id']}"


async def upload(c: AsyncClient, todo: str, data: bytes = PNG, name: str = "a.png") -> Response:
    return await c.post(f"{todo}/attachments", files={"file": (name, data, "image/png")})


async def test_upload_list_download_delete(alice: AsyncClient, storage: FakeStorage) -> None:
    todo = await new_todo(alice)
    created = await upload(alice, todo, name="../my photo.png")
    assert created.status_code == 201, created.text
    attachment = created.json()
    assert (attachment["filename"], attachment["size"]) == ("my_photo.png", len(PNG))
    assert "s3_key" not in attachment

    user_id = (await alice.get("/api/auth/me")).json()["id"]
    (key,) = storage.files
    assert key.startswith(f"users/{user_id}/todos/{todo.split('/')[-1]}/")
    assert key.endswith("-my_photo.png")

    assert (await alice.get(f"{todo}/attachments")).json() == [attachment]
    assert (await alice.get(todo)).json()["attachment_count"] == 1
    assert (await alice.get("/api/todos")).json()["items"][0]["attachment_count"] == 1

    url = f"{todo}/attachments/{attachment['id']}"
    file = await alice.get(url)
    assert file.content == PNG
    assert file.headers["content-type"] == "image/png"
    assert file.headers["content-disposition"].startswith("attachment")
    assert file.headers["x-content-type-options"] == "nosniff"

    assert (await alice.delete(url)).status_code == 204
    assert storage.files == {}
    assert (await alice.get(url)).status_code == 404


async def test_type_is_read_from_the_content(alice: AsyncClient, storage: FakeStorage) -> None:
    todo = await new_todo(alice)
    assert (await upload(alice, todo, b"<script>alert(1)</script>")).status_code == 415
    assert (await upload(alice, todo, b"%PDF-1.7 x")).json()["content_type"] == "application/pdf"


async def test_size_limit(alice: AsyncClient, storage: FakeStorage) -> None:
    todo = await new_todo(alice)
    limit = get_settings().max_upload_bytes
    assert (await upload(alice, todo, PNG.ljust(limit, b"0"))).status_code == 201
    assert (await upload(alice, todo, PNG.ljust(limit + 1, b"0"))).status_code == 413
    assert len(storage.files) == 1


async def test_count_limit(alice: AsyncClient) -> None:
    todo = await new_todo(alice)
    for _ in range(get_settings().max_attachments_per_todo):
        assert (await upload(alice, todo)).status_code == 201
    assert (await upload(alice, todo)).status_code == 409


async def test_other_users_are_refused(alice: AsyncClient, bob: AsyncClient) -> None:
    todo = await new_todo(alice)
    url = f"{todo}/attachments/{(await upload(alice, todo)).json()['id']}"
    assert (await upload(bob, todo)).status_code == 404
    assert (await bob.get(f"{todo}/attachments")).status_code == 404
    assert (await bob.get(url)).status_code == 404
    assert (await bob.delete(url)).status_code == 404
    # Bob's own todo in the path does not give access to Alice's file either.
    mixed = f"{await new_todo(bob)}/attachments/{url.split('/')[-1]}"
    assert (await bob.get(mixed)).status_code == 404


async def test_deleting_a_todo_deletes_its_files(alice: AsyncClient, storage: FakeStorage) -> None:
    todo = await new_todo(alice)
    await upload(alice, todo)
    await upload(alice, todo)
    assert len(storage.files) == 2
    assert (await alice.delete(todo)).status_code == 204
    assert storage.files == {}


def test_safe_filename() -> None:
    assert safe_filename("C:\\x\\r\u00e9sum\u00e9 1.pdf") == "r_sum_1.pdf"
    assert safe_filename("...") == safe_filename(None) == "file"
