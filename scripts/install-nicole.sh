#!/usr/bin/env bash
# Copies Nicole's model files into LYRA/Nicole.bundle (git-ignored) so the next build includes them.
# Source: the pinned, verified download in ~/Library/Application Support/LYRA-Models (docs/VOICE.md). Nothing is
# downloaded here; only the files LYRA needs are copied, and the large ones are checked against their SHA-256.
set -euo pipefail
cd "$(dirname "$0")/.."
SRC="$HOME/Library/Application Support/LYRA-Models/Kokoro-82M-CoreML-INT8@4ef656f"
DST=LYRA/Nicole.bundle
[ -d "$SRC" ] || { echo "Nicole's files aren't on this Mac (see docs/VOICE.md)."; exit 1; }
check() { [ "$(shasum -a 256 "$1" | cut -d' ' -f1)" = "$2" ] || { echo "Checksum mismatch: $1"; exit 1; }; }
# Published SHA-256 of the weights at revision 4ef656f5 (Hugging Face file listing, 16 Dec 2026).
check "$SRC/kokoro_5s.mlmodelc/weights/weight.bin" 2dfc4610bdac87159e33e6f3d3c011c110928f89916d9a59621eff48e7523c6a
rm -rf "$DST"; mkdir -p "$DST"
cp -R "$SRC/kokoro_5s.mlmodelc" "$DST/"
cp "$SRC/us_gold.json" "$SRC/us_silver.json" "$SRC/vocab_index.json" "$DST/"
# Stock Kokoro voices (Apache 2.0, about 10 KB each): Nicole, and the candidates Heart, Bella and Sarah.
for v in af_nicole af_heart af_bella af_sarah; do [ -f "$SRC/voices/$v.json" ] && cp "$SRC/voices/$v.json" "$DST/"; done
cat > "$DST/Info.plist" <<'PL'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict><key>CFBundleIdentifier</key><string>app.lyra.prototype.k7q2.nicole</string>
<key>CFBundleName</key><string>Nicole</string><key>CFBundlePackageType</key><string>BNDL</string></dict></plist>
PL
du -sh "$DST" | cut -f1 | xargs echo "Nicole.bundle ready:"
