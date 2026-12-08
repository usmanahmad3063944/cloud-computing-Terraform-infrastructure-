import { useState } from "react";
import type { Priority, Todo } from "../api";
import { useDeleteTodo, useUpdateTodo } from "../queries";
import { Attachments } from "./Attachments";
import { TodoForm } from "./TodoForm";

const BADGE: Record<Priority, string> = {
  high: "bg-red-100 text-red-800 dark:bg-red-950 dark:text-red-300",
  medium: "bg-amber-100 text-amber-900 dark:bg-amber-950 dark:text-amber-300",
  low: "bg-slate-200 text-slate-700 dark:bg-slate-800 dark:text-slate-300",
};

/** Today as YYYY-MM-DD in the user's own time zone. */
const today = () => new Date().toLocaleDateString("sv-SE");

export function TodoItem({ todo }: { todo: Todo }) {
  const [panel, setPanel] = useState<"edit" | "files" | null>(null);
  const update = useUpdateTodo();
  const remove = useDeleteTodo();
  const overdue = !todo.done && todo.due_date !== null && todo.due_date < today();
  const toggle = (name: "edit" | "files") => setPanel(panel === name ? null : name);

  return (
    <li className="card space-y-3">
      <div className="flex items-start gap-3">
        <input
          type="checkbox"
          className="mt-1 size-5 shrink-0 accent-indigo-600"
          aria-label={`Done: ${todo.title}`}
          checked={todo.done}
          onChange={(event) => update.mutate({ id: todo.id, body: { done: event.target.checked } })}
        />
        <div className="min-w-0 flex-1">
          <h3 className={`font-medium break-words ${todo.done ? "line-through opacity-60" : ""}`}>
            {todo.title}
          </h3>
          {todo.description && (
            <p className="text-sm break-words whitespace-pre-wrap text-slate-600 dark:text-slate-400">
              {todo.description}
            </p>
          )}
          <p className="mt-1 flex flex-wrap items-center gap-2 text-xs">
            <span className={`rounded-full px-2 py-0.5 ${BADGE[todo.priority]}`}>
              {todo.priority}
            </span>
            {todo.due_date && (
              <span className={overdue ? "font-semibold text-red-700 dark:text-red-400" : ""}>
                {overdue ? "Overdue: " : "Due "}
                {todo.due_date}
              </span>
            )}
          </p>
        </div>
      </div>
      <div className="flex flex-wrap gap-2">
        <button
          className="btn py-1"
          aria-expanded={panel === "edit"}
          onClick={() => toggle("edit")}
        >
          Edit
        </button>
        <button
          className="btn py-1"
          aria-expanded={panel === "files"}
          onClick={() => toggle("files")}
        >
          Files ({todo.attachment_count})
        </button>
        <button
          className="btn btn-danger ml-auto py-1"
          aria-label={`Delete ${todo.title}`}
          onClick={() => {
            if (window.confirm(`Delete "${todo.title}" and its files?`)) remove.mutate(todo.id);
          }}
        >
          Delete
        </button>
      </div>
      {panel !== "edit" && update.error && (
        <p role="alert" className="error">
          Not saved: {update.error.message}
        </p>
      )}
      {remove.error && (
        <p role="alert" className="error">
          Not deleted: {remove.error.message}
        </p>
      )}
      {panel === "edit" && (
        <TodoForm
          todo={todo}
          submit="Save"
          busy={update.isPending}
          error={update.error?.message}
          onSave={async (body) => {
            await update.mutateAsync({ id: todo.id, body });
            setPanel(null);
          }}
          onCancel={() => setPanel(null)}
        />
      )}
      {panel === "files" && <Attachments todoId={todo.id} />}
    </li>
  );
}
