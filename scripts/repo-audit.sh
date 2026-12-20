#!/bin/bash
# Repository privacy and security audit. Run locally and in CI; exits non-zero on any finding.
# Checks tracked files for credentials, signing material, home-directory paths, real-looking emails,
# non-generic development team IDs and AI co-author trailers in history.
set -u
cd "$(git rev-parse --show-toplevel)"
fail=0
report() { echo "FAIL: $1"; fail=1; }

files=$(git ls-files)

# 1. Credentials and keys
if git grep -nIE 'gh[pousr]_[A-Za-z0-9]{20,}|github_pat_[A-Za-z0-9_]{20,}|sk-[A-Za-z0-9]{20,}|AKIA[0-9A-Z]{16}|BEGIN [A-Z ]*PRIVATE KEY|xox[baprs]-[A-Za-z0-9-]{10,}' -- . ':!scripts/repo-audit.sh'; then
  report "possible credential in tracked files"
fi

# 2. Signing material
if echo "$files" | grep -Ei '\.(p12|cer|mobileprovision|provisionprofile|pem|key)$'; then report "signing material tracked"; fi

# 3. Absolute home-directory paths
if git grep -nIE '/Users/[A-Za-z0-9._-]+/' -- . ':!scripts/repo-audit.sh'; then report "absolute home path in tracked files"; fi

# 4. Email addresses other than reserved example domains and GitHub noreply
emails=$(git grep -hIoE '[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}' -- . ':!scripts/repo-audit.sh' \
  | grep -viE '@([A-Za-z0-9-]+\.)*example(\.(com|org|net))?$|@([A-Za-z0-9-]+\.)*(test|invalid)$|@users\.noreply\.github\.com$|^onboarding@resend\.dev$' \
  | grep -vxF 'testrealm@host.com' | sort -u)      # reserved test domains (RFC 2606) and the RFC 2617 digest test vector's realm
[ -n "$emails" ] && { echo "$emails"; report "non-example email address in tracked files"; }

# 5. Hard-coded development team
if git grep -nIE 'DEVELOPMENT_TEAM = [A-Z0-9]{10};' -- '*.pbxproj'; then report "development team ID committed"; fi

# 6. AI co-author trailers in history
if git log --format='%B' | grep -qi '^co-authored-by:'; then report "co-author trailer found in history"; fi

[ $fail -eq 0 ] && echo "repo-audit: clean ($(echo "$files" | wc -l | tr -d ' ') tracked files, $(git rev-list --count HEAD) commits)"
exit $fail
