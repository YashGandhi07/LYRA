#!/bin/bash
# Exercises sign-pass.sh with a throwaway certificate authority and signer made just for this test (Wallet would
# reject them; the point is to check the manifest, the signature structure and the refusals).
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd); t=$(mktemp -d); trap 'rm -rf "$t"' EXIT; cd "$t"
openssl req -x509 -newkey rsa:2048 -nodes -keyout ca.key -out ca.pem -days 1 -subj "/CN=Test WWDR" 2>/dev/null
openssl req -newkey rsa:2048 -nodes -keyout signer.key -out signer.csr -subj "/UID=pass.app.lyra.test/CN=Pass Type ID: pass.app.lyra.test/OU=ABCDE12345" 2>/dev/null
openssl x509 -req -in signer.csr -CA ca.pem -CAkey ca.key -CAcreateserial -out signer.pem -days 1 2>/dev/null
mkdir pass; printf '{"passTypeIdentifier":"pass.app.lyra.test","serialNumber":"x"}' > pass/pass.json; printf 'PNG' > pass/icon.png
LYRA_TEST_PEM=1 "$here/sign-pass.sh" pass signer.pem ca.pem out.pkpass >/dev/null
mkdir x; (cd x && unzip -q ../out.pkpass)
ls x | sort | tr '\n' ' ' | grep -q "icon.png manifest.json pass.json signature" || { echo "FAIL contents"; exit 1; }
[ "$(python3 -c 'import json; print(json.load(open("x/manifest.json"))["pass.json"])')" = "$(shasum -a 1 x/pass.json | cut -d' ' -f1)" ] || { echo "FAIL manifest"; exit 1; }
openssl smime -verify -binary -inform DER -in x/signature -content x/manifest.json -CAfile ca.pem -purpose any -out /dev/null 2>/dev/null || { echo "FAIL signature"; exit 1; }
printf 'tampered' >> x/manifest.json
if openssl smime -verify -binary -inform DER -in x/signature -content x/manifest.json -CAfile ca.pem -purpose any -out /dev/null 2>/dev/null; then echo "FAIL tamper accepted"; exit 1; fi
printf '{"passTypeIdentifier":"pass.someone.else"}' > pass/pass.json
if LYRA_TEST_PEM=1 "$here/sign-pass.sh" pass signer.pem ca.pem bad.pkpass 2>/dev/null; then echo "FAIL mismatch accepted"; exit 1; fi
echo "sign-pass: manifest, signature, tamper detection and certificate mismatch all OK"
