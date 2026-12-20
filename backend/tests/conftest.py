"""Tests run against a real PostgreSQL database. Migrations run as the owner; the API connects as lyra_app, an
ordinary role, so row-level security really applies. Set LYRA_TEST_OWNER_URL and LYRA_TEST_APP_URL to override."""
import base64
import os
import secrets

OWNER = os.environ.get("LYRA_TEST_OWNER_URL", "postgresql+psycopg://lyra@localhost:5432/lyra_test")
APP = os.environ.get("LYRA_TEST_APP_URL", "postgresql+psycopg://lyra_app:lyra_app_test@localhost:5432/lyra_test")
os.environ.update({"LYRA_ENV": "test", "LYRA_DATABASE_URL": APP, "LYRA_EMAIL_BACKEND": "memory",
                   "LYRA_JWT_SECRET": secrets.token_hex(32), "LYRA_HMAC_KEY": secrets.token_hex(32),
                   "LYRA_DATA_KEY": base64.b64encode(secrets.token_bytes(32)).decode(), "LYRA_MIGRATION_DATABASE_URL": OWNER})

import pytest
from alembic import command
from alembic.config import Config
from fastapi.testclient import TestClient
from sqlalchemy import create_engine, text


@pytest.fixture(scope="session", autouse=True)
def database():
    engine = create_engine(OWNER, isolation_level="AUTOCOMMIT")
    with engine.connect() as c:
        c.execute(text("drop schema public cascade; create schema public"))
        if not c.execute(text("select 1 from pg_roles where rolname = 'lyra_app'")).scalar():
            c.execute(text("create role lyra_app login password 'lyra_app_test' nosuperuser nobypassrls"))
        c.execute(text("grant usage on schema public to lyra_app"))
    command.upgrade(Config(os.path.join(os.path.dirname(__file__), "..", "alembic.ini")), "head")
    yield engine
    engine.dispose()


@pytest.fixture(autouse=True)
def clean(database):
    from app import services
    with database.connect() as c:
        c.execute(text("truncate users, verification_codes, rate_limits, auth_events, admin_audit cascade"))
        c.execute(text("update system_settings set value = 'true' where key = 'registration_open'"))
    services.SENT.clear(); services.NOTICES.clear()
    yield


@pytest.fixture
def client():
    from app.main import app
    with TestClient(app) as c:
        yield c


def last_code(email: str, purpose: str) -> str:
    from app import services
    return next(code for e, p, code in reversed(services.SENT) if e == email and p == purpose)


@pytest.fixture
def account(client):
    """A verified account with a session; returns (email, password, tokens)."""
    def make(email="yash@example.com", password="correct horse battery", device="iPhone"):
        assert client.post("/v1/auth/register", json={"email": email, "password": password, "display_name": "Yash Gandhi"}).status_code == 202
        r = client.post("/v1/auth/verify-email", json={"email": email, "code": last_code(email, "verify_email"), "device": {"name": device}})
        assert r.status_code == 200, r.text
        return email, password, r.json()
    return make


def bearer(tokens: dict) -> dict:
    return {"Authorization": f"Bearer {tokens['access_token']}"}
