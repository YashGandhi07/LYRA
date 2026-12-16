# Development checklist

## Checkpoint (resume here)
Current state, 16 Dec 2026 (latest commit 5ad4d12; CI green on 350e63c). Rewritten to remove superseded entries.
- **Tests:** 377 (331 general + 13 runtime + 32 Sentinel + 1 expensive crypto); iOS/macOS builds, Release hook check
  (16 hooks absent), audit clean. Health-question sealed set: 190/193 (spent).
- **iPhone:** LYRA runs (certificate trusted 16 Dec). Root cause of the earlier refusal: the Control Center
  extension was refreshed without being re-signed; install-iphone.sh now checks every bundle. Free-account profile
  expires **23 Dec 20:57 UTC** (System Health warns; reinstall with scripts/install-iphone.sh).
- **Measured on the iPhone (Debug):** launch to first frame 146–149 ms; idle 0.0 % CPU, 50 MB; with Nicole loaded
  67 MB, thermal Nominal. Not measured: energy over normal use, long conversations, calls.
- **Nicole:** integrated in conversations, briefing, LYRA calls and phone line; runs on the iPhone (CPU + Neural
  Engine only, after the GPU path aborted the app); RTF 0.129. Pronunciation from dictionaries, endings (84.1 %
  held-out), custom names; whole-reply Apple fallback; streaming playback. Bundled Kokoro G2P (PER 44 %) and g2p_en
  (PER 17.7 %, pass mark 10 %) both rejected. Pending on device: first-audio time with streaming, interruption.
- **Health & Nutrition:** HealthKit entitlement signed by the free team; food databases built (CNF on device, USDA
  with own key, Open Food Facts barcodes), off until turned on; 27 South Asian search aliases. Live CNF/OFF/Open-Meteo
  responses verified against the parsers. Pending: owner taps through HealthKit, search, log/edit/delete on device.
- **Waiting (cost or accounts):** Telnyx number, Apple Developer Program (Wallet pass, Sign in with Apple, PushKit,
  1-year signing), Supabase account for email sign-in, USDA key.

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
- [x] Kokoro af_nicole downloaded (approved), integrated, running on the iPhone (16 Dec 2026)
- [ ] Mail and Messages automations into Sentinel
- [ ] Replace Simulator screenshots with real-device captures
- [ ] Instruments: launch, idle CPU/memory and Nicole done on the iPhone (16 Dec); energy over normal use and calls still to do
- [x] Calls Simulator ↔ Mac: discovery, encryption, conversation, refusal of unpaired devices, failure handling (13 Dec 2026)
- [ ] Calls on the iPhone: CallKit, echo cancellation, barge-in, mute, Recents, request-to-call notification, Wi-Fi latency
- [ ] Weather on the phone once turned on; reminder add and complete on the phone
- [x] Telephone line core in LYRAKit, tested with a simulated carrier (13 Dec 2026)
- [x] Telephone-quality (8 kHz μ-law) recognition through a Simulator ↔ Mac call; reminder-request bug fixed
- [x] Telephone line on the Mac: TLS SIP, SRTP, audio bridge, Keychain settings, Settings screen, diagnostics (13 Dec 2026)
- [x] Proactive phone triggers (appointments, urgent reminders, daily call) and iPhone → Mac relay (built, tested logic)
- [x] Carrier TLS probed: voip.ms certificate valid but no forward secrecy; Telnyx TLS 1.3
- [x] Nicole model selected (aufklarer/Kokoro-82M-CoreML-INT8 @ 4ef656f555, 92 MB); approval request in VOICE.md
- [ ] First live call over the carrier (needs account approval); relay path on devices (Nicole is wired into calls)
- [ ] Health & Nutrition on the iPhone: permissions, reads, meal write/edit/delete, label and barcode scans (signing done 16 Dec)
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
- [x] Trust the developer certificate on the iPhone (done 16 Dec 2026)
- [ ] Phone number: Telnyx chosen (forward secrecy required); account, funds and number need separate paid approval
- [x] Kokoro af_nicole approved and downloaded; g2p_en evaluated with the one approved extra download (rejected)
- [x] Weather approved (optional activation); live response verified 16 Dec
- [x] Nutrition sources approved 16 Dec; built. Still needed: your free USDA key, entered on the phone
- [ ] Device screenshots: approve publication after privacy check
- [ ] Live model calls: 25 approved on 2026-12-04; 2 used on 2026-12-13 (call tests)
