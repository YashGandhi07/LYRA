#!/bin/bash
# Signs a LYRA Wallet pass folder (prepared in the app: Membership → Wallet → Prepare pass for signing).
#
#   scripts/wallet/sign-pass.sh <pass-folder> <certificate.p12> <AppleWWDRCA.pem> <out.pkpass>
#
# The .p12 is your Pass Type ID certificate and private key, exported from Keychain Access. Keep it outside this
# repository. openssl asks for its password itself; this script never sees or stores it. The extracted key lives
# only in a private temporary folder that is deleted on exit, even after an error.
set -euo pipefail
[ $# -eq 4 ] || { echo "usage: $0 <pass-folder> <certificate.p12> <AppleWWDRCA.pem> <out.pkpass>" >&2; exit 64; }
abs() { echo "$(cd "$(dirname "$1")" && pwd)/$(basename "$1")"; }
src=$(abs "$1"); p12=$(abs "$2"); wwdr=$(abs "$3"); out=$(abs "$4")
repo=$(cd "$(dirname "$0")/../.." && pwd)
case "$p12" in "$repo"/*) echo "Refusing: keep the certificate outside the repository." >&2; exit 65;; esac
[ -f "$src/pass.json" ] || { echo "No pass.json in $src" >&2; exit 66; }

work=$(mktemp -d); chmod 700 "$work"; trap 'rm -rf "$work"' EXIT
if [ "${LYRA_TEST_PEM:-}" = 1 ]; then cp "$p12" "$work/cert.pem"; cp "${p12%.pem}.key" "$work/key.pem"   # tests only
else
  openssl pkcs12 -in "$p12" -clcerts -nokeys -out "$work/cert.pem" -legacy 2>/dev/null || openssl pkcs12 -in "$p12" -clcerts -nokeys -out "$work/cert.pem"
  openssl pkcs12 -in "$p12" -nocerts -nodes -out "$work/key.pem" -legacy 2>/dev/null || openssl pkcs12 -in "$p12" -nocerts -nodes -out "$work/key.pem"
fi
chmod 600 "$work/key.pem"

# The certificate must be for the same Pass Type ID as the pass, or Wallet will reject it.
want=$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["passTypeIdentifier"])' "$src/pass.json")
have=$(openssl x509 -in "$work/cert.pem" -noout -subject -nameopt multiline | awk -F' = ' '/userId|UID/{print $2; exit}')
[ "$want" = "$have" ] || { echo "Refusing: the certificate is for '$have' but the pass is for '$want'." >&2; exit 67; }
if ! openssl x509 -in "$work/cert.pem" -noout -checkend 0 >/dev/null; then echo "Refusing: the certificate has expired." >&2; exit 68; fi

mkdir "$work/pass"
( cd "$src" && find . -type f ! -name '.DS_Store' ! -name manifest.json ! -name signature -exec cp {} "$work/pass/" \; )
cd "$work/pass"
{ printf '{'; first=1
  for f in $(ls | sort); do [ $first = 1 ] || printf ','; first=0; printf '"%s":"%s"' "$f" "$(shasum -a 1 "$f" | cut -d' ' -f1)"; done
  printf '}'; } > manifest.json
openssl smime -binary -sign -signer "$work/cert.pem" -inkey "$work/key.pem" -certfile "$wwdr" \
  -in manifest.json -out signature -outform DER
rm -f "$out"; zip -qX "$out.tmp" $(ls | sort) && mv "$out.tmp" "$out"
echo "Signed: $out ($(ls | wc -l | tr -d ' ') files). AirDrop it to your iPhone or choose it in LYRA → Membership → Wallet."
