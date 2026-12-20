"""Grants or removes administrator access. Runs on the server with the database owner's credentials, so no API
request can ever make someone an administrator. The account must exist; the dashboard then requires two-factor.
    .venv/bin/python scripts/make-admin.py you@example.com            grant
    .venv/bin/python scripts/make-admin.py you@example.com --revoke   remove
Database: LYRA_MIGRATION_DATABASE_URL, or the local development database."""
import os
import sys
from pathlib import Path

import psycopg

root = Path(__file__).resolve().parents[1]
url = os.environ.get("LYRA_MIGRATION_DATABASE_URL", f"postgresql://lyra@/lyra?host={root / '.devdata'}&port=55433")
url = url.replace("postgresql+psycopg://", "postgresql://")
if len(sys.argv) < 2:
    sys.exit(__doc__)
email, role = sys.argv[1].strip().lower(), "customer" if "--revoke" in sys.argv else "admin"
with psycopg.connect(url) as db:
    db.execute("select set_config('app.auth', 'on', true)")
    row = db.execute("update users set role = %s where email = %s returning id, mfa_enabled", (role, email)).fetchone()
    if not row:
        sys.exit("No account with that email. Register in LYRA first.")
    if role == "customer":
        db.execute("update sessions set revoked_at = now() where user_id = %s and revoked_at is null", (row[0],))
    db.execute("insert into admin_audit (admin_id, action, target_user_id, detail) values (null, %s, %s, '{\"by\": \"server console\"}')",
               ("admin_granted" if role == "admin" else "admin_revoked", row[0]))
print("Administrator access granted." if role == "admin" else "Administrator access removed; that account was signed out everywhere.")
if role == "admin" and not row[1]:
    print("Two-factor isn't on yet: the dashboard will ask you to set it up at the first sign-in.")
