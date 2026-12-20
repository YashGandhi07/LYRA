#!/bin/bash
# Prints a fresh set of secrets for backend/.env. Nothing is stored or sent anywhere.
set -euo pipefail
r() { python3 -c "import secrets,sys; print(secrets.token_hex(int(sys.argv[1])))" "$1"; }
echo "LYRA_OWNER_DB_PASSWORD=$(r 24)"
echo "LYRA_APP_DB_PASSWORD=$(r 24)"
echo "LYRA_JWT_SECRET=$(r 32)"
echo "LYRA_HMAC_KEY=$(r 32)"
echo "LYRA_DATA_KEY=$(python3 -c 'import base64,secrets; print(base64.b64encode(secrets.token_bytes(32)).decode())')"
