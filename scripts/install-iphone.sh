#!/usr/bin/env bash
# Builds LYRA with free Personal Team signing and installs it on a connected iPhone (Developer Mode on).
# Your Team ID lives in Local.xcconfig, which is git-ignored:  DEVELOPMENT_TEAM = <your team id>
# Usage: scripts/install-iphone.sh            (re-run it every 7 days, when free provisioning expires)
set -euo pipefail
cd "$(dirname "$0")/.."
[ -f Local.xcconfig ] || { echo "Create Local.xcconfig with: DEVELOPMENT_TEAM = <your Personal Team ID>"; exit 1; }
DEVICE=$(xcrun devicectl list devices 2>/dev/null | awk '/physical/ && /connected/ && /iPhone/ { for (i=1;i<=NF;i++) if ($i ~ /^[0-9A-F]{8}-[0-9A-F]{16}$/) print $i }' | head -1)
[ -n "$DEVICE" ] || { echo "No connected iPhone. Connect it by cable, unlock it and turn on Developer Mode."; exit 1; }
xcodebuild -project LYRA.xcodeproj -scheme LYRA -configuration Debug -destination "id=$DEVICE" \
  -derivedDataPath build/device -xcconfig Local.xcconfig -allowProvisioningUpdates build -quiet
APP=build/device/Build/Products/Debug-iphoneos/LYRA.app
codesign --verify --deep --strict "$APP"
xcrun devicectl device install app --device "$DEVICE" "$APP" >/dev/null
xcrun devicectl device process launch --device "$DEVICE" app.lyra.prototype.k7q2 >/dev/null \
  && echo "LYRA installed and launched." \
  || echo "LYRA installed. If it won't open: Settings → General → VPN & Device Management → trust your developer certificate."
