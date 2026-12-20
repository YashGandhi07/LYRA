#!/bin/bash
# LYRA's transactional email through Resend (resend.com, free tier: 3,000 emails a month, 100 a day).
# Create a Resend account with a LYRA-only email address (not your personal one), then an API key with
# "Sending access". Until a LYRA domain is bought and verified in Resend, the sender is Resend's test address
# onboarding@resend.dev, which can only deliver to the email the Resend account was created with.
# The key is typed hidden, never printed or logged, never on a command line, and kept in your login Keychain.
#
#   scripts/set-resend.sh                    set up, or replace the key
#   scripts/set-resend.sh --from "LYRA <hello@your-domain>"   after the domain is verified in Resend
#   scripts/set-resend.sh --remove
set -euo pipefail
set +x
SERVICE=${LYRA_RESEND_KEYCHAIN_SERVICE:-lyra-dev-resend}
DIR=${LYRA_SMTP_DIR:-"$(cd "$(dirname "$0")/.." && pwd)/.devdata"}
mkdir -p "$DIR"; chmod 700 "$DIR"
case "${1:-}" in
  --remove) security delete-generic-password -s "$SERVICE" -a resend >/dev/null 2>&1 || true; rm -f "$DIR/resend-from"
            echo "Removed. The server goes back to showing codes on this Mac."; exit 0 ;;
  --from)   [[ "${2:-}" =~ ^[^\<\>]*\<[^@\<\>[:space:]]+@[^@\<\>[:space:]]+\.[A-Za-z]{2,}\>$ ]] || { echo 'Use the form: "LYRA <hello@your-domain>"'; exit 1; }
            printf '%s\n' "$2" > "$DIR/resend-from"; chmod 600 "$DIR/resend-from"; echo "Sender set to: $2"; exit 0 ;;
esac
IFS= read -r -s -p "Resend API key (paste it; nothing will show): " raw; echo
key=$(printf '%s' "$raw" | LC_ALL=C tr -d '[:space:]'); unset raw
[[ "$key" =~ ^re_[A-Za-z0-9_]{20,}$ ]] || { unset key; echo "That doesn't look like a Resend API key (they start with re_). Nothing was saved." >&2; exit 1; }
printf 'add-generic-password -U -s "%s" -a resend -l "LYRA Resend key" -w "%s"\n' "$SERVICE" "$key" | security -i >/dev/null
[ "$(security find-generic-password -s "$SERVICE" -a resend -w 2>/dev/null)" = "$key" ] || { unset key; echo "The Keychain didn't save it." >&2; exit 1; }
unset key
[ -f "$DIR/resend-from" ] || { printf '%s\n' "LYRA <onboarding@resend.dev>" > "$DIR/resend-from"; chmod 600 "$DIR/resend-from"; }
echo "Saved in your Keychain and confirmed. Sender: $(cat "$DIR/resend-from")"
echo "Tell Claude, and the server will be restarted to send through Resend."
