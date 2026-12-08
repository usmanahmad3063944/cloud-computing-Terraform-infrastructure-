import { useMutation, useQueryClient } from "@tanstack/react-query";
import { useState } from "react";
import { api, type Sort, type Status } from "../api";
import { forgetUser } from "../client";
import { Field, TextField } from "../components/Field";
import { TodoForm } from "../components/TodoForm";
import { TodoItem } from "../components/TodoItem";
import { useCreateTodo, useDebounced, useTodos, useUser } from "../queries";

const PAGE_SIZE = 10;
const SORTS: Record<Sort, string> = {
  "-created_at": "Newest first",
  created_at: "Oldest first",
  due_date: "Due soonest",
  "-due_date": "Due latest",
  "-priority": "Highest priority",
  priority: "Lowest priority",
  title: "Title A–Z",
};

export function Home() {
  const client = useQueryClient();
  const user = useUser().data;
  const [search, setSearch] = useState("");
  const [status, setStatus] = useState<Status>("all");
  const [sort, setSort] = useState<Sort>("-created_at");
  const [page, setPage] = useState(0);
  const q = useDebounced(search.trim());
  const todos = useTodos({ q, status, sort, limit: PAGE_SIZE, offset: page * PAGE_SIZE });
  const create = useCreateTodo();

  const total = todos.data?.total ?? 0;
  const pages = Math.max(1, Math.ceil(total / PAGE_SIZE));
  // Deleting the last todo of the last page leaves an empty page: step back.
  if (todos.data && !todos.isPlaceholderData && page >= pages) setPage(pages - 1);

  // Forget the user only after the server ended the session and removed the cookies.
  const logOut = useMutation({ mutationFn: api.logOut, onSuccess: () => forgetUser(client) });

  return (
    <div className="mx-auto max-w-2xl space-y-6 p-4 sm:py-8">
      <header className="flex items-center gap-3">
        <h1 className="text-2xl font-semibold">Todos</h1>
        <span className="ml-auto min-w-0 truncate text-sm text-slate-600 dark:text-slate-400">
          {user?.name}
        </span>
        <button
          className="btn shrink-0"
          disabled={logOut.isPending}
          onClick={() => logOut.mutate()}
        >
          Log out
        </button>
      </header>
      {logOut.error && (
        <p role="alert" className="error">
          You are still logged in: {logOut.error.message}
        </p>
      )}
      <main className="space-y-6">
        <section className="card" aria-labelledby="new-todo">
          <h2 id="new-todo" className="mb-3 font-semibold">
            New todo
          </h2>
          <TodoForm
            submit="Add todo"
            busy={create.isPending}
            error={create.error?.message}
            onSave={create.mutateAsync}
          />
        </section>

        <section aria-label="Your todos" className="space-y-4">
          <div className="grid gap-3 sm:grid-cols-[1fr_auto_auto]">
            <TextField
              label="Search"
              type="search"
              maxLength={100}
              value={search}
              onChange={(event) => {
                setSearch(event.target.value);
                setPage(0);
              }}
            />
            <Field label="Show">
              {(wiring) => (
                <select
                  className="input"
                  {...wiring}
                  value={status}
                  onChange={(event) => {
                    setStatus(event.target.value as Status);
                    setPage(0);
                  }}
                >
                  <option value="all">All</option>
                  <option value="active">Active</option>
                  <option value="done">Done</option>
                </select>
              )}
            </Field>
            <Field label="Sort by">
              {(wiring) => (
                <select
                  className="input"
                  {...wiring}
                  value={sort}
                  onChange={(event) => {
                    setSort(event.target.value as Sort);
                    setPage(0);
                  }}
                >
                  {Object.entries(SORTS).map(([value, label]) => (
                    <option key={value} value={value}>
                      {label}
                    </option>
                  ))}
                </select>
              )}
            </Field>
          </div>

          {todos.isPending && <p role="status">Loading todos…</p>}
          {todos.isError && (
            <div role="alert" className="card text-center">
              <p className="error mb-3">Your todos could not be loaded: {todos.error.message}</p>
              <button className="btn" onClick={() => void todos.refetch()}>
                Try again
              </button>
            </div>
          )}
          {todos.data?.items.length === 0 && (
            <p className="card text-center text-slate-600 dark:text-slate-400">
              {q || status !== "all"
                ? "No todo matches."
                : "Nothing to do yet. Add your first todo."}
            </p>
          )}
          <ul className="space-y-3" aria-busy={todos.isPlaceholderData}>
            {todos.data?.items.map((todo) => (
              <TodoItem key={todo.id} todo={todo} />
            ))}
          </ul>

          {pages > 1 && (
            <nav aria-label="Pages" className="flex items-center justify-between">
              <button className="btn" disabled={page === 0} onClick={() => setPage(page - 1)}>
                Previous
              </button>
              <span className="text-sm">
                Page {page + 1} of {pages} ({total} todos)
              </span>
              <button
                className="btn"
                disabled={page + 1 >= pages}
                onClick={() => setPage(page + 1)}
              >
                Next
              </button>
            </nav>
          )}
        </section>
      </main>
    </div>
  );
}
