"""Migrations run as the database owner (LYRA_MIGRATION_DATABASE_URL), never as the API's role."""
import os

from alembic import context
from sqlalchemy import create_engine

url = os.environ["LYRA_MIGRATION_DATABASE_URL"]
with create_engine(url).connect() as conn:
    context.configure(connection=conn, target_metadata=None)
    with context.begin_transaction():
        context.run_migrations()
