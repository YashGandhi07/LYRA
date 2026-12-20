"""Administration and the encrypted vault.

- users.role ('customer' or 'admin'), users.disabled_at; sessions.mfa_at (when this session proved a second factor).
- admin_audit: every administrator action, append-only (no update or delete, even for the API's role).
- system_settings: operational switches (registration open, maintenance notice).
- vault_items: end-to-end encrypted blobs. The server stores ciphertext it cannot decrypt; there is deliberately
  no administrator policy on this table, so the admin role can't even read the ciphertext.
- Administrator access to account metadata goes through app.admin, set only after the API has checked the caller
  is an administrator with a recent second factor."""
from alembic import op

revision = "0002"
down_revision = "0001"

SQL = """
alter table users add column role varchar(16) not null default 'customer' check (role in ('customer', 'admin'));
alter table users add column disabled_at timestamptz;
alter table sessions add column mfa_at timestamptz;

create table admin_audit (
    id bigserial primary key,
    admin_id uuid references users(id) on delete set null,
    action varchar(48) not null,
    target_user_id uuid,
    detail jsonb not null default '{}'::jsonb,
    at timestamptz not null default now()
);
create function admin_audit_append_only() returns trigger language plpgsql as $$
begin raise exception 'admin_audit is append-only'; end $$;
create trigger admin_audit_no_change before update or delete on admin_audit
    for each row execute function admin_audit_append_only();

create table system_settings (
    key varchar(48) primary key,
    value jsonb not null,
    updated_at timestamptz not null default now()
);
insert into system_settings (key, value) values ('registration_open', 'true'), ('maintenance_notice', '""');

create table vault_items (
    id uuid primary key,
    user_id uuid not null references users(id) on delete cascade,
    kind varchar(32) not null,
    ciphertext bytea not null check (octet_length(ciphertext) <= 49152),
    version integer not null default 1,
    updated_at timestamptz not null default now()
);
create index vault_items_user on vault_items(user_id);
alter table vault_items enable row level security;
alter table vault_items force row level security;
create policy vault_items_owner on vault_items
    using (user_id::text = current_setting('app.user_id', true))
    with check (user_id::text = current_setting('app.user_id', true));

-- Administrators: account metadata, sessions and the security log. Never vault_items.
create policy users_admin on users using (current_setting('app.admin', true) = 'on');
create policy sessions_admin on sessions using (current_setting('app.admin', true) = 'on');
create policy auth_events_admin on auth_events using (current_setting('app.admin', true) = 'on');

do $$ begin
  if exists (select 1 from pg_roles where rolname = 'lyra_app') then
    grant select, insert on admin_audit to lyra_app;
    grant usage, select on sequence admin_audit_id_seq to lyra_app;
    grant select, update on system_settings to lyra_app;
    grant select, insert, update, delete on vault_items to lyra_app;
  end if;
end $$;
"""


def upgrade():
    op.execute(SQL)


def downgrade():
    op.execute("""
drop table vault_items, system_settings, admin_audit cascade;
drop function admin_audit_append_only;
drop policy users_admin on users; drop policy sessions_admin on sessions; drop policy auth_events_admin on auth_events;
alter table sessions drop column mfa_at; alter table users drop column disabled_at, drop column role;
""")
