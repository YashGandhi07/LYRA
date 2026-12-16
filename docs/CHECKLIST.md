# Development checklist

## Checkpoint (resume here)
- Tests: 377 (331 general + 13 runtime + 32 Sentinel + 1 expensive crypto), iOS/macOS builds, Release hook check, audit clean.
- 16 Dec: owner's Final Master Specification received (44 sections). Health & Nutrition module added (docs/HEALTH.md):
  LYRAKit logic tested; screens Sim-checked. HealthKit entitlement added (LYRA/LYRA-iOS.entitlements); the free
  Personal Team signs it (profile includes healthkit, expires 23 Dec 20:57 UTC). Not yet run on the iPhone. Assistant answers, briefing line, Insights card, reminders and photo
  suggestions done. Food sources: parsers tested offline, requests gated by FoodSourceConsent; the app-side lookup
  UI and Keychain FDC key are to be built after approval (docs/NUTRITION_SOURCES.md).
- 16 Dec: Nicole runs on the iPhone (GPU path aborted the app → CPU + Neural Engine only; RTF 0.129, 67 MB).
  South Asian search aliases (27, checked on real CNF list). Still to tap through on device: HealthKit, food search.
- 16 Dec: Nicole integrated (dictionary + names + endings, whole-reply fallback); ending rules 84.1 % on held-out m–z;
  installed on iPhone with model; device measurement blocked by locked phone. CI green on a1915fd.
- 16 Dec: Nicole G2P measured unusable (1/300 exact, PER 44 %); integration waits for owner choice (VOICE.md).
- 16 Dec: food databases built (search screen, CNF on-device search, USDA key in Keychain, Open Food Facts barcode
  lookup), each off until turned on in Health settings. Installed on the iPhone; not yet tapped through on device.
- 16 Dec: owner trusted the certificate → **LYRA launches and runs on the iPhone** (Home with real calendar and
  reminders; existing data intact). Measured: launch to first frame 146–149 ms (Debug, 3 runs); idle on Home 0.0 % CPU,
  50 MB, 12 wake-ups / 28 s. Still to do on device: HealthKit connect, voice, calls, energy over normal use.
- 16 Dec iPhone launch diagnosis (corrected): with the cable in, launch fails "invalid code signature, inadequate
  entitlements or profile not trusted". Cause 1, found and fixed: the Control Center extension's profile had been
  refreshed without re-signing it (strict check of the .appex: "file modified"; a --deep check of the app missed
  it). install-iphone.sh now verifies every bundle and rebuilds clean on failure. After a fresh, verified build the
  launch is still refused: remaining cause is the developer certificate not trusted on the iPhone (owner action:
  Settings → General → VPN & Device Management). Earlier "not signing" note was wrong.
- 16 Dec round 3: final sealed health-question set 190/193 (spent); next recogniser change needs a new sealed set,
  ideally owner-written. CI green on 89538c4.
- 16 Dec: accuracy standard applied; docs/ACCURACY.md is the record. Next accuracy work needs the owner (own
  phrasing set) or the iPhone (labels, photos, speech). CI green on 3d90e54 (451d168 was superseded, not failed).
- 16 Dec: iPhone listed as paired but `devicectl` launch failed ("disconnected immediately"): needs cable/unlock.
- Nicole prep done in LYRAKit (chunker, fallback policy, resampler). Model wiring waits for download approval.
- Membership/account/Wallet/legal/support built and Sim-checked (docs/ACCOUNT.md); Face ID, Wallet, card back need the iPhone.
- Design refs: ~/Downloads/LYRA-wallet-video-reference.jpg + LYRA-cardholder-reference.jpg applied (Sim-checked, 4 states). Device check pending.
- CI: flaky timing test root cause = blocked concurrency threads; fixed in e402b8a (async waits, RuntimeTests own process).
- Auth evaluation: docs/AUTH_OPTIONS.md (Apple-first, then Supabase + SMTP; free projects pause after 1 week).
- Carrier: user chose Telnyx; preset added; TLS 1.3/FS re-verified 13 Dec. Account/number purchase needs approval.
- Latest work: System Health screen, safe settings loading, telephone sleep/wake/network recovery, call watchdog.
- Verified in Sim: System Health renders; damaged settings kept + logged end to end (7bd80bf).
- Not yet verified: System Health on the iPhone; sleep/wake reconnection with a live carrier.
- Blocked: iPhone launch (profile untrusted, re-checked 13 Dec); carrier choice; Nicole download approval.
- Blocker: the iPhone refuses to launch LYRA until the developer profile is trusted.
- Next action: once trusted, run the device checklist below; otherwise wait for approvals listed at the end.

Lets work resume accurately after an interruption. An item is ticked only when it has been verified as described.
"Sim" means the iOS Simulator on the Mac, which is not proof that something works on the iPhone.

