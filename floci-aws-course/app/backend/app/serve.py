"""What the container runs: migrate the database, then start the API."""

import uvicorn

from app import migrate


def main() -> None:
    migrate.main()
    uvicorn.run(
        "app.main:app",
        host="0.0.0.0",  # noqa: S104 - a container must listen on all its addresses
        port=8000,
        log_config=None,  # keep our JSON logs
        access_log=False,  # RequestLogMiddleware writes the access log
    )


if __name__ == "__main__":
    main()
