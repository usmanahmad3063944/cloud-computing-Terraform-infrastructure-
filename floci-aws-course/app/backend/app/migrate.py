"""Wait for the database, then run the Alembic migrations.

The container runs this before it starts the API (see serve.py). A Postgres advisory lock
(in migrations/env.py) makes it safe when several containers start at the same time.
"""

import asyncio
import logging
import sys

import asyncpg
from alembic import command
from alembic.config import Config

from app.config import get_settings
from app.logs import setup_logging

log = logging.getLogger("app.migrate")


async def wait_for_database(attempts: int = 30, delay: float = 2) -> None:
    s = get_settings()
    for attempt in range(1, attempts + 1):
        try:
            connection = await asyncpg.connect(
                host=s.db_host,
                port=s.db_port,
                user=s.db_user,
                password=s.db_password.get_secret_value(),
                database=s.db_name,
                timeout=5,
            )
            await connection.close()
            return
        except asyncpg.InvalidPasswordError:
            log.error("the database refused the password")  # waiting will not fix this
            raise
        except (OSError, TimeoutError, asyncpg.PostgresError) as error:
            log.warning("database not reachable (%s/%s): %r", attempt, attempts, error)
            await asyncio.sleep(delay)
    sys.exit("The database did not become reachable")


def main() -> None:
    setup_logging(get_settings().log_level)
    asyncio.run(wait_for_database())
    command.upgrade(Config("alembic.ini"), "head")
    log.info("migrations are up to date")


if __name__ == "__main__":
    main()
