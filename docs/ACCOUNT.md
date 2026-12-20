# Account, membership, Apple Wallet and privacy

Maintainer: Yash Gandhi · Last updated 13 December 2026

LYRA works fully in **local mode**: no server, no online account. The "account" is the device owner's profile, protected by
Face ID or the device passcode. This document explains what is built, what is simulated or prepared, and what is planned.

| Part | Status |
|---|---|
| Membership card (Founder Edition, 3D tilt, flip, Face ID details) | **Built**, checked in the iOS Simulator |
| Card-management screen modelled on the approved reference: card stack with page dots, raised panel, four actions, summary card, slider sheet, hold-to-reveal sheet, locked state | **Built**, checked in the Simulator (all four states) |
| Membership record (identifier, creation date, no duplicates, damaged-file recovery) | **Built**, tested |
| Account hub: profile, security, export, deletion, LYRA lock | **Built**, checked in the Simulator (Face ID itself needs the iPhone) |
| Wallet pass contents (`pass.json`, artwork, manifest) | **Built**, tested |
| Wallet signing (`scripts/wallet/sign-pass.sh`) | **Built**, tested with a throwaway certificate; Wallet itself needs a real Pass Type ID |
| Add to Apple Wallet (Apple's button, signature check) | **Built**; needs a signed pass |
| Pass updates pushed to Wallet | **Planned**: needs a web service |
| Sign in with Apple, email sign-in, verification, recovery | **Planned**: needs a paid Apple Developer membership and an authentication service ([options and costs](AUTH_OPTIONS.md)) |
| Privacy & Legal centre, Help & Support centre | **Built**; legal texts are drafts for review |

Diagram colours follow the rest of the docs: blue for the app, purple for LYRAKit logic, green for Apple system services,
amber for security checks, slate for storage, rose for external services, and dashed grey for planned parts.

## 22. Authentication and account architecture

```mermaid
flowchart LR
    subgraph Device["Your iPhone or Mac (trust boundary)"]
        UI["Account, Membership, Security screens<br/>BUILT"]:::blue
        Auth["DeviceAuth<br/>Face ID / Touch ID / passcode<br/>BUILT"]:::amber
        Lock["AppLock<br/>off by default<br/>BUILT"]:::amber
        Store["MembershipStore<br/>atomic file, protected until first unlock<br/>BUILT"]:::slate
        Logic["LYRAKit Membership<br/>identifier, validation, versioning<br/>TESTED"]:::purple
        LA["LocalAuthentication<br/>(Apple)"]:::green
    end
    SIWA["Sign in with Apple<br/>PLANNED: paid developer membership"]:::planned
    Email["Email sign-in and recovery<br/>PLANNED: auth service not chosen"]:::planned
    UI -->|"sensitive action"| Auth
    Auth -->|"yes / no only"| LA
    UI -->|"create, rename, delete"| Store
    Store -->|"decode, validate"| Logic
    Lock -->|"unlock request"| Auth
    UI -.->|"not connected"| SIWA
    UI -.->|"not connected"| Email
    classDef blue fill:#DBEAFE,stroke:#2563EB,color:#0B254F,stroke-width:1.5px
    classDef purple fill:#EDE9FE,stroke:#7C3AED,color:#2E1065,stroke-width:1.5px
    classDef green fill:#DCFCE7,stroke:#16A34A,color:#052E16,stroke-width:1.5px
    classDef amber fill:#FEF3C7,stroke:#D97706,color:#451A03,stroke-width:1.5px
    classDef slate fill:#E2E8F0,stroke:#475569,color:#0F172A,stroke-width:1.5px
    classDef planned fill:#F8FAFC,stroke:#64748B,color:#334155,stroke-dasharray:6 4
```

### How the reference app's controls map to LYRA

| Reference (banking) | LYRA (real function, no money) |
|---|---|
| Freeze / Unfreeze | **Lock / Unlock** the card: instant to lock, Face ID to unlock; hides details, the code and Wallet preparation; kept across restarts |
| Details / Hide | Membership number and Wallet serial, after Face ID |
| Monthly limit sheet (slider, preset chips, Save) | **Daily call limit**: the real maximum number of calls LYRA may place per day (1–5) |
| PIN sheet (hold to reveal) | **Membership number**: Face ID, then hold to see it; VoiceOver can reveal it for 5 seconds |
| Spent this month | **Focus, last 7 days**: real focus, study and deep-work minutes against your goal, with a breakdown; an empty state when nothing is recorded |

The card follows the approved cardholder reference with original LYRA branding: smooth black leather with stitched
edges and a seam over a woven tan jacquard carrying LYRA's own star-and-L motif in brown thread, and an embossed
metal LYRA wordmark. No third-party logo or monogram is used.

LYRA never sees biometric data or the device passcode: the system answers yes or no. With no passcode set, sensitive
actions are refused rather than allowed. LYRA never asks for an Apple Account password.

## 23. Account lifecycle

```mermaid
stateDiagram-v2
    [*] --> Welcome: first launch
    Welcome --> Local: onboarding finished (name optional)
    Local --> Member: Create membership (once)
    Member --> Member: rename with Face ID (revision + 1)
    Member --> Exported: Export my data (Face ID)
    Exported --> Member
    Member --> Deleted: Delete my LYRA data (Face ID + confirm)
    Local --> Deleted: Delete my LYRA data
    Deleted --> Welcome: everything on the device removed
    Local --> Online: Sign in (PLANNED)
    Online --> Local: Sign out (PLANNED)
```

Creating a membership twice returns the same card: a repeated tap, a relaunch or a crash during creation can't produce a
second identifier.

## 24. Session and lock management

```mermaid
flowchart TD
    Launch["App launches"]:::blue --> Enabled{"LYRA lock on?"}:::amber
    Enabled -->|"no"| Open["App open"]:::blue
    Enabled -->|"yes"| Locked["Lock screen"]:::amber
    Locked -->|"Face ID or passcode"| Open
    Locked -->|"cancelled"| Locked
    Open -->|"goes to background"| Away["Time noted"]:::slate
    Away -->|"back within 60 s"| Open
    Away -->|"back after 60 s"| Locked
    Toggle["Turning the lock on or off"]:::amber -->|"needs Face ID first"| Enabled
    Token["Online session tokens in Keychain<br/>PLANNED"]:::planned
    classDef blue fill:#DBEAFE,stroke:#2563EB,color:#0B254F,stroke-width:1.5px
    classDef amber fill:#FEF3C7,stroke:#D97706,color:#451A03,stroke-width:1.5px
    classDef slate fill:#E2E8F0,stroke:#475569,color:#0F172A,stroke-width:1.5px
    classDef planned fill:#F8FAFC,stroke:#64748B,color:#334155,stroke-dasharray:6 4
```

## 25. Membership management

```mermaid
flowchart LR
    Create["Create<br/>name checked: 1–40 chars,<br/>no control characters"]:::blue --> ID["MembershipID<br/>50 random bits + check symbol<br/>LYR-XXXXX-XXXXX-C"]:::purple
    ID --> Record["Membership v1<br/>name · Founder · createdAt ·<br/>pass serial · revision · revoked"]:::purple
    Record -->|"atomic write"| File["membership.json<br/>Application Support"]:::slate
    File -->|"launch: decode"| Check{"readable and<br/>version ≤ 1?"}:::amber
    Check -->|"yes"| Card["Card on screen<br/>details hidden until Face ID"]:::blue
    Card -->|"Lock: instant"| Locked["Locked<br/>no details, code or Wallet prep"]:::amber
    Locked -->|"Unlock: Face ID"| Card
    Check -->|"no"| Aside["kept aside with a timestamp,<br/>System Health told"]:::red
    classDef blue fill:#DBEAFE,stroke:#2563EB,color:#0B254F,stroke-width:1.5px
    classDef purple fill:#EDE9FE,stroke:#7C3AED,color:#2E1065,stroke-width:1.5px
    classDef amber fill:#FEF3C7,stroke:#D97706,color:#451A03,stroke-width:1.5px
    classDef slate fill:#E2E8F0,stroke:#475569,color:#0F172A,stroke-width:1.5px
    classDef red fill:#FEE2E2,stroke:#DC2626,color:#450A0A,stroke-width:1.5px
```

The membership has no monetary value and carries no balance, card number, limit or transaction: a test checks that the
Wallet pass text contains none of those words.

## 26. Apple Wallet pass generation and signing

```mermaid
sequenceDiagram
    autonumber
    participant P as LYRA on iPhone
    participant M as Your Mac
    participant K as Certificate (.p12, outside the repo)
    participant W as Apple Wallet
    P->>P: pass.json (posterGeneric + generic) and artwork
    P->>M: Prepare pass for signing: save folder (AirDrop or Files)
    M->>K: sign-pass.sh reads the certificate (openssl asks for its password)
    M->>M: check Pass Type ID matches and certificate not expired
    M->>M: manifest.json (SHA-1 of each file), CMS signature with Apple WWDR chain, zip
    M->>P: LYRA.pkpass (AirDrop)
    P->>P: PKPass checks the signature, and the serial must match this membership
    P->>W: Add to Apple Wallet (Apple's button)
    Note over P,W: Same serial on every re-issue: Wallet replaces the pass. A voided pass shows as no longer valid.
    Note over M,W: Push updates via webServiceURL: PLANNED (needs a server)
```

**Format.** LYRA uses Apple's **poster generic** style (iOS 27 and later), which shows a full-size design, with a
**generic** fallback in the same `pass.json` for older systems, as Apple recommends. Wallet renders passes from its own
templates: the in-app 3D tilt, lighting and flip can't be reproduced in Wallet. The poster artwork image name will be
confirmed against Apple's Pass Designer documentation when a real certificate is available; until then the pass ships
icon, logo and thumbnail images.

**What's needed:** a paid Apple Developer Program membership, a Pass Type ID (for example `pass.app.lyra.membership`),
its certificate and private key exported as `.p12`, and Apple's WWDR intermediate certificate. None of these go in the
app or the repository; `sign-pass.sh` refuses a certificate stored inside the repository.

## 27. Data export and deletion

```mermaid
flowchart TD
    Ask["Export my data / Delete my LYRA data"]:::blue --> FaceID{"Face ID or passcode"}:::amber
    FaceID -->|"cancelled"| Stop["Nothing happens"]:::slate
    FaceID -->|"export"| Build["LYRAExport v1<br/>membership · preferences · activity"]:::purple
    Build --> Filter["Secret filter: no password, passphrase,<br/>token, key, credential or pairing entries"]:::amber
    Filter --> File["JSON file you save or share"]:::blue
    FaceID -->|"delete + confirm"| Remove["membership · activity · preferences ·<br/>automations · problem log · Wallet setup ·<br/>Mac: telephone Keychain items"]:::red
    Remove --> Welcome["Welcome screen"]:::blue
    Wallet["A pass already in Apple Wallet<br/>stays until you remove it there"]:::green
    Remove -.-> Wallet
    classDef blue fill:#DBEAFE,stroke:#2563EB,color:#0B254F,stroke-width:1.5px
    classDef purple fill:#EDE9FE,stroke:#7C3AED,color:#2E1065,stroke-width:1.5px
    classDef green fill:#DCFCE7,stroke:#16A34A,color:#052E16,stroke-width:1.5px
    classDef amber fill:#FEF3C7,stroke:#D97706,color:#451A03,stroke-width:1.5px
    classDef slate fill:#E2E8F0,stroke:#475569,color:#0F172A,stroke-width:1.5px
    classDef red fill:#FEE2E2,stroke:#DC2626,color:#450A0A,stroke-width:1.5px
```

## 28. Privacy and consent boundaries

```mermaid
flowchart LR
    subgraph Device["On your devices: nothing leaves without a feature you turned on"]
        Core["Assistant, schedule, reminders,<br/>Insights, membership, voice"]:::blue
        Apple["Apple on-device frameworks<br/>Foundation Models · Speech · EventKit"]:::green
        Core --> Apple
    end
    Meteo["Open-Meteo<br/>position rounded to 0.1°"]:::rose
    Carrier["SIP carrier<br/>NOT CONNECTED"]:::planned
    AuthSvc["Authentication service<br/>PLANNED"]:::planned
    Core -->|"only if Weather is on"| Meteo
    Core -.->|"only if the phone line is set up"| Carrier
    Core -.->|"only if online accounts are added"| AuthSvc
    classDef blue fill:#DBEAFE,stroke:#2563EB,color:#0B254F,stroke-width:1.5px
    classDef green fill:#DCFCE7,stroke:#16A34A,color:#052E16,stroke-width:1.5px
    classDef rose fill:#FFE4E6,stroke:#E11D48,color:#4C0519,stroke-width:1.5px
    classDef planned fill:#F8FAFC,stroke:#64748B,color:#334155,stroke-dasharray:6 4
```

## 29. Failure recovery for account and Wallet

```mermaid
flowchart TD
    F1["Membership file damaged"]:::red --> R1["Kept aside, card can be created again,<br/>System Health entry"]:::green
    F2["Saved settings damaged"]:::red --> R2["Copy under .unreadable key,<br/>defaults used, never deleted"]:::green
    F3["Face ID cancelled or unavailable"]:::red --> R3["Action not taken; message shown;<br/>no passcode = refused"]:::green
    F4["Unsigned or tampered .pkpass"]:::red --> R4["PKPass refuses it; Add button not shown"]:::green
    F5["Pass for another membership"]:::red --> R5["Serial mismatch: refused"]:::green
    F6["Certificate wrong or expired"]:::red --> R6["sign-pass.sh refuses before signing"]:::green
    F7["Save fails while creating"]:::red --> R7["Nothing created; try again"]:::green
    F8["Newer data after a downgrade"]:::red --> R8["Not read as old data: kept aside"]:::green
    classDef red fill:#FEE2E2,stroke:#DC2626,color:#450A0A,stroke-width:1.5px
    classDef green fill:#DCFCE7,stroke:#16A34A,color:#052E16,stroke-width:1.5px
```

## App Store readiness

| Requirement | Status |
|---|---|
| Privacy manifest (`PrivacyInfo.xcprivacy`) | **Added**: no tracking; coarse location (Weather) not linked, app functionality; UserDefaults reason CA92.1. Recheck with Xcode's privacy report before submission |
| Permission descriptions | Present for microphone, speech, calendar, reminders, location, local network, alarms, Face ID |
| Account deletion in the app (guideline 5.1.1(v)) | Built: You → Account → Delete my LYRA data. Required once online accounts exist |
| Sign in with Apple (guideline 4.8) | Required alongside any third-party sign-in when online accounts are added |
| Legal documents | Drafts in the app and in [`LYRA/Legal`](../LYRA/Legal); need review before publication |
| Wallet | Needs a Pass Type ID and certificate (paid membership) |
| Distribution | Needs a paid Apple Developer Program membership; free Personal Team builds expire after 7 days |
| Accessibility | Card has a spoken description and a Flip action; Reduce Motion replaces 3D motion with a fade; Dynamic Type for text outside the card |
| Not done | No submission, no App Store Connect record, no purchase. App privacy answers will be prepared from the manifest |

Legal drafts: [Privacy](../LYRA/Legal/legal-privacy.md) · [Terms](../LYRA/Legal/legal-terms.md) ·
[Acceptable use](../LYRA/Legal/legal-acceptable-use.md) · [AI](../LYRA/Legal/legal-ai.md) ·
[Telephone](../LYRA/Legal/legal-telephone.md) · [Retention](../LYRA/Legal/legal-retention.md) ·
[Third parties](../LYRA/Legal/legal-third-party.md) · [Open source](../LYRA/Legal/legal-open-source.md) ·
[Security reporting](../LYRA/Legal/legal-security.md). Help articles: [`LYRA/Support`](../LYRA/Support).
