import { zodResolver } from "@hookform/resolvers/zod";
import { useForm } from "react-hook-form";
import { z } from "zod";
import type { Todo, TodoInput } from "../api";
import { Field, TextField } from "./Field";

const schema = z.object({
  title: z.string().trim().min(1, "Enter a title").max(200, "Use at most 200 characters"),
  description: z.string().max(5000, "Use at most 5000 characters"),
  due_date: z.string(),
  priority: z.enum(["low", "medium", "high"]),
});

export function TodoForm(props: {
  todo?: Todo;
  submit: string;
  busy: boolean;
  error?: string;
  /** Resolves when the save worked. A new-todo form is then cleared. */
  onSave: (values: TodoInput) => Promise<unknown>;
  onCancel?: () => void;
}) {
  const { todo } = props;
  const form = useForm({
    resolver: zodResolver(schema),
    defaultValues: {
      title: todo?.title ?? "",
      description: todo?.description ?? "",
      due_date: todo?.due_date ?? "",
      priority: todo?.priority ?? "medium",
    },
  });
  const { errors } = form.formState;
  const save = form.handleSubmit(async (values) => {
    try {
      await props.onSave({ ...values, due_date: values.due_date || null });
      if (!todo) form.reset();
    } catch {
      // The message is shown through props.error. Keep what the user typed.
    }
  });
  return (
    <form className="space-y-3" onSubmit={save} noValidate>
      <TextField label="Title" error={errors.title?.message} {...form.register("title")} />
      <Field label="Description" error={errors.description?.message}>
        {(wiring) => (
          <textarea className="input" rows={2} {...wiring} {...form.register("description")} />
        )}
      </Field>
      <div className="grid gap-3 sm:grid-cols-2">
        <TextField label="Due date" type="date" {...form.register("due_date")} />
        <Field label="Priority">
          {(wiring) => (
            <select className="input" {...wiring} {...form.register("priority")}>
              <option value="low">Low</option>
              <option value="medium">Medium</option>
              <option value="high">High</option>
            </select>
          )}
        </Field>
      </div>
      {props.error && (
        <p role="alert" className="error">
          {props.error}
        </p>
      )}
      <div className="flex gap-2">
        <button className="btn btn-primary" disabled={props.busy}>
          {props.submit}
        </button>
        {props.onCancel && (
          <button type="button" className="btn" onClick={props.onCancel}>
            Cancel
          </button>
        )}
      </div>
    </form>
  );
}
