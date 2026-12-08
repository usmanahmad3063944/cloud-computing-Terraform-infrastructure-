// Every call uses the relative path /api, so the same build works behind any load balancer.

export type Priority = "low" | "medium" | "high";
export type Status = "all" | "active" | "done";
export type Sort =
  "-created_at" | "created_at" | "due_date" | "-due_date" | "-priority" | "priority" | "title";

export interface User {
  id: string;
  email: string;
  name: string;
}
export interface Todo {
  id: string;
  title: string;
  description: string;
  done: boolean;
  due_date: string | null;
  priority: Priority;
  created_at: string;
  updated_at: string;
  attachment_count: number;
}
export interface TodoPage {
  items: Todo[];
  total: number;
  limit: number;
  offset: number;
}
export interface Attachment {
  id: string;
  filename: string;
  content_type: string;
  size: number;
  created_at: string;
}
export type TodoInput = Pick<Todo, "title" | "description" | "due_date" | "priority">;
export interface TodoQuery {
  q: string;
  status: Status;
  sort: Sort;
  limit: number;
  offset: number;
}

export class ApiError extends Error {
  constructor(
    public status: number,
    message: string,
  ) {
    super(message);
  }
}

// Only one refresh runs at a time. Requests that fail together share it.
let refreshing: Promise<boolean> | null = null;
function refreshSession(): Promise<boolean> {
  refreshing ??= fetch("/api/auth/refresh", { method: "POST" })
    .then((response) => response.ok)
    .catch(() => false)
    .finally(() => {
      refreshing = null;
    });
  return refreshing;
}

async function errorFrom(response: Response): Promise<ApiError> {
  const body: unknown = await response.json().catch(() => null);
  const detail = (body as { detail?: unknown } | null)?.detail;
  const message = typeof detail === "string" ? detail : `Request failed (${response.status})`;
  return new ApiError(response.status, message);
}

async function request<T>(path: string, init: RequestInit = {}): Promise<T> {
  let response = await fetch(`/api${path}`, init);
  // The access token lives 15 minutes. On 401, get a new one and try once more.
  const canRefresh = !path.startsWith("/auth/") || path === "/auth/me";
  if (response.status === 401 && canRefresh && (await refreshSession())) {
    response = await fetch(`/api${path}`, init);
  }
  if (!response.ok) throw await errorFrom(response);
  return (response.status === 204 ? undefined : await response.json()) as T;
}

const json = (method: string, body: unknown): RequestInit => ({
  method,
  headers: { "Content-Type": "application/json" },
  body: JSON.stringify(body),
});

export const api = {
  me: () => request<User>("/auth/me"),
  signUp: (body: { name: string; email: string; password: string }) =>
    request<User>("/auth/signup", json("POST", body)),
  logIn: (body: { email: string; password: string }) =>
    request<User>("/auth/login", json("POST", body)),
  logOut: () => request<void>("/auth/logout", { method: "POST" }),

  listTodos: (query: TodoQuery) => {
    const params = new URLSearchParams(Object.entries(query).map(([k, v]) => [k, String(v)]));
    return request<TodoPage>(`/todos?${params}`);
  },
  createTodo: (body: TodoInput) => request<Todo>("/todos", json("POST", body)),
  updateTodo: (id: string, body: Partial<TodoInput & { done: boolean }>) =>
    request<Todo>(`/todos/${id}`, json("PATCH", body)),
  deleteTodo: (id: string) => request<void>(`/todos/${id}`, { method: "DELETE" }),

  listAttachments: (todoId: string) => request<Attachment[]>(`/todos/${todoId}/attachments`),
  uploadAttachment: (todoId: string, file: File) => {
    const body = new FormData();
    body.append("file", file);
    return request<Attachment>(`/todos/${todoId}/attachments`, { method: "POST", body });
  },
  deleteAttachment: (todoId: string, id: string) =>
    request<void>(`/todos/${todoId}/attachments/${id}`, { method: "DELETE" }),
  attachmentUrl: (todoId: string, id: string) => `/api/todos/${todoId}/attachments/${id}`,
};
