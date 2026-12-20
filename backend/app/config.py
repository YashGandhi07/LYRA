"""Settings, from LYRA_* environment variables (or backend/.env, which is never committed)."""
from functools import lru_cache

from pydantic import Field, model_validator
from pydantic_settings import BaseSettings, SettingsConfigDict


class Settings(BaseSettings):
    model_config = SettingsConfigDict(env_prefix="LYRA_", env_file=".env", extra="ignore")

    env: str = "development"                      # development | test | production
    # The API connects as a non-owner, non-superuser role so PostgreSQL row-level security applies to it.
    database_url: str = "postgresql+psycopg://lyra_app@localhost:5432/lyra"
    jwt_secret: str = Field(min_length=32)
    data_key: str = Field(min_length=44)           # base64 of 32 random bytes: encrypts MFA secrets at rest
    hmac_key: str = Field(min_length=32)           # keys code hashes, rate-limit keys and IP hashes in logs
    access_minutes: int = 15
    refresh_days: int = 60
    code_minutes: int = 10
    code_attempts: int = 5
    reauth_minutes: int = 10                       # how recent a sign-in must be for account deletion without a password
    email_backend: str = "console"                 # console (development only) | resend | smtp | memory (tests only)
    admin_mfa_hours: int = 12                      # an administrator session must have proved a second factor this recently
    backup_status_path: str = ""                   # JSON written by scripts/backup.py, shown on the dashboard
    resend_api_key: str = ""                       # Resend (resend.com), sending-access key
    email_from: str = ""                           # "LYRA <hello@your-domain>"; Resend needs a verified domain
    smtp_host: str = ""
    smtp_port: int = 587
    smtp_user: str = ""
    smtp_password: str = ""
    smtp_from: str = ""
    apple_audience: str = "app.lyra.prototype.k7q2"
    apple_issuer: str = "https://appleid.apple.com"
    apple_jwks_url: str = "https://appleid.apple.com/auth/keys"
    trust_proxy_headers: bool = False
    dev_notify: bool = False                       # console backend only: show codes as a macOS notification

    @model_validator(mode="after")
    def production_rules(self):
        if self.env == "production":
            if self.email_backend not in ("resend", "smtp"):
                raise ValueError("production needs LYRA_EMAIL_BACKEND=resend or smtp")
            if self.email_backend == "resend" and not (self.resend_api_key and self.email_from):
                raise ValueError("production with Resend needs LYRA_RESEND_API_KEY and LYRA_EMAIL_FROM")
            if not self.database_url.startswith("postgresql"):
                raise ValueError("production needs PostgreSQL")
        if self.dev_notify and self.env != "development":
            raise ValueError("LYRA_DEV_NOTIFY is for development only")
        if self.email_backend == "memory" and self.env != "test":
            raise ValueError("the memory email backend is for tests only")
        return self


@lru_cache
def settings() -> Settings:
    return Settings()
