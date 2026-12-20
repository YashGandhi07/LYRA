#!/bin/bash
# Development fallback only: a LYRA-only Gmail account (never your personal address); LYRA uses Resend. Sends through
# Google's SMTP server with an app password (needs 2-Step Verification; create one at
# myaccount.google.com/apppasswords). Paste the password exactly as Google shows it: spaces, non-breaking spaces and
# line breaks are removed. It is typed hidden, never printed or logged, never passed on a command line, and stored
# in your Mac's login Keychain. The script then reads it back to confirm it was saved, and checks that Gmail accepts it.
#
#   scripts/set-email.sh             set up (or replace)
#   scripts/set-email.sh --check     confirm what's saved and that Gmail accepts it
#   scripts/set-email.sh --remove    remove it; the server goes back to showing codes on this Mac
set -euo pipefail
set +x                                              # never trace: a trace would print the password
SERVICE=${LYRA_SMTP_KEYCHAIN_SERVICE:-lyra-dev-smtp}
DIR=${LYRA_SMTP_DIR:-"$(cd "$(dirname "$0")/.." && pwd)/.devdata"}
USER_FILE="$DIR/smtp-user"

smtp_check() {   # $1 = address; password comes from the Keychain on stdin to Python, never as an argument
  security find-generic-password -s "$SERVICE" -a "$1" -w 2>/dev/null | python3 -c '
import smtplib, sys
user, pw = sys.argv[1], sys.stdin.read().strip()
try:
    s = smtplib.SMTP("smtp.gmail.com", 587, timeout=15); s.starttls()
except Exception as e:
    print(f"Couldn'"'"'t reach Gmail ({type(e).__name__}). Check your connection."); sys.exit(1)
try:
    s.login(user, pw); s.quit()
    print("Gmail accepted the app password.")
except Exception:
    # A wrong password gives an authentication error; Gmail may also simply hang up. Either way: not accepted.
    print("Gmail didn'"'"'t accept that address and app password. Check the address, create a new app password, and run this again.")
    sys.exit(1)
' "$1"
}

case "${1:-}" in
  --remove)
    if [ -f "$USER_FILE" ]; then security delete-generic-password -s "$SERVICE" -a "$(cat "$USER_FILE")" >/dev/null 2>&1 || true; fi
    rm -f "$USER_FILE"; echo "Removed. The server goes back to showing codes on this Mac."; exit 0 ;;
  --check)
    [ -f "$USER_FILE" ] || { echo "Nothing is set up yet."; exit 1; }
    user=$(cat "$USER_FILE")
    security find-generic-password -s "$SERVICE" -a "$user" >/dev/null 2>&1 || { echo "No password in the Keychain for $user."; exit 1; }
    echo "Saved in the Keychain for $user."
    [ "${2:-}" = "--offline" ] || smtp_check "$user"; exit $? ;;
esac

IFS= read -r -p "Gmail address to send from: " user
user=$(printf '%s' "$user" | LC_ALL=C tr -d '[:space:]')
[[ "$user" =~ ^[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}$ ]] || { echo "That doesn't look like an email address." >&2; exit 1; }

IFS= read -r -s -p "App password (paste it; nothing will show): " raw; echo
# Keep letters only: Google's app passwords are 16 letters, shown in groups; what's pasted may carry ordinary or
# non-breaking spaces, tabs or a line break. LC_ALL=C makes multi-byte characters count as non-letters.
pw=$(printf '%s' "$raw" | LC_ALL=C tr -cd 'A-Za-z' | tr 'A-Z' 'a-z')
received=$(printf '%s' "$raw" | LC_ALL=C wc -c | tr -d ' ')
unset raw
if [ ${#pw} -ne 16 ]; then
  echo "Found ${#pw} letters in what was pasted (${received} bytes in all); an app password has 16. Nothing was saved." >&2
  unset pw; exit 1
fi

# Save through security's interactive mode, so the password goes over a pipe, not on a command line others can see.
printf 'add-generic-password -U -s "%s" -a "%s" -l "LYRA development email" -w "%s"\n' "$SERVICE" "$user" "$pw" | security -i >/dev/null
# Read it back and compare without printing either.
if [ "$(security find-generic-password -s "$SERVICE" -a "$user" -w 2>/dev/null)" != "$pw" ]; then
  unset pw; echo "The Keychain didn't save it. Nothing changed." >&2; exit 1
fi
unset pw
mkdir -p "$DIR"; chmod 700 "$DIR"
printf '%s\n' "$user" > "$USER_FILE"; chmod 600 "$USER_FILE"
echo "Saved in your Keychain and confirmed."
if [ "${LYRA_SMTP_SKIP_CHECK:-}" = 1 ]; then exit 0; fi
smtp_check "$user" && echo "Done. Tell Claude, and the server will be restarted to send real email from $user."
