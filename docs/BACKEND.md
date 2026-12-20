# LYRA account server

FastAPI and PostgreSQL, in [`backend/`](../backend). It holds only what an account needs: sign-in identities, the
profile name, preferences and signed-in devices. Wallet cards, health data, messages, conversations and assistant
history stay on the customer's devices and have no API here.

| Part | Status |
|---|---|
| Email-first sign-in: one code creates the account or signs in, with the same answer either way | Tested |
| Password registration, sign-in, recovery by emailed code (signs out every device) | Tested |
| Two-factor: TOTP with one step of clock drift, no code reuse, ten one-time recovery codes | Tested; the app asks for the code at sign-in; setup screens not built yet |
| Sessions: 15-minute access tokens, 60-day refresh tokens rotated on every use; a reused refresh token ends the session | Tested |
| Devices: list, sign out one device, sign out all others | Tested |
| Profile and preferences (name, look, home layout; 8 KB limit), export, deletion | Tested |
| Sign in with Apple: identity token checked against Apple's keys, audience and issuer; an email that already has an account is never linked automatically | Tested with a test key; the app button needs the paid Developer Program |
| Transactional email through Resend's HTTP API (free tier: 3,000 a month, 100 a day), branded HTML, text part, inline star | Built and tested with a mocked API; waits for a Resend account and a verified LYRA domain |
| Until then | Codes shown on the developer's Mac; optional LYRA-only development Gmail (never a personal address) |
| Hosting | Runs on the developer's Mac for testing (`backend/scripts/dev-server.sh`); public hosting needs approval |

## Running it

```bash
cd backend
python3 -m venv .venv && .venv/bin/pip install -r requirements-dev.txt
scripts/dev-server.sh            # PostgreSQL in .devdata (git-ignored), API on http://<mac>.local:8000
scripts/set-resend.sh            # real email through Resend (API key into the Keychain)
```

Debug builds of the app use the Mac's address from `Local.xcconfig` (`LYRA_DEV_SERVER`, git-ignored); Release builds
have no server address until one is deployed. `docker compose up` runs the same stack in containers.

## API

All under `/v1`, JSON, bearer tokens. OpenAPI at `/docs` outside production.

| Endpoint | Purpose |
|---|---|
| `POST /auth/email`, `POST /auth/email/verify` | Email-first: send a code; verify it (creates or signs in) |
| `POST /auth/register`, `POST /auth/verify-email` | Password registration and its confirmation code |
| `POST /auth/login`, `POST /auth/login/code`, `POST /auth/code` | Password or code sign-in; request a code |
| `POST /auth/mfa` | Second factor after sign-in (TOTP or recovery code) |
| `POST /auth/refresh`, `POST /auth/logout` | Rotate tokens; end this session |
| `POST /auth/reset-password` | Recovery by code |
| `POST /auth/apple` | Sign in with Apple |
| `GET/PATCH /me`, `POST /me/password` | Profile, preferences, password |
| `GET /me/sessions`, `DELETE /me/sessions/{id}`, `POST /me/sessions/revoke-others` | Devices |
| `POST /me/mfa/setup`, `/confirm`, `/disable`, `/recovery-codes` | Two-factor |
| `GET /me/events`, `GET /me/export`, `DELETE /me` | Security log, export, deletion |

## Data model

