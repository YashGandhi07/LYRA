#!/bin/bash
# Runs the account server on this Mac for testing on your own devices over your home network. Free and local:
# PostgreSQL data lives in backend/.devdata (git-ignored), secrets in backend/.devdata/env (generated once).
# Codes are printed here and shown as a macOS notification (development email). Stop with Ctrl-C.
set -euo pipefail
cd "$(dirname "$0")/.."
D=.devdata; mkdir -p $D; chmod 700 $D
PORT=${PORT:-8000}; PGPORT=${PGPORT:-55433}
if [ ! -f $D/env ]; then
  { echo "LYRA_JWT_SECRET=$(openssl rand -hex 32)"; echo "LYRA_HMAC_KEY=$(openssl rand -hex 32)"
    echo "LYRA_DATA_KEY=$(openssl rand -base64 32)"; echo "APP_PW=$(openssl rand -hex 16)"; } > $D/env
  chmod 600 $D/env
fi
set -a; . $D/env; set +a
if [ ! -d $D/pg ]; then
  initdb -D $D/pg -U lyra --auth=trust >/dev/null
  pg_ctl -D $D/pg -o "-p $PGPORT -k $PWD/$D -c listen_addresses=''" -l $D/pg.log start >/dev/null; sleep 2
  createdb -h $PWD/$D -p $PGPORT -U lyra lyra
  psql -h $PWD/$D -p $PGPORT -U lyra -d lyra -qc "create role lyra_app login password '$APP_PW' nosuperuser nobypassrls; grant usage on schema public to lyra_app"
else
  pg_ctl -D $D/pg status >/dev/null 2>&1 || { pg_ctl -D $D/pg -o "-p $PGPORT -k $PWD/$D -c listen_addresses=''" -l $D/pg.log start >/dev/null; sleep 2; }
fi
LYRA_MIGRATION_DATABASE_URL="postgresql+psycopg://lyra@/lyra?host=$PWD/$D&port=$PGPORT" .venv/bin/alembic upgrade head
export LYRA_ENV=development LYRA_EMAIL_BACKEND=console LYRA_DEV_NOTIFY=true LYRA_BACKUP_STATUS_PATH="$PWD/$D/backup-status.json"
if [ -f $D/resend-from ] && RESEND_KEY=$(security find-generic-password -s lyra-dev-resend -a resend -w 2>/dev/null); then
  export LYRA_EMAIL_BACKEND=resend LYRA_DEV_NOTIFY=false LYRA_RESEND_API_KEY="$RESEND_KEY" LYRA_EMAIL_FROM="$(cat $D/resend-from)"
  echo "Email: real, through Resend, from $(cat $D/resend-from)"
elif [ -f $D/smtp-user ] && SMTP_PW=$(security find-generic-password -s lyra-dev-smtp -a "$(cat $D/smtp-user)" -w 2>/dev/null); then
  # A LYRA-only Gmail account for development (never a personal address): scripts/set-email.sh
  export LYRA_EMAIL_BACKEND=smtp LYRA_DEV_NOTIFY=false LYRA_SMTP_HOST=smtp.gmail.com LYRA_SMTP_PORT=587
  export LYRA_SMTP_USER="$(cat $D/smtp-user)" LYRA_SMTP_FROM="LYRA <$(cat $D/smtp-user)>" LYRA_SMTP_PASSWORD="$SMTP_PW"
  echo "Email: real, through a development Gmail account"
else
  echo "Email: development (codes shown on this Mac). scripts/set-resend.sh sets up real email."
fi
export LYRA_DATABASE_URL="postgresql+psycopg://lyra_app:$APP_PW@/lyra?host=$PWD/$D&port=$PGPORT"
echo "Account server on http://$(scutil --get LocalHostName).local:$PORT (Ctrl-C to stop)"
exec .venv/bin/uvicorn app.main:app --host 0.0.0.0 --port $PORT
