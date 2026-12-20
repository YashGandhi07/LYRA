#!/bin/bash
# Fails if any debug-only launch argument or screenshot hook is present in a Release binary.
# Usage: scripts/check-release-hooks.sh <path to Release LYRA binary>
set -euo pipefail
bin=$1
# A missing or unreadable binary must fail, not pass silently.
[ -f "$bin" ] && strings -a "$bin" >/dev/null || { echo "release-hooks: not a readable binary: $bin" >&2; exit 2; }
hooks="debugTab debugSub debugPaymentSample debugSheet debugMembershipName debugUnlock debugInsights debugSamples debugCall debugCallPairing debugCallDial debugCallHangUpAfter debugCallPurpose debugCallUtterances debugVoice debugVoiceListen debugVoicePreviews debugHour debugChat debugNicole debugNicoleMinutes debugSignature debugHolderCard debugWalletSelfTest debugOnboardingStep debugVoiceSelfTest debugInstallSpeechModel debugFreshUser debugRestore debugImportDesigns debugSelectDesign debugPerf"
found=0
for h in $hooks; do
  if strings -a "$bin" | grep -q "$h"; then echo "FAIL: '$h' is in the Release binary" >&2; found=1; fi
done
[ $found = 0 ] && echo "release-hooks: none of $(echo $hooks | wc -w | tr -d ' ') debug hooks present"
exit $found