```mermaid
erDiagram
    USERS ||--o{ SESSIONS : "signed-in devices"
    USERS ||--o{ RECOVERY_CODES : "two-factor backup"
    USERS ||--o{ AUTH_EVENTS : "security log"
    USERS {
        uuid id PK
        string email UK "lower case, optional with Apple"
        timestamptz email_verified_at
        string password_hash "Argon2id, optional"
        string apple_sub UK
        string display_name
        jsonb preferences "8 KB max"
        bytea mfa_secret "AES-GCM"
        bool mfa_enabled
        bigint mfa_last_step "blocks code reuse"
    }
    SESSIONS {
        uuid id PK
        uuid user_id FK
        string device_name
        string refresh_hash UK "SHA-256"
        string previous_refresh_hash "reuse detection"
        timestamptz revoked_at
        timestamptz refresh_expires_at
    }
    RECOVERY_CODES {
        uuid id PK
        uuid user_id FK
        string code_hash "HMAC"
        timestamptz used_at
    }
    AUTH_EVENTS {
        bigint id PK
        uuid user_id FK
        string kind
        string ip_hmac "never the IP"
    }
    VERIFICATION_CODES {
        uuid id PK
        string email
        string purpose
        string code_hash "HMAC"
        int attempts "max 5"
        timestamptz expires_at "10 minutes"
    }
    RATE_LIMITS {
        string key PK "HMAC"
        timestamptz window_start
        int count
    }
```

## Sign-in sequence

```mermaid
sequenceDiagram
    autonumber
    participant A as LYRA app
    participant S as Account server
    participant D as PostgreSQL
    participant M as Gmail
    A->>S: POST /auth/email {email}
    S->>D: rate limit, create or find account, store HMAC of a 6-digit code
    S->>M: send the code
    S-->>A: 202 "If that address can be used, we've emailed it a code."
    A->>S: POST /auth/email/verify {email, code, device}
    S->>D: check (5 attempts, 10 minutes, once only)
    alt two-factor on
        S-->>A: mfa_required + 5-minute challenge
        A->>S: POST /auth/mfa {challenge, code}
    end
    S->>D: new session (refresh token stored as a hash)
    S-->>A: access token (15 min) + refresh token
    A->>A: refresh token into the Keychain (this device only)
```

## Security

- Passwords: Argon2id, 10–128 characters, common and email-containing passwords refused; equal work whether or not
  the account exists.
- Codes and recovery codes are stored as keyed hashes; TOTP secrets are encrypted with AES-GCM.
- The API connects as `lyra_app`, a role that is neither owner nor superuser, under forced row-level security: a
  request acting for one customer can't read or change another's rows, even with a bug in a query (tested directly
  against the database).
- Rate limits live in PostgreSQL, so they hold across processes; failed attempts are logged after the transaction
  so they can't be rolled back.
- No account enumeration: registration and code requests give the same answer for any address.
- Responses carry `no-store`, `nosniff`, frame denial and a deny-all content policy; bodies over 64 KB are refused;
  HSTS and no API docs in production; production refuses to start without SMTP and PostgreSQL.
- The security log never stores IP addresses, emails, codes or passwords (an HMAC of the IP only).

### Threat model (summary)

| Threat | Mitigation |
|---|---|
| Password guessing, code guessing | Rate limits per address and per IP; codes die after 5 wrong tries; Argon2id |
| Stolen refresh token | Rotation on every use; reuse ends the session; sign out a device from another |
| Stolen access token | 15-minute lifetime; session checked on every request, so sign-out is immediate |
| Account takeover through Apple or a passwordless account | Apple emails never auto-linked to existing accounts; registration can't set a password on an existing account |
| One customer reading another's data | Row-level security below the application |
| Database leak | Hashed passwords, codes and tokens; encrypted TOTP secrets; no health, wallet or message data exists to leak |
| Leaked email credentials | Gmail app password in the macOS Keychain, never in files, logs or command lines; revocable in Google |

## Testing

`backend/tests` (75 tests) run against a real PostgreSQL database, connecting as the restricted role: registration,
enumeration resistance, password rules, codes and their attempt limit, refresh rotation and reuse, devices, row-level
security, two-factor and recovery codes, recovery, deletion, rate limits, size limit and headers, forged and `none`
tokens, Sign in with Apple, and the email-first flow. CI runs them on every push.

## Sending domain

Customer email must come from a LYRA domain verified in Resend (SPF and DKIM records it provides, plus a DMARC
record), never from a personal mailbox. Use a subdomain such as `mail.<domain>` for sending so the main domain's
reputation stays separate. Then: `scripts/set-resend.sh --from "LYRA <hello@<domain>>"`. No domain has been bought.
