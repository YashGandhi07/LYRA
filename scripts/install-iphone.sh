#!/usr/bin/env bash
# Builds LYRA with free Personal Team signing and installs it on a connected iPhone (Developer Mode on).
# Your Team ID lives in Local.xcconfig, which is git-ignored:  DEVELOPMENT_TEAM = <your team id>
# Usage: scripts/install-iphone.sh            (re-run it every 7 days, when free provisioning expires)
set -euo pipefail
cd "$(dirname "$0")/.."
[ -f Local.xcconfig ] || { echo "Create Local.xcconfig with: DEVELOPMENT_TEAM = <your Personal Team ID>"; exit 1; }
# Read devicectl's JSON rather than its table. A cabled iPhone is normally listed as "available (paired)": CoreDevice
# opens the developer tunnel on demand (xcodebuild and devicectl do that), so "connected" only shows while one is open.
# A usable iPhone is physical, paired and has a transport (cable preferred over the local network).
DEVICES_JSON=$(mktemp -t lyra-devices)
trap 'rm -f "$DEVICES_JSON"' EXIT
xcrun devicectl list devices --json-output "$DEVICES_JSON" >/dev/null 2>&1 || true
DEVICE=$(/usr/bin/python3 -I - "$DEVICES_JSON" <<'PY'
import json, sys
try:
    devices = json.load(open(sys.argv[1]))["result"]["devices"]
except Exception:
    sys.exit(0)
usable = []
for d in devices:
    hw, conn = d.get("hardwareProperties", {}), d.get("connectionProperties", {})
    if (hw.get("reality") == "physical" and hw.get("deviceType") == "iPhone"
            and conn.get("pairingState") == "paired" and conn.get("transportType") in ("wired", "localNetwork")):
        usable.append((conn.get("transportType") != "wired", hw.get("udid", "")))
if usable:
    print(sorted(usable)[0][1])
PY
)
[ -n "$DEVICE" ] || { echo "No connected iPhone. Connect it by cable, unlock it, trust this Mac and turn on Developer Mode. Check with: xcrun devicectl device info details --device <name>"; exit 1; }
APP=build/device/Build/Products/Debug-iphoneos/LYRA.app
# Debug build (test hooks kept) compiled with optimization for every target, packages included: the on-device
# voice model runs many times slower unoptimized. LYRA_UNOPTIMIZED=1 builds a plain Debug build for the debugger.
OPT=(SWIFT_OPTIMIZATION_LEVEL=-O GCC_OPTIMIZATION_LEVEL=s SWIFT_COMPILATION_MODE=wholemodule)
[ "${LYRA_UNOPTIMIZED:-0}" = 1 ] && OPT=()
build() {
  xcodebuild -project LYRA.xcodeproj -scheme LYRA -configuration Debug -destination "id=$DEVICE" \
    -derivedDataPath build/device -xcconfig Local.xcconfig -allowProvisioningUpdates ${OPT[@]+"${OPT[@]}"} "$@" -quiet
}
# Every nested bundle is checked on its own: an incremental build once refreshed an extension's profile without
# re-signing the extension, and iOS refused to launch LYRA ("invalid code signature") while a --deep check of the
# app passed. If any part fails, rebuild from clean once.
signed() {
  local ok=0
  for b in "$APP" "$APP"/PlugIns/*.appex; do
    [ -d "$b" ] || continue
    codesign --verify --strict "$b" 2>/dev/null || { echo "Signature check failed: ${b#"$APP"/}"; ok=1; }
  done
  return $ok
}
build build
signed || { echo "Rebuilding from clean so every part is re-signed."; build clean build; signed; }
xcrun devicectl device install app --device "$DEVICE" "$APP" >/dev/null
xcrun devicectl device process launch --device "$DEVICE" app.lyra.prototype.k7q2 >/dev/null \
  && echo "LYRA installed and launched." \
  || echo "LYRA installed. If it won't open: Settings → General → VPN & Device Management → trust your developer certificate."
# Free Apple Account builds stop opening 7 days after signing. Say when, so it's never a surprise.
EXP=$(security cms -D -i "$APP/embedded.mobileprovision" 2>/dev/null | plutil -extract ExpirationDate raw -o - - 2>/dev/null || true)
[ -n "$EXP" ] && echo "This build opens until $EXP (UTC). Run this script again before then."
exit 0
