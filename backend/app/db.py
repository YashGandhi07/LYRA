"""Database access. Every transaction declares whose data it may touch, and PostgreSQL row-level security enforces it:
user-scoped work sets app.user_id; the sign-in flows, which must look accounts up by email, set app.auth."""
from collections.abc import Iterator
from contextlib import contextmanager
from functools import lru_cache

from sqlalchemy import create_engine, text
from sqlalchemy.orm import Session, sessionmaker

from .config import settings


@lru_cache
def _factory() -> sessionmaker:
    engine = create_engine(settings().database_url, pool_pre_ping=True, pool_size=10, max_overflow=10)
    return sessionmaker(engine, expire_on_commit=False)


@contextmanager
def scoped(user_id: str | None = None, auth: bool = False, admin: bool = False) -> Iterator[Session]:
    """One transaction: committed on success, rolled back on any exception."""
    with _factory().begin() as s:
        if auth:
            s.execute(text("select set_config('app.auth', 'on', true)"))
        if admin:                              # set only by deps.admin, after role and second-factor checks
            s.execute(text("select set_config('app.admin', 'on', true)"))
        if user_id:
            s.execute(text("select set_config('app.user_id', :u, true)"), {"u": str(user_id)})
        yield s
