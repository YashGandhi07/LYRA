# LYRA platform threat model

Scope: the iPhone and Mac apps, the LYRA Cloud account server, its database, backups, email, the owner dashboard,
and the prepared LYRA Pay boundary. The assistant's own prompt-injection model is in [SECURITY.md](../SECURITY.md).

## Assets and where they live

| Asset | Where | Protection |
|---|---|---|
| Wallet cards (profiles, last four, photos) | Device only | AES-GCM vault, key in the Keychain (this device only), Face ID for details; never synced |
| Health, nutrition, conversations, calendar | Device only | iOS data protection; no server API exists |
| Account identity (email, name, preferences, devices) | LYRA Cloud | Row-level security per customer; TLS; Argon2id passwords |
| Optional synced items | LYRA Cloud `vault_items` | End-to-end encrypted on the device; server holds ciphertext; no admin policy |
| Two-factor secrets, codes, tokens | LYRA Cloud | AES-GCM (secrets), HMAC (codes), SHA-256 (refresh tokens) |
| Database backups | Backup storage | AES-256-GCM, chunk-authenticated; key held separately |
| Payment credentials | **Nowhere in LYRA** | Issuer tokens in the Secure Element only, once LYRA Pay is approved |

## Trust boundaries

```mermaid
flowchart LR
    classDef device fill:#1f3a5f,stroke:#7fa7d9,color:#fff
    classDef se fill:#5c1f1f,stroke:#e08a8a,color:#fff
    classDef cloud fill:#3d2a5c,stroke:#b394e6,color:#fff
    classDef admin fill:#5c4416,stroke:#e0b45c,color:#fff
    classDef ext fill:#3a3a3a,stroke:#9a9a9a,color:#fff

    subgraph B1["Boundary 1: the customer's iPhone"]
        APP["LYRA app<br/>local data, on-device AI"]:::device
        KC["Keychain<br/>vault keys, refresh token"]:::device
        SE["Secure Element<br/>(LYRA Pay, future)"]:::se
    end
    subgraph B2["Boundary 2: LYRA Cloud"]
        API["API<br/>auth · account · vault · admin"]:::cloud
        DB[("PostgreSQL<br/>forced RLS")]:::cloud
        BK[("Encrypted backups")]:::cloud
    end
    subgraph B3["Boundary 3: owner"]
        DASH["Admin dashboard<br/>role + TOTP within 12 h"]:::admin
        CLI["Server console<br/>make-admin, backup, restore"]:::admin
    end
    MAIL["Email provider (Resend)"]:::ext
    BANK["Issuer / network / Apple<br/>(LYRA Pay, future)"]:::ext

    APP -- "TLS, bearer tokens" --> API
    API --> DB --> BK
    DASH -- "TLS, admin token" --> API
    CLI -- "owner DB credentials" --> DB
    API --> MAIL
    BANK -. "token provisioning, never via LYRA" .-> SE
```

## STRIDE

| Category | Threat | Mitigation | Verified by |
|---|---|---|---|
| Spoofing | Stolen password | Argon2id, rate limits, optional TOTP, new sign-in email | `test_auth.py`, `test_emails.py` |
| Spoofing | Someone becoming an administrator | Role set only from the server console with owner DB credentials; no API can grant it | `make-admin.py`; `test_customers_are_refused` |
| Spoofing | Administrator token stolen | Admin needs role, two-factor on, and this session's second factor within 12 h; 15-min tokens; tokens kept in page memory only | `test_admin_needs_second_factor` |
| Tampering | Changing another customer's rows | Forced row-level security below the application | `test_vault_isolation_and_versions`, RLS tests |
| Tampering | Rewriting admin history | `admin_audit` trigger blocks update and delete, even for the API role | `test_audit_log_is_append_only` |
| Tampering | Altered or truncated backup | Per-chunk AES-GCM with file id, index and last-chunk flag | `test_backup.py` |
| Repudiation | Administrator denies an action | Every admin change audited with reason, in the same transaction | `test_suspend_signs_out_and_blocks` |
| Information disclosure | Administrator reading private data | Admin API returns metadata only; vault table has no admin policy, so even the database refuses | `test_admin_role_cannot_read_vault_even_in_the_database`, `test_admin_sees_metadata_never_secrets` |
| Information disclosure | Database or backup leak | Hashes and ciphertext only; wallet/health data never on the server; backups encrypted | design; `test_backup.py` |
| Information disclosure | Payment credentials | Never accepted: no fields for them; vault refuses `pan`, `cvv`, `pin`, `bank_password` kinds | `test_vault_refuses_payment_credentials_and_plain_sizes` |
| Denial of service | Code or sign-in flooding | PostgreSQL rate limits per address and IP; 64 KB body limit | `test_resend_is_rate_limited`, size-limit test |
| Elevation of privilege | XSS in the dashboard | Strict CSP (self only, no inline script), text-only DOM insertion, no cookies | header check; code review |
| Elevation of privilege | Admin suspends themself or loses access | Self-suspension refused; console can re-grant | `test_admin_cannot_suspend_self` |

## Residual risks and open items

- The server runs on the developer's Mac for now; production hosting, TLS termination and secrets management are
  designed (see [ADMIN.md](ADMIN.md)) but not deployed.
- Backups are written to the same machine; an off-site copy is part of the production plan.
- No external penetration test yet. Automated: Bandit (static analysis) and pip-audit (dependencies) in CI.
- The dashboard has no WebAuthn yet; TOTP is the second factor.
