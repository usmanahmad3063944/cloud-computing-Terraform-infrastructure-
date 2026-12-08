# Pinned versions

The course has been tested only with these versions on **native Windows 11 (PowerShell)**. Do not use `latest`.

| Tool | Version | Student install command | Checked |
|---|---|---|---|
| Floci | 2.5.0 (released 2026-11-15), digest `sha256:a0fbf944d7f338cc0856f1ef83831ea749ff2be71956eb7a7fce08fc21458e19` | `floci/floci:2.5.0` (pulled by `docker compose`) | 2026-11-26 |
| Floci UI | 0.8.0 (released 2026-11-24), digest `sha256:834372c0690040d7894c7fbdbe298e6bb9f20a56343572f52cec0e2009de96a2` | `floci/floci-ui:0.8.0` (pulled by `docker compose`, opened at http://localhost:4500) | 2026-11-26 |
| Terraform | 1.17.2 (SHA256 checked against HashiCorp SUMS) | `winget install --id Hashicorp.Terraform --version 1.17.2 -e` | 2026-11-26 |
| Terraform AWS provider | 6.74.0 | pinned in `providers.tf` | 2026-11-26 |
| AWS CLI v2 | 2.42.4 | `msiexec /i https://awscli.amazonaws.com/AWSCLIV2-2.42.4.msi` | 2026-11-26 |
| Docker Desktop engine | 29.9.2 (WSL2 backend, Linux containers, rootful) | docker.com installer | 2026-11-26 |
| Docker Compose | v5.1.4 | bundled with Docker Desktop | 2026-11-26 |
| Windows PowerShell | 5.1 | built in | 2026-11-26 |
| Windows | 11 (agent: Home 10.0.26300) | â€” | 2026-11-26 |

Docker Desktop still uses WSL2 under the hood to run its Linux VM. Students do not open a Linux shell.

## Container images used by the infrastructure

| Image | Version | Used in | Checked |
|---|---|---|---|
| Postgres (official, Alpine) | `public.ecr.aws/docker/library/postgres:17.12-alpine` (17-alpine pointed here on 2026-11-27). Major 17 chosen over 18: the 18 images changed the data-directory layout most guides still describe | Step 11 database task | 2026-11-27 |

## The todo app (Phase A, checked on npm, PyPI and Docker Hub 2026-11-29)

| Part | Versions |
|---|---|
| Base images | `python:3.14.10-slim-trixie`, `node:26.13.1-alpine` (LTS), `nginxinc/nginx-unprivileged:1.30.6-alpine` (stable), `ghcr.io/astral-sh/uv:0.13.10` |
| Backend | FastAPI 0.165.0, Uvicorn 0.55.0, Pydantic 2.14.4, pydantic-settings 2.16.3, SQLModel 0.0.50, SQLAlchemy 2.1.9, asyncpg 0.32.0, Alembic 1.20.1, pwdlib 0.4.2, PyJWT 2.15.1, python-multipart 0.0.34, boto3 1.44.13 |
| Backend tools | pytest 9.2.0, httpx 0.29.0, Ruff 0.17.6 |
| Frontend | React 19.3.1, React Router 8.5.3, TanStack Query 5.108.4, React Hook Form 7.92.0, @hookform/resolvers 7.0.9, Zod 4.6.7, Tailwind CSS 4.3.5 |
| Frontend tools | Vite 8.4.0, TypeScript 6.0.3, Vitest 5.1.2, Testing Library (React 16.3.3), ESLint 10.16.0, typescript-eslint 8.74.0, Prettier 3.10.1 |

App image tags: `todo-backend:1.0.0` and `todo-frontend:1.0.0` (guide Part 2). On Floci they are built from `app/` and pushed to Floci ECR; students pull the GHCR copies `ghcr.io/saadirfan41/todo-*:1.0.0`, built by `.github/workflows/publish-images.yml` when a `v1.0.0` tag is pushed (actions pinned to release commits: checkout v7.0.1, setup-buildx v4.4.1, login v4.8.0, build-push v7.4.0; checked 2026-11-29). The older test tag `1.0.0-rc1` is no longer used.

Two are not the newest on purpose. **Python 3.14**, not 3.15: the FastAPI docs use 3.14, and asyncpg and uvloop do not list 3.15 yet. **TypeScript 6.0.3**, not 7.0.2: typescript-eslint 8.74.0 supports versions below 6.1 only.

