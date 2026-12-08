import { useId, type ComponentProps, type ReactNode } from "react";

interface Wiring {
  id: string;
  "aria-invalid": boolean;
  "aria-describedby": string | undefined;
}

/** A label, a control and its error message, connected for screen readers. */
export function Field(props: {
  label: string;
  error?: string;
  children: (wiring: Wiring) => ReactNode;
}) {
  const id = useId();
  const errorId = `${id}-error`;
  return (
    <div>
      <label htmlFor={id} className="mb-1 block text-sm font-medium">
        {props.label}
      </label>
      {props.children({
        id,
        "aria-invalid": Boolean(props.error),
        "aria-describedby": props.error ? errorId : undefined,
      })}
      {props.error && (
        <p id={errorId} className="error mt-1">
          {props.error}
        </p>
      )}
    </div>
  );
}

export function TextField({
  label,
  error,
  ...input
}: { label: string; error?: string } & ComponentProps<"input">) {
  return (
    <Field label={label} error={error}>
      {(wiring) => <input className="input" {...wiring} {...input} />}
    </Field>
  );
}
