# Phase A: the todo app (2026-11-29)

| Check | Result |
|---|---|
| Backend: Ruff, 26 pytest tests on real Postgres, `alembic check` | Pass |
| Frontend: ESLint, Prettier, `tsc`, 17 Vitest tests, build | Pass |
| Deliberate breaks, backend (owner checks, token type, revocation, file type) | 6 of 6 caught |
| Deliberate breaks, frontend | 4 of 6 caught at first. Two tests tightened, then all caught (7 with the login-time cache clearing) |
| `docker compose up -d --build`, then again | Exit 0 both times, data kept |
| `scripts/smoke-test.ps1` through the gateway | 27 of 27 (log: smoke-test.txt) |
| Database stopped | health 200, ready 503, login 503; recovers without restarting the backend |
| S3 stopped | upload 502 |
| 3 backends migrating one empty database at once | All succeed |
| Stop signal | Exits in 1.1 s, code 0 |
| Containers' users | backend 10001, frontend 101 (nginx master too) |
| Browser: login, add, search, tick, upload, download, refused file, 375 px, dark mode | Pass, console clean at load |
| Storage code against the course bucket `todo-attachments` | Works with the dummy keys, fails with none |
| Push to Floci ECR as `1.0.0-rc1` | Both pushed; backend pulled back |
| Publish to GHCR | **Not done**: instructor step |
| Running as ECS tasks behind the ALB | **Not done**: Steps 12-13 |

## Bugs found and fixed
1. After log out, the next user of the same browser could briefly see the previous user's cached todos. The cache is now cleared at login too.
2. Database down gave a plain 500. Now 503 with a message.
3. Zod tried to run generated code, which our Content-Security-Policy blocks (console error). Switched off.
4. `docker compose up --wait` exits 1 because the one-time seed container finishes. The gateway now waits for seed, and plain `up -d` is used.

## Findings
- On Windows a port published only on `127.0.0.1` makes `localhost` take 2.1 s per connection (IPv6 is tried first), against 0.03 s. Publish on `[::1]` as well.
- Docker Desktop had stopped while `todo-db` ran: the service recovered, but 5 ENIs of old tasks stay "in-use". They will block deleting sg-db at teardown.
