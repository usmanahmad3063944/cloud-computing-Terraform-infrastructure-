import { zodResolver } from "@hookform/resolvers/zod";
import { useMutation, useQueryClient } from "@tanstack/react-query";
import { useForm } from "react-hook-form";
import { z } from "zod";
import { api } from "../api";
import { rememberUser } from "../client";
import { AuthCard } from "../components/AuthCard";
import { TextField } from "../components/Field";

const schema = z.object({
  name: z.string().trim().min(1, "Enter your name").max(100),
  email: z.email("Enter a valid email address"),
  password: z.string().min(8, "Use at least 8 characters").max(128),
});

export function SignUp() {
  const client = useQueryClient();
  const form = useForm({
    resolver: zodResolver(schema),
    defaultValues: { name: "", email: "", password: "" },
  });
  const signUp = useMutation({
    mutationFn: api.signUp,
    onSuccess: (user) => rememberUser(client, user),
  });
  const { errors } = form.formState;
  return (
    <AuthCard
      title="Create your account"
      submit="Sign up"
      busy={signUp.isPending}
      error={signUp.error?.message}
      other={{ text: "Already have an account?", link: "Log in", to: "/login" }}
      onSubmit={form.handleSubmit((values) => signUp.mutate(values))}
    >
      <TextField
        label="Name"
        autoComplete="name"
        error={errors.name?.message}
        {...form.register("name")}
      />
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
        autoComplete="new-password"
        error={errors.password?.message}
        {...form.register("password")}
      />
    </AuthCard>
  );
}
