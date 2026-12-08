import { zodResolver } from "@hookform/resolvers/zod";
import { useMutation, useQueryClient } from "@tanstack/react-query";
import { useForm } from "react-hook-form";
import { z } from "zod";
import { api } from "../api";
import { rememberUser } from "../client";
import { AuthCard } from "../components/AuthCard";
import { TextField } from "../components/Field";

const schema = z.object({
  email: z.email("Enter a valid email address"),
  password: z.string().min(1, "Enter your password"),
});

export function LogIn() {
  const client = useQueryClient();
  const form = useForm({
    resolver: zodResolver(schema),
    defaultValues: { email: "", password: "" },
  });
  // Storing the user makes GuestOnly redirect to the todos.
  const logIn = useMutation({
    mutationFn: api.logIn,
    onSuccess: (user) => rememberUser(client, user),
  });
  const { errors } = form.formState;
  return (
    <AuthCard
      title="Log in"
      submit="Log in"
      busy={logIn.isPending}
      error={logIn.error?.message}
      other={{ text: "No account yet?", link: "Sign up", to: "/signup" }}
      onSubmit={form.handleSubmit((values) => logIn.mutate(values))}
    >
      <TextField
        label="Email"
        type="email"
        autoComplete="email"
        error={errors.email?.message}
        {...form.register("email")}
      />
      <TextField
        label="Password"
        type="password"
        autoComplete="current-password"
        error={errors.password?.message}
        {...form.register("password")}
      />
    </AuthCard>
  );
}
