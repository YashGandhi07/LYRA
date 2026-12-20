#!/bin/bash
# Test LYRA as a brand-new user on your iPhone, and get your own data back afterwards. Touches LYRA only.
#
#   scripts/fresh-user-test.sh backup            copy LYRA's data off the iPhone to ~/Documents/LYRA-Backups/<time>
#   scripts/fresh-user-test.sh reset             backup, then clear LYRA's data in place (no reinstall): welcome
#                                                screen, signed out. Permissions you already granted stay granted.
#   scripts/fresh-user-test.sh restore <folder>  put a backup back in place (no reinstall)
#
# The backup holds LYRA's Documents and Library (settings, wallet, notes, history). Files LYRA encrypted stay
# encrypted: their key stays in the iPhone's Keychain, so a restore on the same iPhone reads them again. Reset and
# restore are done by the Debug build itself at launch (LYRA/DebugReset.swift). The backup folder is readable by your Mac user only. Apple Health, Calendar, Reminders
# and other apps are not touched.
set -euo pipefail
cd "$(dirname "$0")/.."
DEV=${LYRA_DEVICE:-00008160-00144D983628000A}
BID=app.lyra.prototype.k7q2
ROOT="$HOME/Documents/LYRA-Backups"

backup() {
  local dir="$ROOT/$(date +%Y-%m-%d_%H%M%S)"
  mkdir -p "$dir"; chmod 700 "$ROOT" "$dir"
  for part in Documents Library; do
    xcrun devicectl device copy from --device "$DEV" --domain-type appDataContainer --domain-identifier "$BID" \
      --source "$part" --destination "$dir/$part" >/dev/null
  done
  rm -rf "$dir/Library/Caches"                       # rebuilt by the app
  local n; n=$(find "$dir" -type f | wc -l | tr -d ' ')
  [ "$n" -gt 0 ] || { echo "Backup is empty: stopping." >&2; exit 1; }
  (cd "$dir" && find . -type f ! -name MANIFEST.sha256 -print0 | xargs -0 shasum -a 256 > MANIFEST.sha256)
  echo "$dir" > "$ROOT/LATEST"
  echo "Backed up $n files to $dir" >&2
  echo "$dir"
}

reinstall() {   # only if the app is missing or broken; reset and restore don't need it
  xcrun devicectl device process terminate --device "$DEV" --pid "$(xcrun devicectl device info processes --device "$DEV" 2>/dev/null | awk '/LYRA.app\/LYRA/{print $1; exit}')" >/dev/null 2>&1 || true
  xcrun devicectl device uninstall app --device "$DEV" "$BID" >/dev/null
  bash scripts/install-iphone.sh >/dev/null
}

launch() { xcrun devicectl device process launch --device "$DEV" --terminate-existing "$BID" -- "$@" >/dev/null; }

case "${1:-}" in
  backup) backup >/dev/null ;;
  reset)
    dir=$(backup)
    launch -debugFreshUser YES
    echo "LYRA has been cleared in place and is showing the welcome screen. Your data: $dir"
    echo "Put it back with: scripts/fresh-user-test.sh restore \"$dir\"" ;;
  restore)
    dir=${2:-$(cat "$ROOT/LATEST" 2>/dev/null || true)}
    [ -d "$dir/Library" ] || { echo "No backup at '$dir'." >&2; exit 1; }
    (cd "$dir" && shasum -a 256 -c --quiet MANIFEST.sha256) || { echo "Backup failed its checksum: not restoring." >&2; exit 1; }
    for part in Documents Library; do
      [ -d "$dir/$part" ] && xcrun devicectl device copy to --device "$DEV" --domain-type appDataContainer \
        --domain-identifier "$BID" --source "$dir/$part" --destination "tmp/restore/$part" >/dev/null
    done
    launch -debugRestore YES
    echo "Restored $dir in place. LYRA is open with your previous data." ;;
  *) sed -n 2,13p "$0"; exit 1 ;;
esac
