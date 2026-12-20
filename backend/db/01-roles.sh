#!/bin/bash
# Runs once when the development database is created: the API's own role, which is neither owner nor superuser,
# so row-level security applies to it.
set -euo pipefail
psql -v ON_ERROR_STOP=1 -v pw="$LYRA_APP_DB_PASSWORD" -U "$POSTGRES_USER" -d "$POSTGRES_DB" <<'SQL'
create role lyra_app login password :'pw' nosuperuser nobypassrls;
grant usage on schema public to lyra_app;
SQL
