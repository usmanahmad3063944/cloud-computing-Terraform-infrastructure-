# The todo app (Phase A)

The app students deploy on Floci. Students do **not** write app code: they pull the published images. This page is for the instructor.

| Part | Built with | Container | Port |
|---|---|---|---|
| `frontend/` | React, TypeScript, Vite, Tailwind CSS, React Router, TanStack Query, React Hook Form, Zod | nginx, non-root (user 101) | 80 |
| `backend/` | FastAPI, SQLModel (async, asyncpg), Alembic, boto3 | Python, non-root (user 10001) | 8000 |
| Database | Postgres 17 (official image) | | 5432 |

Exact versions: [versions.md](../versions.md).

## Run it locally (no AWS, no Terraform)

In PowerShell, from this folder:

```powershell
docker compose up -d --build
```

Open http://localhost:8090. Demo accounts: `alice@example.com` and `bob@example.com`, password `demo-password`. API documentation: http://localhost:8090/api/docs.

```powershell
..\scripts\smoke-test.ps1 -BaseUrl http://localhost:8090
```

```powershell
docker compose down -v
```

The last command stops everything and deletes the local data. In this local run a small nginx (`gateway`) plays the load balancer, and a private Floci (`s3`) holds the attachments. Neither touches the course's Floci on port 4566.

## Backend settings (environment variables)

| Variable | Needed | Meaning |
|---|---|---|
| `DB_PASSWORD` | yes | Database password (ECS: from SSM) |
| `JWT_SECRET` | yes | Signs the login tokens, at least 32 characters (ECS: from SSM) |
| `S3_BUCKET` | yes | Bucket for attachments |
| `DB_HOST`, `DB_PORT`, `DB_NAME`, `DB_USER` | no | Default `localhost`, `5432`, `todo`, `todo` |
| `COOKIE_SECURE` | no | Default `true` (HTTPS only). Set `false` for plain HTTP on localhost, or login does not stick |
| `S3_FORCE_PATH_STYLE` | no | `true` on Floci, default `false` for AWS |
| `AWS_ENDPOINT_URL` | no | `http://floci:4566` on Floci; leave unset on AWS |
| `AWS_REGION` | yes | Read by boto3 |
| `ACCESS_TOKEN_MINUTES`, `REFRESH_TOKEN_DAYS`, `LOG_LEVEL` | no | Default `15`, `7`, `INFO` |

## Design choices

- **Migrations run when the container starts** (`app/serve.py`), before the API. A Postgres advisory lock makes tasks that start together take turns.
- **Search** uses `ILIKE '%text%'` on title and description. A normal index cannot help when the text starts with `%`, so the migration creates trigram (`pg_trgm`) GIN indexes.
- **Async SQLModel:** the SQLModel docs do not describe async yet, but the package ships `sqlmodel.ext.asyncio.session.AsyncSession`. We use that.
- **Login:** Argon2 password hashes. A 15-minute access token and a 7-day refresh token, both in `HttpOnly`, `SameSite=strict` cookies. Each refresh token works once and is stored in the database, so log out really ends it. If an old one comes back, every session of that user ends.
- **After log out** a copied access token would still work until it expires (at most 15 minutes), because access tokens are not looked up in the database.
- **Attachments:** PNG, JPEG, GIF, WebP or PDF, up to 5 MB, 10 per todo. The type is read from the file's content. Files are always sent as downloads.
- **Not included:** rate limiting of login attempts, email verification, password reset.

## Tests

Backend (needs a throwaway Postgres):

```powershell
docker run -d --name todo-test-db -p 127.0.0.1:55432:5432 -e POSTGRES_DB=todo_test -e POSTGRES_USER=todo -e POSTGRES_PASSWORD=test-password public.ecr.aws/docker/library/postgres:17.12-alpine
```

```powershell
cd backend; uv run ruff check .; uv run ruff format --check .; uv run pytest; cd ..
```

```powershell
docker rm -f todo-test-db
```

Frontend:

```powershell
cd frontend; npm ci; npm run lint; npm test; npm run build; cd ..
```

## Publish to GHCR (instructor only)

Replace `OWNER` with your GitHub user name in lower case. Log in first with `docker login ghcr.io`, using a token that has `write:packages`. Build on an amd64 machine, then make both packages **public** on GitHub.

```powershell
docker compose build
```

```powershell
docker tag todo-backend:1.0.0 ghcr.io/OWNER/todo-backend:1.0.0; docker tag todo-frontend:1.0.0 ghcr.io/OWNER/todo-frontend:1.0.0
```

```powershell
docker push ghcr.io/OWNER/todo-backend:1.0.0; docker push ghcr.io/OWNER/todo-frontend:1.0.0
```
