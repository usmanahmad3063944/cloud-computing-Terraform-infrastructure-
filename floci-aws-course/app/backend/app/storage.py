"""Attachment files in S3. boto3 is synchronous, so calls run in a worker thread."""

from collections.abc import Iterator
from functools import lru_cache
from typing import Any

import boto3
from anyio import to_thread
from botocore.config import Config

from app.config import get_settings


class Storage:
    def __init__(self, bucket: str, force_path_style: bool) -> None:
        self.bucket = bucket
        # No keys here: boto3 finds credentials itself (the ECS task role on AWS)
        # and reads AWS_ENDPOINT_URL, which points at Floci in the course.
        self.client: Any = boto3.client(
            "s3",
            config=Config(
                s3={"addressing_style": "path" if force_path_style else "auto"},
                connect_timeout=5,
                read_timeout=30,
                retries={"max_attempts": 3, "mode": "standard"},
            ),
        )

    async def put(self, key: str, data: bytes, content_type: str) -> None:
        await to_thread.run_sync(
            lambda: self.client.put_object(
                Bucket=self.bucket, Key=key, Body=data, ContentType=content_type
            )
        )

    async def open(self, key: str) -> Iterator[bytes]:
        response = await to_thread.run_sync(
            lambda: self.client.get_object(Bucket=self.bucket, Key=key)
        )
        return response["Body"].iter_chunks(64 * 1024)

    async def delete(self, keys: list[str]) -> None:
        if not keys:
            return
        objects = [{"Key": key} for key in keys]
        response = await to_thread.run_sync(
            lambda: self.client.delete_objects(
                Bucket=self.bucket, Delete={"Objects": objects, "Quiet": True}
            )
        )
        if response.get("Errors"):
            raise RuntimeError(f"S3 could not delete {len(response['Errors'])} object(s)")


@lru_cache
def get_storage() -> Storage:
    settings = get_settings()
    return Storage(settings.s3_bucket, settings.s3_force_path_style)
