import { MutationCache, QueryCache, QueryClient } from "@tanstack/react-query";
import { ApiError, type User } from "./api";

const removeUserData = (client: QueryClient) =>
  client.removeQueries({ predicate: (query) => query.queryKey[0] !== "me" });

export function forgetUser(client: QueryClient) {
  client.setQueryData(["me"], null); // RequireUser now redirects to the login page
  removeUserData(client);
}

export function rememberUser(client: QueryClient, user: User) {
  // Clear again here: at log out the todo page was still open and may have refilled the cache.
  // A new user of this browser must never see the previous user's todos.
  removeUserData(client);
  client.setQueryData(["me"], user);
}

export function createClient(retries = 2): QueryClient {
  // A 401 here means the refresh failed too: the session is over.
  const onError = (error: Error) => {
    if (error instanceof ApiError && error.status === 401 && client.getQueryData(["me"])) {
      forgetUser(client);
    }
  };
  const client: QueryClient = new QueryClient({
    queryCache: new QueryCache({ onError }),
    mutationCache: new MutationCache({ onError }),
    defaultOptions: {
      queries: {
        // Retrying a 4xx gives the same answer. Retry only network and server errors.
        retry: (count, error) =>
          count < retries && !(error instanceof ApiError && error.status < 500),
      },
    },
  });
  return client;
}
