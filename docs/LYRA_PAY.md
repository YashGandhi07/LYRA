# LYRA Pay: contactless payments design

**Status: not active.** LYRA cannot make payments. The frontend, architecture, security boundaries and integration
interfaces are prepared; nothing simulates a payment, and no payment credential is collected or stored anywhere in
LYRA. This document lists what must be in place before activation. It is research for planning, not legal advice:
confirm the regulatory points with Canadian payments counsel.

## Goal

LYRA as the customer's default contactless payment app in Canada: double-click the side button, Face ID, hold near
the terminal, using real cards added by their bank. Apple's **NFC & SE Platform** (iOS 18.1 and later, available
to developers in Canada) allows this for approved developers: the customer picks the app in Settings as the default
contactless app, and the side-button double-click opens it.

## How it would work

```mermaid
sequenceDiagram
    autonumber
    participant C as Customer
    participant L as LYRA app
    participant I as Issuer app / service
    participant T as Network token service<br/>(VTS, MDES)
    participant A as Apple (applet hosting)
    participant S as Secure Element
    participant P as Terminal
    Note over L,S: Provisioning (once per card): LYRA never sees the card number
    C->>L: Add a card
    L->>I: Hand off to the issuer (identity and card verified by the bank)
    I->>T: Request a device token
    T->>S: Token and keys provisioned into the LYRA applet (Apple-hosted, lab-reviewed)
    S-->>L: Reference + display data (issuer, network, last four of the token)
    Note over C,P: Payment
    C->>L: Double-click side button
    L->>C: Face ID
    C->>P: Hold near terminal
    P->>S: EMV contactless transaction with the token (cryptogram per payment)
    P-->>C: Approved or declined, decided by the issuer, shown by the terminal
```

LYRA's role: the interface, Face ID gating, and a reference to the credential. Authorisation is the issuer's;
the cryptogram comes from the Secure Element; LYRA's servers aren't in the payment path at all.

## Requirements before activation

### Apple
| Requirement | Status |
|---|---|
| Apple Developer Program (paid) and App Store distribution | Not enrolled |
| Commercial agreement with Apple and the NFC & SE Platform entitlement; associated fees (not published) | Not requested |
| Written security and privacy policies and procedures (can exist before the entitlement is granted) | Drafting possible now |
| Secure Element applet built to Apple's specification; reviewed by an accredited third-party lab; bundle and configuration approved; hosted by Apple | Not built (needs the specification, which comes with the agreement) |
| Eligibility for payments: be a financial institution, or partner with one, and hold a payment services licence or a binding agreement with a licensed provider in the territory | Not in place |

### Banking and payment networks
| Requirement | Status |
|---|---|
| Issuing partner (Canadian bank or credit union) willing to provision to LYRA | Not in place |
| Network token services: Visa Token Service, Mastercard Digital Enablement Service; Interac debit only by agreement with Interac and issuers | Not in place |
| EMVCo-compliant contactless applet; network certification of the wallet | Not started |
| Issuer customer-verification flow (app-to-app or SDK) for adding cards | Not started |

### Regulatory (Canada)
| Requirement | Notes |
|---|---|
| Retail Payment Activities Act (Bank of Canada) | Registration if LYRA itself performs retail payment functions (holding funds, transmitting payment instructions, etc.); depends on whether the partner or LYRA performs them |
| PIPEDA, and Quebec's Law 25 for Quebec residents | Privacy assessments, consent, breach reporting; LYRA already keeps payment-related data on the device |
| Code of Conduct for the Payment Card Industry in Canada | Applies to networks and acquirers; relevant to partner terms |
| FINTRAC | Only if LYRA becomes a money services business (e.g. transfers); not needed for a card wallet alone |
| Accessibility and consumer-protection disclosures | Terms, fees (none planned), dispute path through the issuer |

### Security and compliance
| Requirement | Notes |
|---|---|
| PCI DSS | Scope is minimal because LYRA never handles card numbers, but the partner will require an assessment of any connected environment |
| Applet security evaluation | By the accredited lab, as part of Apple's review |
| Penetration test of the app and LYRA Cloud | Before launch |
| Incident response, key management, logging | Policies required by Apple and partners |

### Commercial
Apple's fees, issuer and network agreements, lab evaluation costs, insurance, support for disputes and lost
devices. None are incurred until you approve.

## What is built (free, now)

| Part | Where | Status |
|---|---|---|
| LYRA Pay screen in Wallet Studio: the approved cardholder, "Not active", the live activation checklist, protections | `LYRA/Pay/LYRAPayView.swift` | Built (iOS and macOS); not yet viewed on the iPhone |
| `ContactlessPaymentPlatform` interface: availability, provisioning, presentation, credential list | `LYRA/Pay/LYRAPayPlatform.swift` | Built |
| `InactivePaymentPlatform`: the only implementation; refuses every operation with the real reason | same | Built |
| `ProvisionedCredential`: reference and display data only, with no field for a card number, expiry, CVV or PIN | same | Built |
| Live device checks: NFC hardware, Face ID | same | Built |
| Server refuses payment-credential kinds in the encrypted vault | `backend/app/routers/vault.py` | Tested |

## Not done on purpose

No simulated payments or approvals, no card-number entry, no reading of payment cards over NFC, no workaround of
Apple's entitlement, and no use of Apple Pay's private interfaces. Until activation, customers use Apple Wallet
for contactless payments; LYRA's cardholder cards are display-only.

## Sources

- Apple: [NFC & SE Platform for secure contactless transactions](https://developer.apple.com/support/nfc-se-platform)
- Apple Platform Security: [NFC & SE Platform security](https://support.apple.com/guide/security/nfc-se-platform-security-secda20f3f41/web)
- Apple Newsroom: [Developers can soon offer in-app NFC transactions using the Secure Element](https://www.apple.com/newsroom/2024/08/developers-can-soon-offer-in-app-nfc-transactions-using-the-secure-element/)
