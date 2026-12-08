from typing import Any

from httpx import AsyncClient


async def add(c: AsyncClient, title: str, **fields: Any) -> dict[str, Any]:
    response = await c.post("/api/todos", json={"title": title, **fields})
    assert response.status_code == 201, response.text
    return response.json()


async def titles(c: AsyncClient, **params: Any) -> list[str]:
    response = await c.get("/api/todos", params=params)
    assert response.status_code == 200, response.text
    return [todo["title"] for todo in response.json()["items"]]


async def test_create_read_update_delete(alice: AsyncClient) -> None:
    todo = await add(alice, "  Buy milk ", priority="high", due_date="2030-01-02")
    assert (todo["title"], todo["done"], todo["priority"]) == ("Buy milk", False, "high")
    url = f"/api/todos/{todo['id']}"
    assert (await alice.get(url)).json() == todo

    changed = (await alice.patch(url, json={"done": True})).json()
    assert (changed["done"], changed["title"], changed["due_date"]) == (
        True,
        "Buy milk",
        "2030-01-02",
    )
    assert changed["updated_at"] > todo["updated_at"]
    assert (await alice.patch(url, json={"due_date": None})).json()["due_date"] is None

    assert (await alice.delete(url)).status_code == 204
    assert (await alice.get(url)).status_code == 404


async def test_bad_input_is_refused(alice: AsyncClient) -> None:
    for body in ({"title": " "}, {"title": "x" * 201}, {"title": "x", "priority": "urgent"}):
        assert (await alice.post("/api/todos", json=body)).status_code == 422
    for params in ({"limit": 0}, {"limit": 101}, {"offset": -1}, {"sort": "password"}):
        assert (await alice.get("/api/todos", params=params)).status_code == 422


async def test_users_cannot_touch_each_others_todos(alice: AsyncClient, bob: AsyncClient) -> None:
    url = f"/api/todos/{(await add(alice, 'Private'))['id']}"
    assert await titles(bob) == []
    assert (await bob.get(url)).status_code == 404
    assert (await bob.patch(url, json={"title": "Hacked"})).status_code == 404
    assert (await bob.delete(url)).status_code == 404
    assert (await alice.get(url)).json()["title"] == "Private"


async def test_search(alice: AsyncClient) -> None:
    await add(alice, "Buy MILK")
    await add(alice, "Shopping", description="bread and milk")
    await add(alice, "100% done")
    await add(alice, "snake_case")
    assert sorted(await titles(alice, q="milk")) == ["Buy MILK", "Shopping"]
    assert await titles(alice, q="%") == ["100% done"]
    assert await titles(alice, q="_") == ["snake_case"]
    assert await titles(alice, q="' OR 1=1 --") == []


async def test_status_filter(alice: AsyncClient) -> None:
    done = await add(alice, "Done")
    await add(alice, "Active")
    await alice.patch(f"/api/todos/{done['id']}", json={"done": True})
    assert await titles(alice, status="done") == ["Done"]
    assert await titles(alice, status="active") == ["Active"]
    assert len(await titles(alice, status="all")) == 2


async def test_sort(alice: AsyncClient) -> None:
    await add(alice, "b", priority="low", due_date="2030-01-02")
    await add(alice, "C", priority="high")
    await add(alice, "a", priority="medium", due_date="2030-01-01")
    assert await titles(alice) == ["a", "C", "b"]
    assert await titles(alice, sort="created_at") == ["b", "C", "a"]
    assert await titles(alice, sort="title") == ["a", "b", "C"]
    assert await titles(alice, sort="-priority") == ["C", "a", "b"]
    assert await titles(alice, sort="due_date") == ["a", "b", "C"]
    assert await titles(alice, sort="-due_date") == ["b", "a", "C"]


async def test_pagination(alice: AsyncClient) -> None:
    for number in range(5):
        await add(alice, f"todo {number}")
    page = (await alice.get("/api/todos", params={"limit": 2, "offset": 2})).json()
    assert [todo["title"] for todo in page["items"]] == ["todo 2", "todo 1"]
    assert (page["total"], page["limit"], page["offset"]) == (5, 2, 2)
