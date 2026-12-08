"""Demo data:  python -m app.seed   (safe to run again).

--create-bucket also creates the S3 bucket. Only app/compose.yaml uses it: Terraform does it on AWS.
"""

import asyncio
import sys
from datetime import date, timedelta

from sqlmodel import select

from app.db import get_engine, get_sessionmaker
from app.models import Priority, Todo, User
from app.security import hash_password
from app.storage import get_storage

DEMO_PASSWORD = "demo-password"  # noqa: S105 - public demo account, never use on a real site
USERS = {"alice@example.com": "Alice", "bob@example.com": "Bob"}
TODOS = [
    ("Read the Terraform plan", "Check what is added, changed and destroyed", Priority.high, 0),
    ("Push images to ECR", "Frontend and backend", Priority.high, 1),
    ("Draw the security groups", "ALB to app, app to database", Priority.medium, 3),
    ("Look at the logs in Floci UI", "", Priority.low, None),
    ("Run terraform destroy", "Always clean up", Priority.medium, 7),
]


async def main() -> None:
    if "--create-bucket" in sys.argv:
        storage = get_storage()
        storage.client.create_bucket(Bucket=storage.bucket)  # us-east-1: fine if it exists
    async with get_sessionmaker()() as session:
        for email, name in USERS.items():
            if (await session.exec(select(User).where(User.email == email))).first():
                print(f"{email} already exists")
                continue
            user = User(email=email, name=name, hashed_password=hash_password(DEMO_PASSWORD))
            session.add(user)
            await session.flush()
            for title, description, priority, days in TODOS:
                due = None if days is None else date.today() + timedelta(days=days)
                todo = Todo(user_id=user.id, title=title, description=description)
                todo.priority, todo.due_date = priority, due
                session.add(todo)
            print(f"created {email}")
        await session.commit()
    await get_engine().dispose()


if __name__ == "__main__":
    asyncio.run(main())
