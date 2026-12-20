# Online account options (evaluation, nothing connected)

Maintainer: Yash Gandhi · 13 December 2026 · Status: **for approval**. LYRA keeps working in local mode whatever is chosen.

## What each requirement actually needs

| Requirement | Needs a server? | Needs payment? |
|---|---|---|
| Sign in with Apple (native button, Apple ID credential state) | No, for sign-in on the device | Apple Developer Program (US$99/yr): the capability isn't available to free Personal Teams |
| Revoking Sign in with Apple when the account is deleted | Yes: Apple's token revocation API needs a client secret signed with a private key that can't ship in the app | Developer Program |
| Email sign-in, verification, recovery | Yes: an authentication service and an email (SMTP) sender | Free tiers exist |
| Deleting the online account | Yes: a server-side function with an admin key (never in the app) | Free tiers exist |
| Face ID, local export and deletion | No | No (built) |

## Options

| | Supabase Auth | Firebase Authentication | Apple-only (no server) |
|---|---|---|---|
| Sign in with Apple | Native iOS: `signInWithIdToken(provider: .apple, idToken:, nonce:)` | Yes | Yes |
| Email | Magic link, one-time code, password + recovery | Email link, password + recovery | No |
| Free tier | 50,000 MAU, 2 active projects | No-cost for email and social sign-in on Spark | Apple only |
| Paid tier | Pro US$25/month (spend cap on by default) | Pay as you go | — |
| Email sending | Built-in sender is limited (reported as 2 emails/hour): **real use needs custom SMTP** (a separate provider) | Firebase sends verification emails | — |
| Catch | **Free projects pause after 1 week without activity**: sign-in would fail until the project is restored by hand, unless on Pro | Google service; data region choice limited for Auth | No email, no cross-device account |
| Data location | Region chosen at project creation; a Canadian region needs confirming in the dashboard | Google Cloud | Apple |
| Open source / self-host | Yes | No | — |

## Recommendation

1. **Sign in with Apple first, without a server**, once the Developer Program is approved: native button, nonce, Apple user ID and
   credential state checked at launch, identity kept in the Keychain. No personal data leaves the device except to Apple.
2. **Email sign-in with Supabase Auth** if you want it, on the free plan to start, with:
   - custom SMTP (a transactional email provider; to be chosen and approved separately),
   - PKCE and nonce (SHA-256 of a random nonce to Apple, the raw nonce to Supabase),
   - access and refresh tokens only in the Keychain (`kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`),
   - no LYRA data stored in Supabase: it holds the sign-in identity only, so Row Level Security protects an empty schema,
   - an Edge Function for account deletion that also revokes the Apple token,
   - the inactivity pause handled honestly: LYRA stays fully usable offline and System Health shows "online account unavailable".
   Because of the pause, Pro (US$25/month) is the reliable choice for daily use; free is fine for testing.
3. Privacy Policy, third-party disclosures, the privacy manifest and App Store privacy answers updated **before** connecting.

## Needed from you before anything is connected

- Approval of the Apple Developer Program (also needed for Wallet, distribution and builds that don't expire).
- Approval of Supabase (free or Pro), the region, and an SMTP provider, and that you create the accounts yourself (LYRA's
  maintainer account, your email and your password stay with you; LYRA only needs the project URL and the public anon key,
  which are designed to be public).

Sources: [Supabase pricing](https://supabase.com/pricing) · [Supabase Swift signInWithIdToken](https://supabase.com/docs/reference/swift/auth-signinwithidtoken) ·
[Supabase Sign in with Apple](https://supabase.com/docs/guides/auth/social-login/auth-apple) · [Firebase pricing](https://firebase.google.com/pricing) ·
[Supabase email rate limit notice](https://github.com/orgs/supabase/discussions/15896)
