import type { FormEventHandler, ReactNode } from "react";
import { Link } from "react-router";

export function AuthCard(props: {
  title: string;
  submit: string;
  busy: boolean;
  error?: string;
  other: { text: string; link: string; to: string };
  onSubmit: FormEventHandler;
  children: ReactNode;
}) {
  return (
    <main className="mx-auto flex min-h-screen max-w-sm flex-col justify-center p-4">
      <form className="card space-y-4 p-6" onSubmit={props.onSubmit} noValidate>
        <h1 className="text-2xl font-semibold">{props.title}</h1>
        {props.children}
        {props.error && (
          <p role="alert" className="error">
            {props.error}
          </p>
        )}
        <button className="btn btn-primary w-full" disabled={props.busy}>
          {props.busy ? "Please wait…" : props.submit}
        </button>
        <p className="text-center text-sm">
          {props.other.text}{" "}
          <Link className="text-indigo-600 underline dark:text-indigo-400" to={props.other.to}>
            {props.other.link}
          </Link>
        </p>
      </form>
    </main>
  );
}
