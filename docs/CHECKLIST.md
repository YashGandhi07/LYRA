# Development checklist

This list lets work resume accurately after an interruption. Each item is marked done only when it has been verified
as described. "Sim" means the iOS Simulator on the Mac, which is not proof that something works on the iPhone.

## Done
- [x] Core, Guardian, Dialogue, Personal, Sentinel v2/v3, LYRA Call logic (tested; see docs/TESTING.md)
- [x] Public repository, CI (audit, tests in two processes, unsigned macOS and iOS builds)
- [x] Barge-in race fixed; timing tests made event-based
- [x] Sentinel sentence vectors shipped with the app (bit-identical, revision-checked)
- [x] End-of-speech detection and hands-free follow-ups (detector tested; microphone path not device-tested)
- [x] Five-tab SwiftUI app, onboarding, voice screen, settings, voice picker (built; checked in Sim)
- [x] Siri: StartLYRAConversationIntent and phrases; briefing and updates intents; Control Center control (built)
- [x] Urgent career-news ringing policy (tested); AlarmKit one-off alarm (built)
- [x] App icon, launch screen, accent colour
- [x] Approved design implemented on every screen; new sparkle icon (compared in Sim, not on the device)
- [x] Owner approved 25 more live model calls (2026-12-04); none used yet

## Waiting for the owner
- [ ] Approval to install on the iPhone; Xcode sign-in and Personal Team signing (owner does these steps)
- [ ] Microphone, speech, calendar, reminders, notifications and alarm permissions on the phone
- [ ] More live model calls (2 of 15 left) for on-device conversation and Sentinel testing
- [ ] Listening to the voices and choosing one

## Next (on the iPhone, after approval)
- [ ] Siri phrases, Action Button, Control Center
- [ ] Voice conversation: recognition, end-of-speech tuning, barge-in, hands-free follow-ups
- [ ] AlarmKit: wake-up alarm, answer and dismiss, urgent ring from a Shortcuts automation
- [ ] Mail and Messages automations into Sentinel
- [ ] Real screenshots and a screen recording (labelled as real-device captures)
- [ ] Instruments: launch time, memory, CPU, energy, idle use; normal-use battery measurement
- [ ] Fix device issues, re-test, release v0.1.0, resume bullets, TEACHING A–Z update
