# Membership and Apple Wallet

_Last updated: 13 December 2026 · Maintainer: Yash Gandhi_

## Your card
You → Account → Membership. Create your card once: it shows your name, Founder Edition, a membership number made for you and the date you joined. Tap to flip, drag to tilt. Details are hidden until you confirm with Face ID.

## Apple Wallet
A real Wallet pass must be signed with a Pass Type ID certificate from a paid Apple Developer account. When that's set up:
1. In Membership → Wallet, enter the Pass Type ID and Team ID, then **Prepare pass for signing** and save the folder to your Mac.
2. On the Mac, run `scripts/wallet/sign-pass.sh` with your certificate (it never leaves your Mac).
3. AirDrop the signed `.pkpass` to your iPhone, or choose it in Membership → Wallet and tap **Add to Apple Wallet**.

Wallet shows the card's artwork and details, but not LYRA's 3D animations. To change the pass (for example, a new name), prepare and sign it again: Wallet replaces the old one because the serial number stays the same.

The card has no monetary value and is not a payment card.
