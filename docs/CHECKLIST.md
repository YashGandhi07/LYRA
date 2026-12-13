# Development checklist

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
- [ ] Release v0.1.0

## Waiting for the owner
- [ ] Trust the developer certificate on the iPhone (Settings → General → VPN & Device Management)
- [ ] Phone number for LYRA (SIP carrier, about $1/month plus per minute) or paid Developer Program for PushKit
- [ ] Live model calls: 25 more approved on 2026-12-04, none used yet
