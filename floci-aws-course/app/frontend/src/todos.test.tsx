import { screen, waitFor, within } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { expect, test, vi } from "vitest";
import type { Todo } from "./api";
import { fakeServer, page, renderApp, todo, USER } from "./test/server";

const me = { "GET /api/auth/me": () => [200, USER] as [number, unknown] };
const lists = (calls: ReturnType<typeof fakeServer>) =>
  calls.filter((call) => call.method === "GET" && call.url.pathname === "/api/todos");

test("adds a todo and clears the form", async () => {
  const items: Todo[] = [];
  const calls = fakeServer({
    ...me,
    "GET /api/todos": () => [200, page([...items])],
    "POST /api/todos": ({ body }) => {
      items.push(todo("1", (body as Todo).title));
      return [201, items[0]];
    },
  });
  renderApp();
  await userEvent.click(await screen.findByRole("button", { name: "Add todo" }));
  expect(await screen.findByText("Enter a title")).toBeVisible();

  await userEvent.type(screen.getByLabelText("Title"), "Buy milk");
  await userEvent.selectOptions(screen.getByLabelText("Priority"), "high");
  await userEvent.click(screen.getByRole("button", { name: "Add todo" }));
  expect(await screen.findByRole("heading", { name: "Buy milk" })).toBeVisible();
  expect(screen.getByLabelText("Title")).toHaveValue("");
  expect(calls.find((call) => call.method === "POST")?.body).toEqual({
    title: "Buy milk",
    description: "",
    due_date: null,
    priority: "high",
  });
});

test("search waits until typing stops, then asks the server once", async () => {
  const calls = fakeServer({ ...me, "GET /api/todos": () => [200, page([])] });
  renderApp();
  await userEvent.type(await screen.findByLabelText("Search"), "milk");
  expect(await screen.findByText("No todo matches.")).toBeVisible();
  expect(lists(calls).map((call) => call.url.searchParams.get("q"))).toEqual(["", "milk"]);
});

test("filter and sort are sent to the server", async () => {
  const calls = fakeServer({ ...me, "GET /api/todos": () => [200, page([])] });
  renderApp();
  await userEvent.selectOptions(await screen.findByLabelText("Show"), "done");
  await userEvent.selectOptions(screen.getByLabelText("Sort by"), "-priority");
  await waitFor(() => {
    const params = lists(calls).at(-1)?.url.searchParams;
    expect([params?.get("status"), params?.get("sort")]).toEqual(["done", "-priority"]);
  });
});

test("ticking a todo shows at once, and is undone if the server refuses", async () => {
  let answer: (reply: [number, unknown]) => void = () => undefined;
  let down = false;
  fakeServer({
    ...me,
    // Once the server is down, reloading the list cannot repair the checkbox: only the undo can.
    "GET /api/todos": () => (down ? [500, {}] : [200, page([todo("1", "Buy milk")])]),
    "PATCH /api/todos/1": () => new Promise((resolve) => (answer = resolve)),
  });
  renderApp();
  const box = await screen.findByRole("checkbox", { name: "Done: Buy milk" });
  await userEvent.click(box);
  expect(box).toBeChecked(); // the server has not answered yet
  down = true;
  answer([500, { detail: "Database is down" }]);
  expect(await screen.findByText("Not saved: Database is down")).toBeVisible();
  expect(box).not.toBeChecked();
});

test("delete asks first", async () => {
  let items = [todo("1", "Buy milk")];
  const calls = fakeServer({
    ...me,
    "GET /api/todos": () => [200, page(items)],
    "DELETE /api/todos/1": () => {
      items = [];
      return [204];
    },
  });
  const confirm = vi.fn().mockReturnValueOnce(false).mockReturnValueOnce(true);
  vi.stubGlobal("confirm", confirm);
  renderApp();
  const button = await screen.findByRole("button", { name: "Delete Buy milk" });
  await userEvent.click(button);
  expect(calls.some((call) => call.method === "DELETE")).toBe(false);
  await userEvent.click(button);
  expect(await screen.findByText(/Add your first todo/)).toBeVisible();
});

test("pages", async () => {
  const calls = fakeServer({ ...me, "GET /api/todos": () => [200, page([todo("1", "x")], 25)] });
  renderApp();
  const nav = within(await screen.findByRole("navigation", { name: "Pages" }));
  expect(nav.getByRole("button", { name: "Previous" })).toBeDisabled();
  await userEvent.click(nav.getByRole("button", { name: "Next" }));
  expect(await nav.findByText("Page 2 of 3 (25 todos)")).toBeVisible();
  await waitFor(() => expect(lists(calls).at(-1)?.url.searchParams.get("offset")).toBe("10"));
});

test("a failed load shows an error and can be retried", async () => {
  let works = false;
  fakeServer({
    ...me,
    "GET /api/todos": () => (works ? [200, page([todo("1", "Buy milk")])] : [503, {}]),
  });
  renderApp();
  expect(await screen.findByText(/could not be loaded/)).toBeVisible();
  works = true;
  await userEvent.click(screen.getByRole("button", { name: "Try again" }));
  expect(await screen.findByText("Buy milk")).toBeVisible();
});

test("uploads a file, and refuses one over 5 MB without sending it", async () => {
  const files: unknown[] = [];
  const calls = fakeServer({
    ...me,
    "GET /api/todos": () => [200, page([todo("1", "Buy milk")])],
    "GET /api/todos/1/attachments": () => [200, [...files]],
    "POST /api/todos/1/attachments": ({ body }) => {
      const file = (body as FormData).get("file") as File;
      files.push({ id: "a1", filename: file.name, size: file.size, content_type: file.type });
      return [201, files[0]];
    },
  });
  renderApp();
  await userEvent.click(await screen.findByRole("button", { name: "Files (0)" }));
  const input = await screen.findByLabelText(/Add a file/);

  const big = new File([new Uint8Array(5 * 1024 * 1024 + 1)], "big.png", { type: "image/png" });
  await userEvent.upload(input, big);
  expect(await screen.findByText("The limit is 5 MB")).toBeVisible();
  expect(calls.some((call) => call.method === "POST")).toBe(false);

  await userEvent.upload(input, new File(["x"], "small.png", { type: "image/png" }));
  const link = await screen.findByRole("link", { name: "small.png" });
  expect(link).toHaveAttribute("href", "/api/todos/1/attachments/a1");
  expect(screen.queryByText("The limit is 5 MB")).not.toBeInTheDocument();
});