## Done
- [x] Core, Guardian, Dialogue, Personal, Sentinel v2/v3, LYRA Call logic (tested; see [TESTING.md](TESTING.md))
- [x] Public repository, CI (audit, tests in two processes, unsigned macOS and iOS builds)
- [x] Barge-in race fixed; timing tests made event-based
- [x] Sentinel sentence vectors shipped with the app (bit-identical, revision-checked)
- [x] End-of-speech detection and hands-free follow-ups (detector tested; microphone path not device-tested)
- [x] Siri: StartLYRAConversationIntent and phrases; briefing and updates intents; Control Center control (built)
- [x] Urgent career-news ringing policy (tested); AlarmKit one-off alarm (built)
- [x] Installed on the iPhone 18 Pro with free Personal Team signing (2026-12-04, v1 design); every screen opened
- [x] Speech-permission crash and request-gate bug found on the device and fixed (PR #4)
- [x] v2 design on every screen: four tabs, Automations, time-of-day sky, night call screen (checked in Sim)
- [x] v2 app icon, launch and accent colours (checked in Sim)
- [x] README and docs rewritten; real Simulator screenshots

## Next
- [ ] Install the v2 build on the iPhone and compare every screen and the Home Screen icon with the design
- [ ] Voice conversation on the phone: recognition, end-of-speech tuning, barge-in, hands-free follow-ups
- [ ] Siri phrases, Action Button, Control Center
- [ ] Permissions on the phone: microphone, speech, calendar, reminders, notifications, alarms
- [ ] AlarmKit: wake-up alarm, answer and hang up, urgent ring from a Shortcuts automation
- [ ] Automations reminders fire as notifications at the chosen times
- [ ] Evaluate Kokoro's af_nicole voice (needs owner approval before any download)
- [ ] Mail and Messages automations into Sentinel
- [ ] Replace Simulator screenshots with real-device captures
- [ ] Instruments: launch time, memory, CPU, energy, idle use; normal-use battery measurement
- [x] Calls Simulator ↔ Mac: discovery, encryption, conversation, refusal of unpaired devices, failure handling (13 Dec 2026)
- [ ] Calls on the iPhone: CallKit, echo cancellation, barge-in, mute, Recents, request-to-call notification, Wi-Fi latency
- [ ] Weather on the phone once turned on; reminder add and complete on the phone
- [x] Telephone line core in LYRAKit, tested with a simulated carrier (13 Dec 2026)
- [x] Telephone-quality (8 kHz μ-law) recognition through a Simulator ↔ Mac call; reminder-request bug fixed
- [x] Telephone line on the Mac: TLS SIP, SRTP, audio bridge, Keychain settings, Settings screen, diagnostics (13 Dec 2026)
- [x] Proactive phone triggers (appointments, urgent reminders, daily call) and iPhone → Mac relay (built, tested logic)
- [x] Carrier TLS probed: voip.ms certificate valid but no forward secrecy; Telnyx TLS 1.3
- [x] Nicole model selected (aufklarer/Kokoro-82M-CoreML-INT8 @ 4ef656f555, 92 MB); approval request in VOICE.md
- [ ] First live call over the carrier (needs account approval); relay path on devices; Nicole integration (needs download approval)
- [ ] Health & Nutrition on the iPhone: HealthKit signing, permissions, reads, meal write/edit/delete, label and barcode scans
- [ ] Release v0.1.0 (requirements below)

## v0.1.0 release requirements
Each must be verified as written, not assumed:
1. Every screen checked on the physical iPhone and approved by the owner against the reference designs.
2. In-app voice conversation verified on the iPhone (recognition, end of speech, interrupt, follow-ups).
3. Calls iPhone ↔ Mac verified on the devices: CallKit, echo cancellation, interrupt, mute, end, Recents callback,
   network loss and recovery, request-to-call notification.
4. Onboarding and name persistence, Calendar and Reminders actions, productivity history verified on the iPhone.
5. Instruments measurements recorded on the device (launch, memory, CPU, idle, call latency), with the method.
6. All tests, audit, macOS and iOS builds and CI green; PR #5 merged only after the owner approves the appearance.
7. Device screenshots privacy-checked and approved before publication.

v0.1.0 is a prototype release. The project is **not finished** while the phone number (telephone line live with
SRTP) and the natural neural voice are outstanding; they are planned for later versions.

## Waiting for the owner
- [ ] Trust the developer certificate on the iPhone (Settings → General → VPN & Device Management)
- [ ] Phone number for LYRA: approve a provider and decide on forward secrecy (voip.ms lacks it; Telnyx has it). See COMMUNICATION.md
- [ ] Kokoro af_nicole: approve a specific conversion and phonemizer (see VOICE.md)
- [ ] Weather: approve turning Open-Meteo on
- [ ] Nutrition sources (terms checked, docs/NUTRITION_SOURCES.md): approve FDC (you create a free key), CNF API or CSV, Open Food Facts (ODbL attribution, usage form)
- [ ] Device screenshots: approve publication after privacy check
- [ ] Live model calls: 25 approved on 2026-12-04; 2 used on 2026-12-13 (call tests)
