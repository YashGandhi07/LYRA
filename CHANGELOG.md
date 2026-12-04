# Changelog

Versions follow semantic versioning. Until 1.0.0, minor versions can change behaviour.
There is no tagged release yet: the first release will be made after the app has been verified on a physical iPhone.

## [Unreleased]: 0.1.0 (prototype, Mac-verified)
### Added
- **Core:** on-device request understanding with Foundation Models guided generation; deterministic plan builder;
  Swift port of the original Shortcuts validator (25/25 fixtures).
- **Guardian:** deterministic screen (injection in 6 languages, language gate, multiple instructions, forbidden
  actions, ambiguity), positive intent authorization, grounding, mandatory confirmation, clarification, and an
  authorization-only execution layer (simulated).
- **Runtime:** thermal and Low Power Mode policy, mid-call thermal cancellation, one-at-a-time gate, timeouts,
  20 calls/minute budget, temporary memory.
- **Dialogue:** conversation with follow-ups, reply guard, female voice selection, speech output, push-to-talk
  speech recognition, turn-taking with barge-in.
- **Personal intelligence:** briefings, prioritization, free-time planning, multi-step plans, briefing schedules.
- **Sentinel:** job-message rules plus guided on-device label, urgency, duplicate filter, alert policy, Shortcuts
  automation intent.
- **LYRA Call:** alarm-based briefing flow with AlarmKit adapter, answer/follow-up/hang-up, honest wording.
- **Apple integration:** App Intents and App Shortcuts, Control Center control extension.
- CI on GitHub Actions; repository privacy audit.

### Known issues
- Not yet tested on a physical iPhone.
- Sentinel held-out accuracy is 2/8.
