import { screen, waitFor } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { expect, test } from "vitest";
import { fakeServer, page, renderApp, todo, USER } from "./test/server";

const loggedOut = {
  "GET /api/auth/me": () => [401, { detail: "Not logged in" }] as [number, unknown],
  "POST /api/auth/refresh": () => [401, { detail: "Please log in again" }] as [number, unknown],
};

test("a visitor who is not logged in is sent to the login page", async () => {
  fakeServer(loggedOut);
  const router = renderApp("/");
  expect(await screen.findByRole("heading", { name: "Log in" })).toBeVisible();
  expect(router.state.location.pathname).toBe("/login");
});

test("a logged-in user skips the login page", async () => {
  fakeServer({ "GET /api/auth/me": () => [200, USER], "GET /api/todos": () => [200, page([])] });
  const router = renderApp("/login");
  expect(await screen.findByText(/Add your first todo/)).toBeVisible();
  expect(router.state.location.pathname).toBe("/");
});

test("the login form checks its fields before calling the server", async () => {
  const calls = fakeServer(loggedOut);
  renderApp("/login");
  await userEvent.type(await screen.findByLabelText("Email"), "nope");
  await userEvent.click(screen.getByRole("button", { name: "Log in" }));
  expect(await screen.findByText("Enter a valid email address")).toBeVisible();
  expect(screen.getByLabelText("Email")).toBeInvalid();
  expect(screen.getByText("Enter your password")).toBeVisible();
  expect(calls.some((call) => call.url.pathname === "/api/auth/login")).toBe(false);
});

test("logging in: a wrong password shows the error, the right one opens the todos", async () => {
  const calls = fakeServer({
    ...loggedOut,
    "POST /api/auth/login": ({ body }) =>
      (body as { password: string }).password === "right"
        ? [200, USER]
        : [401, { detail: "Wrong email or password" }],
    "GET /api/todos": () => [200, page([todo("1", "Buy milk")])],
  });
  renderApp("/login");
  await userEvent.type(await screen.findByLabelText("Email"), USER.email);
  await userEvent.type(screen.getByLabelText("Password"), "wrong");
  await userEvent.click(screen.getByRole("button", { name: "Log in" }));
  expect(await screen.findByRole("alert")).toHaveTextContent("Wrong email or password");

  await userEvent.clear(screen.getByLabelText("Password"));
  await userEvent.type(screen.getByLabelText("Password"), "right");
  await userEvent.click(screen.getByRole("button", { name: "Log in" }));
  expect(await screen.findByText("Buy milk")).toBeVisible();
  expect(calls.filter((call) => call.url.pathname === "/api/auth/login")).toHaveLength(2);
});

test("signing up needs a password of 8 characters", async () => {
  const calls = fakeServer({
    ...loggedOut,
    "POST /api/auth/signup": () => [201, USER],
    "GET /api/todos": () => [200, page([])],
  });
  renderApp("/signup");
  await userEvent.type(await screen.findByLabelText("Name"), "Alice");
  await userEvent.type(screen.getByLabelText("Email"), USER.email);
  await userEvent.type(screen.getByLabelText("Password"), "short");
  await userEvent.click(screen.getByRole("button", { name: "Sign up" }));
  expect(await screen.findByText("Use at least 8 characters")).toBeVisible();
  await userEvent.type(screen.getByLabelText("Password"), "-but-longer");
  await userEvent.click(screen.getByRole("button", { name: "Sign up" }));
  expect(await screen.findByRole("heading", { name: "Todos" })).toBeVisible();
  expect(calls.find((call) => call.url.pathname === "/api/auth/signup")?.body).toEqual({
    name: "Alice",
    email: USER.email,
    password: "short-but-longer",
  });
});

test("an expired access token is refreshed and the request is repeated", async () => {
  let fresh = false;
  const calls = fakeServer({
    "GET /api/auth/me": () => [200, USER],
    "GET /api/todos": () => (fresh ? [200, page([todo("1", "Buy milk")])] : [401, {}]),
    "POST /api/auth/refresh": () => {
      fresh = true;
      return [200, USER];
    },
  });
  renderApp("/");
  expect(await screen.findByText("Buy milk")).toBeVisible();
  expect(calls.filter((call) => call.url.pathname === "/api/auth/refresh")).toHaveLength(1);
});

test("when the session is over, the user goes back to the login page", async () => {
  fakeServer({
    "GET /api/auth/me": () => [200, USER],
    "GET /api/todos": () => [401, {}],
    "POST /api/auth/refresh": () => [401, {}],
  });
  const router = renderApp("/");
  await waitFor(() => expect(router.state.location.pathname).toBe("/login"));
});

test("log out leaves only when the server confirmed it", async () => {
  let works = false;
  fakeServer({
    "GET /api/auth/me": () => [200, USER],
    "GET /api/todos": () => [200, page([todo("1", "Secret")])],
    "POST /api/auth/logout": () => (works ? [204] : [500, {}]),
  });
  const router = renderApp("/");
  await screen.findByText("Secret");
  await userEvent.click(screen.getByRole("button", { name: "Log out" }));
  expect(await screen.findByText(/You are still logged in/)).toBeVisible();
  expect(router.state.location.pathname).toBe("/");

  works = true;
  await userEvent.click(screen.getByRole("button", { name: "Log out" }));
  await waitFor(() => expect(router.state.location.pathname).toBe("/login"));
  expect(screen.queryByText("Secret")).not.toBeInTheDocument();
});

test("the next user of the browser never sees the previous user's todos", async () => {
  let slow = false;
  fakeServer({
    ...loggedOut,
    "GET /api/auth/me": () => [200, USER],
    "GET /api/todos": () =>
      slow ? new Promise(() => undefined) : [200, page([todo("1", "Secret")])],
    "POST /api/auth/logout": () => [204],
    "POST /api/auth/login": () => [200, { ...USER, id: "u2", name: "Bob" }],
  });
  renderApp("/");
  await screen.findByText("Secret");
  await userEvent.click(screen.getByRole("button", { name: "Log out" }));
  slow = true; // Bob's list never arrives, so anything on screen would come from the cache
  await userEvent.type(await screen.findByLabelText("Email"), "bob@example.com");
  await userEvent.type(screen.getByLabelText("Password"), "right");
  await userEvent.click(screen.getByRole("button", { name: "Log in" }));
  expect(await screen.findByText("Bob")).toBeVisible();
  expect(screen.getByText("Loading todos…")).toBeVisible();
  expect(screen.queryByText("Secret")).not.toBeInTheDocument();
});
