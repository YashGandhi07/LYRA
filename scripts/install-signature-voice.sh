#!/usr/bin/env bash
# Copies LYRA's signature voice into LYRA/SignatureVoice.bundle (git-ignored) so the next build includes it.
#  - Model: Qwen3-TTS-12Hz-0.6B-Base-8bit (Apache-2.0), mlx-community on Hugging Face, from the local download in
#    ~/Library/Application Support/LYRA-Models. Nothing is downloaded here; the weights are checked by SHA-256.
#  - Reference: the owner's approved voice clip and its transcript, kept private in LYRA-Models/signature-voice.
#    It is never committed: the bundle is git-ignored and repo-audit refuses audio files.
set -euo pipefail
cd "$(dirname "$0")/.."
M="$HOME/Library/Application Support/LYRA-Models"
SRC="$M/Qwen3-TTS-0.6B-Base-8bit"; REF="$M/signature-voice"
DST=LYRA/SignatureVoice.bundle
[ -f "$SRC/config.json" ] || { echo "The voice model isn't on this Mac (see docs/VOICE.md)."; exit 1; }
[ -f "$REF/ref_clip.wav" ] && [ -f "$REF/reference.txt" ] || { echo "The approved voice reference isn't on this Mac."; exit 1; }
check() { [ "$(shasum -a 256 "$1" | cut -d' ' -f1)" = "$2" ] || { echo "Checksum mismatch: $1"; exit 1; }; }
# SHA-256 of the files downloaded on 20 Dec 2026.
check "$SRC/model.safetensors" 9488e7005cc0cf44f8804eb543668d0763bb1c649ce6f1eddc663519524b3182
check "$SRC/speech_tokenizer/model.safetensors" 836b7b357f5ea43e889936a3709af68dfe3751881acefe4ecf0dbd30ba571258
rm -rf "$DST"; mkdir -p "$DST/model"
rsync -a --exclude ".cache" --exclude "README.md" "$SRC/" "$DST/model/"
cp "$REF/ref_clip.wav" "$DST/reference.wav"; cp "$REF/reference.txt" "$DST/reference.txt"
cat > "$DST/Info.plist" <<'PL'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict><key>CFBundleIdentifier</key><string>app.lyra.prototype.k7q2.signaturevoice</string>
<key>CFBundleName</key><string>SignatureVoice</string><key>CFBundlePackageType</key><string>BNDL</string></dict></plist>
PL
du -sh "$DST" | cut -f1 | xargs echo "SignatureVoice.bundle ready:"
