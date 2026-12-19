# Wallet: cardholder, cards, Apple Wallet and Apple Pay

Status labels: **tested** (automated tests or checked on a device, as stated), **built** (compiles, not yet
checked on the iPhone), **blocked** (needs something outside this repository).

## Cardholder on You

| Part | Status |
|---|---|
| Holder drawn as layers: the picture behind the cards, then once per slot cut at that slot's lip, so leather covers each card; contact shadow at each lip | built, Simulator screenshots |
| Proportions measured on the approved reference (`HolderGeometry.reference`), single pocket or separate slots (`slotLips`) | tested (LYRAKit `CardholderTests`) |
| LYRA's original designs (Noir weave, Noir leather) rendered by `scripts/make-cardholder.swift`: transparent HEIC, nearly square corners, no lettering, monogram or third-party pattern | built |
| Imported private artwork: re-encoded without metadata, kept in LYRA's protected storage on the device, never uploaded; the photo's own cards painted over; the holder lifted out of its background with Apple's on-device subject mask (Vision) and cached per fit | built; lift verified on the Mac, not available in the Simulator |
| Cards: pull out (up behind the lip, then forward), flip without mirroring, swipe to the next card, swipe down or tap the holder to put back, haptics, Reduce Motion fades, VoiceOver actions | built, Simulator |
| Wallet Studio: designs, import and Fit, up to 8 cards, colour, picture, private note behind Face ID, reorder, hide, delete; card numbers refused | built; model rules tested |

Designer brands: LYRA ships no designer patterns, logos or lettering, and does not recreate them. A customer may
import a photo of a holder they own; it stays on their device. Bundling any brand's artwork in a public release
would need that brand's permission.

## Personal digital cardholder

| Part | Status |
|---|---|
| Card types: credit and debit card profiles, student IDs, membership, loyalty, gift and custom cards (up to 12) | built; model tested |
| Create (type-aware form), detail screen, edit, reorder, hide, delete with confirmation; colours, finishes (matte, leather, brushed metal, linen) and pictures | built, Simulator |
| Payment card profiles keep only bank, network, credit/debit/prepaid, nickname and last four digits; no field for the full number, CVV, PIN or banking credentials; text that records a PIN or security code, or 12+ digits in a row, is refused | tested (`CardholderTests`) |
| Encrypted storage: AES-256-GCM, key generated on the device and kept in the Keychain (this device only, after first unlock), plus iOS Data Protection; older plaintext files sealed on first launch; a file that can't be opened yet is never overwritten; failed saves are reported | built; migration and sealing checked in the Simulator (signed build) |
| Private details (last four, card numbers, notes) only after Face ID / passcode, on the card back and the detail screen | built |
| Imported card pictures: numbers, dates, codes and barcodes covered on the device (Vision text and barcode recognition) before saving | built; rule tested, recognition not yet checked on the iPhone |
| Kept out of the account server and the assistant: nothing in the cardholder is sent anywhere or exposed to the on-device model or App Intents | by design (no such code path) |
| Payment profiles can't pay and say so; "Open Apple Wallet" opens Apple's own card setup (`PKPassLibrary.openPaymentSetup`) | built |

No paid service is needed for any of this.

## Apple Wallet pass (PassKit)

The membership page adds a **signed** `.pkpass` with Apple's own Add to Wallet sheet (`PKAddPassesViewController`)
and checks that the pass belongs to this member before offering it.

**Blocked:** signing a pass needs a paid Apple Developer Program membership, a Pass Type ID and its certificate.
Until then LYRA cannot produce a pass that Wallet accepts, and it does not pretend to. Once the certificate exists,
the pass should be signed on the account server (the certificate never ships in the app) and downloaded by an
authenticated member.

## Membership linked to an account

**Blocked on the account server** (FastAPI + PostgreSQL, in progress). Today the membership card is stored on the
device only. When accounts exist, the card's member number and edition come from the authenticated account and
the pass is issued per account.

## Apple Pay

**Not built, deliberately.** Apple Pay needs a paid Developer Program membership, a Merchant ID and certificate, a
payment processor account (for example Stripe), and something to sell with a price. None exists yet, and no
payment is ever simulated. When those are approved: `PKPaymentAuthorizationController` in the app, payment tokens
sent only to the account server, the charge made by the processor's server API, and the result shown only after
the processor confirms it.
