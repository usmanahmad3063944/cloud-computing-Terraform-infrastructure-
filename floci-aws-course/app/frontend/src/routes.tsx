import { Link, type RouteObject } from "react-router";
import { GuestOnly, RequireUser } from "./components/Guards";
import { Home } from "./pages/Home";
import { LogIn } from "./pages/LogIn";
import { SignUp } from "./pages/SignUp";

const notFound = (
  <main className="mx-auto max-w-md p-8 text-center">
    <h1 className="mb-4 text-2xl font-semibold">Page not found</h1>
    <Link className="text-indigo-600 underline dark:text-indigo-400" to="/">
      Go to your todos
    </Link>
  </main>
);

export const routes: RouteObject[] = [
  { element: <RequireUser />, children: [{ path: "/", element: <Home /> }] },
  {
    element: <GuestOnly />,
    children: [
      { path: "/login", element: <LogIn /> },
      { path: "/signup", element: <SignUp /> },
    ],
  },
  { path: "*", element: notFound },
];
