# Stage 1 ("build"): install the Python libraries. Nothing of this stage is shipped except /app/.venv.
# Pinned Python image. "slim" is a small Debian without compilers; "trixie" is the Debian release.
FROM python:3.14.10-slim-trixie AS build
# Copy the uv program (a fast Python package installer) from its official image, pinned.
COPY --from=ghcr.io/astral-sh/uv:0.13.10 /uv /bin/uv
# UV_COMPILE_BYTECODE: compile libraries now, so the container starts faster.
# UV_LINK_MODE=copy: copy files instead of hard-linking them, which fails across Docker's cache mount.
# UV_PYTHON_DOWNLOADS=0: use this image's Python, never download another one.
# UV_NO_DEV: leave out test and lint tools.
ENV UV_COMPILE_BYTECODE=1 UV_LINK_MODE=copy UV_PYTHON_DOWNLOADS=0 UV_NO_DEV=1
# Work inside /app so all paths below are relative to one folder.
WORKDIR /app
# Copy only the dependency files first, so Docker reuses the install layer when only our code changes.
COPY pyproject.toml uv.lock ./
# Install exactly the versions in uv.lock into /app/.venv. --locked fails if the lock file is out of date.
# The cache mount keeps downloads between builds and is not part of the image.
RUN --mount=type=cache,target=/root/.cache/uv uv sync --locked

# Stage 2: the image we ship. Same base, so the copied .venv finds the same Python.
FROM python:3.14.10-slim-trixie
# PYTHONUNBUFFERED: print logs at once, so CloudWatch Logs gets them without delay.
# PATH: make `python` mean the one in our virtual environment.
ENV PYTHONUNBUFFERED=1 PATH="/app/.venv/bin:$PATH"
# Create a user without login or home folder. If the app is hacked, the attacker is not root.
RUN useradd --uid 10001 --no-create-home --shell /usr/sbin/nologin app
# Work inside /app, the same path as in stage 1 (a virtual environment remembers its path).
WORKDIR /app
# Copy the installed libraries from stage 1. They stay owned by root, so the app cannot change them.
COPY --from=build /app/.venv /app/.venv
# Copy the Alembic settings (database migrations).
COPY alembic.ini ./
# Copy the migration files.
COPY migrations ./migrations
# Copy our code last: it changes most often.
COPY app ./app
# From here on, run as the unprivileged user. The number works even where names are not known.
USER 10001
# Documentation only: the API listens on 8000. The ALB target group and sg-backend use this port.
EXPOSE 8000
# Docker asks the API every 30 s if it is alive. Python does the request: this image has no curl.
# (ECS ignores this line and uses the health check of the task definition or the load balancer.)
HEALTHCHECK --interval=30s --timeout=3s --start-period=60s --retries=3 CMD ["python", "-c", "import urllib.request; urllib.request.urlopen('http://127.0.0.1:8000/api/health', timeout=2)"]
# Run the migrations, then the API. The [] form starts Python directly, so it receives stop signals.
# One process per container: to handle more load, ECS starts more tasks.
CMD ["python", "-m", "app.serve"]
