"""All settings come from environment variables, so one image runs everywhere."""

from functools import lru_cache

from pydantic import Field, SecretStr
from pydantic_settings import BaseSettings, SettingsConfigDict
from sqlalchemy import URL


class Settings(BaseSettings):
    model_config = SettingsConfigDict(extra="ignore")

    # Database. On ECS, DB_PASSWORD is injected from an SSM SecureString.
    db_host: str = "localhost"
    db_port: int = 5432
    db_name: str = "todo"
    db_user: str = "todo"
    db_password: SecretStr

    # Auth. JWT_SECRET signs the tokens: keep it secret and at least 32 characters long.
    jwt_secret: SecretStr = Field(min_length=32)
    access_token_minutes: int = 15
    refresh_token_days: int = 7
    # True sends cookies over HTTPS only. The course uses plain HTTP on localhost, so it sets false.
    cookie_secure: bool = True

    # S3 attachments. boto3 reads AWS_ENDPOINT_URL and AWS_REGION by itself.
    s3_bucket: str
    # True for Floci (http://floci:4566/<bucket>), false on real AWS.
    s3_force_path_style: bool = False
    max_upload_bytes: int = 5 * 1024 * 1024
    max_attachments_per_todo: int = 10

    log_level: str = "INFO"

    @property
    def database_url(self) -> URL:
        # URL.create escapes special characters in the password.
        return URL.create(
            "postgresql+asyncpg",
            username=self.db_user,
            password=self.db_password.get_secret_value(),
            host=self.db_host,
            port=self.db_port,
            database=self.db_name,
        )


@lru_cache
def get_settings() -> Settings:
    return Settings()  # type: ignore[call-arg]
