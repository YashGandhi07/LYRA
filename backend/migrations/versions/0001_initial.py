"""Accounts, sessions, codes, recovery codes, security log, rate limits; row-level security."""
revision = "0001"
down_revision = None

from alembic import op

SCHEMA = """
create table users (
    id uuid primary key,
    email varchar(320) unique check (email = lower(email)),
    email_verified_at timestamptz,
    password_hash varchar(255),
    apple_sub varchar(255) unique,
    display_name varchar(60) not null default '',
    preferences jsonb not null default '{}'::jsonb check (pg_column_size(preferences) <= 8192),
    mfa_secret bytea,
    mfa_pending_secret bytea,
    mfa_enabled boolean not null default false,
    mfa_last_step bigint,
    created_at timestamptz not null default now(),
    check (email is not null or apple_sub is not null)
);
create table sessions (
    id uuid primary key,
    user_id uuid not null references users(id) on delete cascade,
    device_name varchar(80) not null,
    platform varchar(20) not null,
    created_at timestamptz not null default now(),
    last_seen_at timestamptz not null default now(),
    authenticated_at timestamptz not null default now(),
    revoked_at timestamptz,
    refresh_hash varchar(64) not null unique,
    previous_refresh_hash varchar(64),
    refresh_expires_at timestamptz not null
);
create index sessions_user on sessions(user_id);
create index sessions_previous on sessions(previous_refresh_hash);
create table verification_codes (
    id uuid primary key,
    email varchar(320) not null,
    purpose varchar(20) not null check (purpose in ('verify_email', 'login', 'reset_password')),
    code_hash varchar(64) not null,
    attempts integer not null default 0,
    expires_at timestamptz not null,
    consumed_at timestamptz,
    created_at timestamptz not null default now()
);
create index verification_codes_email on verification_codes(email, purpose);
create table recovery_codes (
    id uuid primary key,
    user_id uuid not null references users(id) on delete cascade,
    code_hash varchar(64) not null,
    used_at timestamptz
);
create index recovery_codes_user on recovery_codes(user_id);
create table auth_events (
    id bigserial primary key,
    user_id uuid references users(id) on delete cascade,
    kind varchar(40) not null,
    ip_hmac varchar(64),
    created_at timestamptz not null default now()
);
create index auth_events_user on auth_events(user_id);
create table rate_limits (
    key varchar(128) primary key,
    window_start timestamptz not null,
    count integer not null
);
"""

# A customer's rows are visible only to a transaction acting for that customer (app.user_id), or to the sign-in
# flows (app.auth), which look accounts up by email. Forced, so not even the owner bypasses it by accident.
RLS = """
alter table users enable row level security;
alter table users force row level security;
create policy users_owner on users
    using (id::text = current_setting('app.user_id', true) or current_setting('app.auth', true) = 'on');
"""
for table in ("sessions", "recovery_codes", "auth_events"):
    RLS += f"""
alter table {table} enable row level security;
alter table {table} force row level security;
create policy {table}_owner on {table}
    using (user_id::text = current_setting('app.user_id', true) or current_setting('app.auth', true) = 'on'
           or (user_id is null and current_setting('app.auth', true) = 'on'));
"""

GRANTS = """
do $$ begin
  if exists (select 1 from pg_roles where rolname = 'lyra_app') then
    grant select, insert, update, delete on users, sessions, verification_codes, recovery_codes, auth_events, rate_limits to lyra_app;
    grant usage, select on sequence auth_events_id_seq to lyra_app;
  end if;
end $$;
"""


def upgrade():
    op.execute(SCHEMA)
    op.execute(RLS)
    op.execute(GRANTS)


def downgrade():
    op.execute("drop table rate_limits, auth_events, recovery_codes, verification_codes, sessions, users cascade")
