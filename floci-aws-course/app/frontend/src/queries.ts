import {
  keepPreviousData,
  useMutation,
  useQuery,
  useQueryClient,
  type QueryKey,
} from "@tanstack/react-query";
import { useEffect, useState } from "react";
import { api, ApiError, type Todo, type TodoInput, type TodoPage, type TodoQuery } from "./api";

/** The logged-in user, or null when nobody is logged in. */
export function useUser() {
  return useQuery({
    queryKey: ["me"],
    queryFn: () =>
      api.me().catch((error: unknown) => {
        if (error instanceof ApiError && error.status === 401) return null;
        throw error;
      }),
    staleTime: Infinity,
  });
}

/** Returns `value` once it has stopped changing for `delay` ms. */
export function useDebounced<T>(value: T, delay = 300): T {
  const [debounced, setDebounced] = useState(value);
  useEffect(() => {
    const timer = setTimeout(() => setDebounced(value), delay);
    return () => clearTimeout(timer);
  }, [value, delay]);
  return debounced;
}

export function useTodos(query: TodoQuery) {
  return useQuery({
    queryKey: ["todos", query],
    queryFn: () => api.listTodos(query),
    placeholderData: keepPreviousData, // keep the old page on screen while the next one loads
  });
}

/** Optimistic: change the cached pages at once, and put them back if the server refuses. */
function useOptimistic<V>(
  mutationFn: (variables: V) => Promise<unknown>,
  change: (page: TodoPage, variables: V) => TodoPage,
) {
  const client = useQueryClient();
  return useMutation({
    mutationFn,
    onMutate: async (variables: V) => {
      await client.cancelQueries({ queryKey: ["todos"] });
      const before: [QueryKey, TodoPage | undefined][] = client.getQueriesData<TodoPage>({
        queryKey: ["todos"],
      });
      client.setQueriesData<TodoPage>({ queryKey: ["todos"] }, (page) =>
        page ? change(page, variables) : page,
      );
      return { before };
    },
    onError: (_error, _variables, context) => {
      context?.before.forEach(([key, page]) => client.setQueryData(key, page));
    },
    onSettled: () => client.invalidateQueries({ queryKey: ["todos"] }),
  });
}

type Update = { id: string; body: Partial<TodoInput & { done: boolean }> };

export const useUpdateTodo = () =>
  useOptimistic<Update>(
    ({ id, body }) => api.updateTodo(id, body),
    (page, { id, body }) => ({
      ...page,
      items: page.items.map((todo): Todo => (todo.id === id ? { ...todo, ...body } : todo)),
    }),
  );

export const useDeleteTodo = () =>
  useOptimistic<string>(
    (id) => api.deleteTodo(id),
    (page, id) => {
      const items = page.items.filter((todo) => todo.id !== id);
      return { ...page, items, total: page.total - (page.items.length - items.length) };
    },
  );

export function useCreateTodo() {
  const client = useQueryClient();
  return useMutation({
    mutationFn: api.createTodo,
    onSuccess: () => client.invalidateQueries({ queryKey: ["todos"] }),
  });
}

export function useAttachments(todoId: string) {
  const client = useQueryClient();
  const queryKey = ["attachments", todoId];
  const refresh = () =>
    Promise.all([
      client.invalidateQueries({ queryKey }),
      client.invalidateQueries({ queryKey: ["todos"] }), // the attachment count
    ]);
  return {
    list: useQuery({ queryKey, queryFn: () => api.listAttachments(todoId) }),
    upload: useMutation({
      mutationFn: (file: File) => api.uploadAttachment(todoId, file),
      onSuccess: refresh,
    }),
    remove: useMutation({
      mutationFn: (id: string) => api.deleteAttachment(todoId, id),
      onSuccess: refresh,
    }),
  };
}
