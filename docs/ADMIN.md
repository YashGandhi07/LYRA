# LYRA Cloud operations

## Owner administration

The dashboard is at `/admin` on the account server. Access requires all of:

1. An account with the `admin` role, granted only from the server console:
   `.venv/bin/python scripts/make-admin.py <email>` (`--revoke` removes it and signs that account out).
2. Two-factor authentication on the account (the dashboard sets it up at the first sign-in).
3. A session that proved the second factor within the last 12 hours (`LYRA_ADMIN_MFA_HOURS`).

| Area | What you can do | What you can't see |
|---|---|---|
| Health | Database, accounts, verified, two-factor, suspended, active sessions, failed sign-ins, email backend, last encrypted backup | — |
| Accounts | Search; sign out all devices; suspend (signs out, blocks sign-in) and reinstate, each with a reason | Passwords, codes, two-factor secrets, preferences, vault contents |
| Security | Recent security events (kind, account id, time) | IP addresses (only keyed hashes are stored) |
| Audit | Every administrator action, append-only | — |
| Settings | Accept new accounts; maintenance notice shown in the app (`/v1/status`) | — |

The page loads nothing from other sites, keeps tokens in memory only (reloading signs out), and inserts every value
as text. API: `/v1/admin/health`, `/accounts`, `/accounts/{id}/suspend|reinstate|sign-out`, `/events`, `/audit`,
`/settings`.

## Encrypted backups

```
.venv/bin/python scripts/backup.py backup                 # pg_dump, encrypted, kept 14 deep
.venv/bin/python scripts/backup.py restore FILE lyra_new  # into a new database, never the live one
.venv/bin/python scripts/backup.py drill                  # backup, restore to scratch, compare row counts, drop
```

AES-256-GCM in 1 MiB chunks; each chunk authenticates the file id, its position and whether it is last. The key
is 32 random bytes in the macOS Keychain (`lyra-backup-key`) or `LYRA_BACKUP_KEY` on a server. **Keep a copy of the
key apart from the backups**: a backup can't be restored without it, and a stolen backup is useless without it.

Verified: a drill on the development database on 20 December 2026 restored all 7 tables with matching row counts;
the backup file contains no readable schema text and is readable by its owner only.

## Disaster recovery

| Scenario | Response | Target |
|---|---|---|
| Server lost | New host, deploy container, restore latest backup into a new database, point the API at it | RTO 2 h |
| Data corrupted or deleted | Restore the last good backup into a new database, compare, switch | RPO 24 h (daily backups) |
| Administrator account lost | Console: `make-admin.py` on another account; revoke the old one | Minutes |
| Leaked API keys or secrets | Rotate `LYRA_JWT_SECRET` (signs everyone out), Resend key, database passwords; review audit and events | Hours |
| Customer devices lost | Customer signs out the device from another, or the owner signs the account out from the dashboard | Immediate |

Customer wallet and health data are not on the server, so a server loss can't lose or expose them.

## Production plan (needs approval)

Container on a host with managed PostgreSQL and TLS; secrets from the host's secret store, never files; scheduled
`backup.py backup` to separate storage with an off-site copy; a quarterly `drill`; Resend from a verified LYRA
domain. Nothing has been bought.
