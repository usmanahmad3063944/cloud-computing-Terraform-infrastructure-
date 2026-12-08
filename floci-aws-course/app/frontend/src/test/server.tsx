import { QueryClientProvider } from "@tanstack/react-query";
import { render } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { vi } from "vitest";
import type { Todo } from "../api";
import { createClient } from "../client";
import { routes } from "../routes";

export const USER = { id: "u1", email: "alice@example.com", name: "Alice" };

export const todo = (id: string, title: string, more: Partial<Todo> = {}): Todo => ({
  id,
  title,
  description: "",
  done: false,
  due_date: null,
  priority: "medium",
  created_at: "2030-01-01T00:00:00Z",
  updated_at: "2030-01-01T00:00:00Z",
  attachment_count: 0,
  ...more,
});

export const page = (items: Todo[], total = items.length) => ({
  items,
  total,
  limit: 10,
  offset: 0,
});

export interface Call {
  method: string;
  url: URL;
  body: unknown;
}
type Reply = [status: number, body?: unknown];
type Handler = (call: Call) => Reply | Promise<Reply>;

/** Replaces fetch. Keys look like "GET /api/todos". Returns the list of calls made. */
export function fakeServer(handlers: Record<string, Handler>): Call[] {
  const calls: Call[] = [];
  vi.stubGlobal("fetch", async (path: string, init: RequestInit = {}) => {
    const url = new URL(path, "http://test");
    const method = init.method ?? "GET";
    const body = typeof init.body === "string" ? (JSON.parse(init.body) as unknown) : init.body;
    const call = { method, url, body };
    calls.push(call);
    const handler = handlers[`${method} ${url.pathname}`];
    const [status, reply] = handler ? await handler(call) : [404, { detail: "no handler" }];
    return new Response(status === 204 ? null : JSON.stringify(reply), { status });
  });
  return calls;
}

export function renderApp(path = "/") {
  const router = createMemoryRouter(routes, { initialEntries: [path] });
  render(
    <QueryClientProvider client={createClient(0)}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
  return router;
}
