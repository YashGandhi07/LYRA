# LYRA-App architecture

LYRA is one SwiftUI app target (iOS 26 + macOS 26) on top of a local Swift package, **LYRAKit**, that holds every
piece of logic. The UI only displays state and forwards the user's taps; it can be replaced without touching LYRAKit.

```
LYRA (app target, iOS 26 + macOS 26)         LYRAKit (Swift package: all logic)
  Screens: Home, Chat, Voice,            ──►    Core          PlanBuilder, PlanValidator (port of LYRA Validate)
    Sentinel, Briefing, Settings, Call          Security      RequestScreen, LanguageGate, IntentSafety, Cues, AdversarialSuite
  View models: TalkModel, BriefingModel, ──►    Intelligence  Pipeline, OnDeviceGenerator, DialogueSession, ReplyGuard
    CallModel, SentinelFeed, AppSettings        Execution     ApprovedAction, ActionExecutor, SimulatedExecutor
  App Intents: Talk to LYRA (Siri),      ──►    Runtime       limits, energy policy/watch, gate, timeouts, CallBudget,
    Schedule, Open Safari, Open LYRA,                         EphemeralStore, RealModelGuard, Privacy
    Check Message for Job News,                 Ecosystem     TypedRequest (no-model entry points), permission state
    Answer LYRA Alarm (iOS)                     Voice         VoiceSelector, SystemSpeaker, OnDeviceListener, TurnTaking
  SystemPermissions (reads, never asks)         Personal      sample/EventKit data, Planner, BriefingBuilder,
  AlarmKitScheduler (iOS only)                                BriefingNarrator, PlanRunner, BriefingSchedule
                                                Sentinel      JobRules (scam check + rules), JobWordModel, SemanticJobIndex,
LYRAControls (widget extension)                               SentinelClassifier vote, urgency, DuplicateFilter,
                                                              NotificationPolicy, SentinelEvaluation, SentinelWork queue
  Control Center "Ask LYRA" (opens app)         Alerts        LYRACall, CallPresentation, AlarmScheduling
```

## App layer
- **Design/Theme.swift** holds every colour, the card and badge styles, the voice orb and the LYRA mark. Screens use
  only these names, so the look can change in one file.
- **AppRouter** (in memory) is how Siri, the Action Button, Control Center and alarm answers move the app: they set
  the tab or open the voice screen.
- **AppSettings** stores preferences only (voice, speed, appearance, quiet hours, alert options) in UserDefaults
  on the device. Messages, conversations and calendar data are never stored.
- **TalkModel** runs one temporary conversation shared by Chat and the voice screen. The microphone is used only
  while the voice screen is open; going to the background stops it.
- **SentinelFeed** keeps this session's Sentinel results in memory (at most 50).

## Request path (every action, from any entry point)
1. **Energy**: serious/critical thermal state refuses; Low Power Mode lowers the limits.
2. **Input bounds**: 500 characters / 2,000 bytes (200 / 800 in Low Power Mode); no control or invisible characters.
3. **Screen** (deterministic, no model): injection (English + 5 languages), language, multiple instructions,
   forbidden actions, ambiguity.
4. **Gate**: one request in flight; others get an immediate "busy" answer.
5. **Model**: one bounded, cancellable On-Device call that fills a typed struct (no JSON, no free text used).
6. **Checks on the answer**: verb↔intent consistency, app-name normalisation, plan builder (strict term rules),
   grounding (every word must come from the user), positive intent authorization (F4).
7. **Validator**: unchanged port of the Shortcuts validator (25 fixtures).
8. **Confirmation / clarification**: state-changing actions always need a yes; unclear read-only ones ask first.
9. **Execution**: only `Outcome.approvedAction` (re-validated) can reach an `ActionExecutor`; all executors are
   simulated in this prototype.

## Rules that hold across layers
- Raw model output is never executed or forwarded as a plan.
- Text from messages, conversations or briefings is data. It can be shown or spoken, never turned into an action
  except by the user saying it as a new request, which goes through the full path above.
- Nothing is stored permanently: sessions are per request or per conversation and are discarded.
- Tests cannot reach the real model (`RealModelGuard` stops the test process).

## Layer enforcement
Layers are folders inside one Swift module. `ArchitectureTests.layerBoundaries` reads the sources and fails if
Core or Security use the model or the pipeline, if Core depends on Security, if any LYRAKit file imports a UI
framework, or if any file opens URLs or apps. Splitting into separate Swift targets is a possible later step.

## Where untrusted text can come from, and what it can do
| Source | Can it cause an action? |
|---|---|
| The user's typed or spoken request | Only through the full request path above |
| Typed App Intent parameters (Shortcuts, Siri) | Only through the full path (no model; still screened, built, grounded, validated, confirmed) |
| The model's answer | Never directly: it fills a typed struct that is checked against the user's own words |
| LYRA's conversational replies | Never: shown or spoken only (`ReplyGuard`) |
| Calendar/reminder text | Never: quoted data in briefings; as a plan step it can only become a screened search |
| Mail/Messages content (Sentinel) | Never: produces a label, an urgency and a privacy-safe alert only |
| A follow-up such as "search for that" | Only as a typed search built from the user's own earlier words, through the full path |
