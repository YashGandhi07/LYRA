#!/bin/bash
# Real email for the development account server, free: sends LYRA's codes from your own Gmail account through
# Google's SMTP server with an app password (needs 2-Step Verification on the Google account; create one at
# myaccount.google.com/apppasswords). The password is typed hidden and stored in your Mac's login Keychain, not in
# a file. Remove with: scripts/set-email.sh --remove
set -euo pipefail
SERVICE=lyra-dev-smtp
if [ "${1:-}" = "--remove" ]; then
  security delete-generic-password -s "$SERVICE" >/dev/null 2>&1 || true; rm -f "$(dirname "$0")/../.devdata/smtp-user"
  echo "Removed. The server goes back to showing codes on this Mac."; exit 0
fi
read -r -p "Gmail address to send from: " user
read -r -s -p "App password (hidden): " pw; echo
pw=${pw// /}
[ ${#pw} -eq 16 ] || { echo "An app password is 16 letters." >&2; exit 1; }
security add-generic-password -U -s "$SERVICE" -a "$user" -w "$pw"
mkdir -p "$(dirname "$0")/../.devdata"; echo "$user" > "$(dirname "$0")/../.devdata/smtp-user"; chmod 600 "$(dirname "$0")/../.devdata/smtp-user"
echo "Saved. Restart scripts/dev-server.sh: codes are now emailed from $user."
