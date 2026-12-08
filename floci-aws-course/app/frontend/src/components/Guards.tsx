import type { ReactNode } from "react";
import { Navigate, Outlet } from "react-router";
import type { User } from "../api";
import { useUser } from "../queries";

function Guard({ children }: { children: (user: User | null) => ReactNode }) {
  const { data, isPending, isError, refetch } = useUser();
  if (isPending) {
    return (
      <p role="status" className="p-8 text-center text-slate-500">
        Loading…
      </p>
    );
  }
  if (isError) {
    return (
      <div role="alert" className="p-8 text-center">
        <p className="error mb-3">The server cannot be reached.</p>
        <button className="btn" onClick={() => void refetch()}>
          Try again
        </button>
      </div>
    );
  }
  return children(data);
}

/** Pages for logged-in users. Everyone else goes to the login page. */
export const RequireUser = () => (
  <Guard>{(user) => (user ? <Outlet /> : <Navigate to="/login" replace />)}</Guard>
);

/** Login and sign-up. A logged-in user goes straight to the todos. */
export const GuestOnly = () => (
  <Guard>{(user) => (user ? <Navigate to="/" replace /> : <Outlet />)}</Guard>
);
