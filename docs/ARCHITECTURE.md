# Architecture

The colour-coded diagrams for every part of the system are in [SYSTEM_DESIGN.md](SYSTEM_DESIGN.md). This page
explains the modules and pipelines in prose.

LYRA is one SwiftUI app target (iOS 26 and macOS 26) on top of a local Swift package, **LYRAKit**, which holds all
of the logic. The app shows state and passes on the user's taps. It has no rules of its own, so the UI can change
(as it did in the v2 redesign) without touching LYRAKit or its tests.

```mermaid
flowchart TB
    subgraph App["LYRA app (SwiftUI)"]
        UI["Screens"]
        VM["View models"]
        AI["App Intents"]
    end
    CC["Control Center control"]
    subgraph Kit["LYRAKit (Swift package)"]
        INT["Intelligence"]
        SEC["Security"]
        CORE["Core"]
        EXE["Execution"]
        RT["Runtime"]
        DOM["Voice, Personal,<br/>Sentinel, Alerts"]
    end
    FM[("Foundation Models")]
    UI --> VM --> INT
    AI --> INT
    CC --> AI
    INT --> SEC
    INT --> FM
    INT --> CORE --> EXE
    DOM --> INT
    RT -. limits .-> INT
```

## Modules

LYRAKit's layers are folders inside one Swift module. `ArchitectureTests.layerBoundaries` reads the source files and
fails if a lower layer reaches up (for example Core using the model, or any LYRAKit file importing a UI framework).

| Folder | Responsibility | Main types |
|---|---|---|
| `Core` | Builds and validates a plan. Knows nothing about the model. | `PlanBuilder`, `PlanValidator` (port of the original Shortcuts validator) |
| `Security` | Deterministic checks before and after the model ("Guardian") | `RequestScreen`, `LanguageGate`, `IntentSafety`, `AdversarialSuite` |
| `Intelligence` | The request pipeline, the on-device generator and conversations | `Pipeline`, `OnDeviceGenerator`, `DialogueSession`, `ReplyGuard` |
| `Execution` | The only path to an action | `ApprovedAction`, `ActionExecutor`, `LiveExecutor`, `SimulatedExecutor` (tests) |
| `Runtime` | Limits, energy and privacy rules shared by everything | `PipelineLimits`, energy policy, `RequestGate`, `CallBudget`, `EphemeralStore`, `RealModelGuard` |
| `Voice` | Speech in and out, and turn-taking | `SystemSpeaker`, `OnDeviceListener`, `SilenceEndpointer`, `VoiceConversation`, `SpeakingStyle` |
| `Personal` | Briefings, priorities, plans and the routines behind Automations | `BriefingBuilder`, `BriefingNarrator`, `Planner`, `PlanRunner`, `Automation`, `DayPhase` |
| `Sentinel` | Sorting job-search messages and deciding whether to alert | `JobRules`, `JobWordModel`, `SemanticJobIndex`, `SentinelClassifier`, `NotificationPolicy` |
| `Alerts` | LYRA Call: an alarm that opens a spoken briefing | `LYRACall`, `CallPresentation`, `AlarmScheduling` |
| `Productivity` | Activity history and every Insights calculation | `ActivityArchive`, `ActivityValidator`, `ProductivityReport` |
| `Weather` | Open-Meteo request, checked decoding and refresh rules (no networking here) | `OpenMeteo`, `WeatherPolicy`, `WeatherCondition` |
| `Ecosystem` | Typed entry points for Siri and Shortcuts, permission states | `TypedRequest`, `LocalQueries`, `PermissionState` |

The app target adds only what needs Apple's UI or system frameworks: the screens, `Design/Theme.swift` (every
colour and shared component), `AppRouter` (how Siri, Control Center and alarms move the app), `SystemPermissions`
(reads permission state and asks only when the user taps "Allow"), and `AlarmKitScheduler` (iOS only).

## On-device intelligence pipeline

Every request that could lead to an action takes the same path, whether it was typed, spoken, or came from Siri or
a Shortcut. The model only ever fills in a typed Swift struct (`@Generable`); it can't produce free text that gets
acted on.

```mermaid
flowchart TD
    A[Request] --> B{Limits OK?}
    B -->|no| X[Nothing was done]
    B -->|yes| C{Screen passes?}
    C -->|no| X
    C -->|yes| D{Gate free?}
    D -->|busy| X
    D -->|yes| E[Model call]
    E --> F{Grounded?}
    F -->|no| X
    F -->|yes| G{Valid plan?}
    G -->|no| X
    G -->|yes| H{Needs a yes?}
    H -->|yes| I[Ask the user]
    I -->|no / timeout| X
    I -->|yes| J[ApprovedAction]
    H -->|no| J
    J --> K[LiveExecutor]
```

The numbered steps below are the same checks in more detail.

1. **Energy**: a serious or critical thermal state refuses the request; Low Power Mode lowers the limits.
2. **Input bounds**: 500 characters / 2,000 bytes (200 / 800 in Low Power Mode), and no control or invisible characters.
3. **Screen** (no model): injection in English and five other languages, non-English requests, several instructions,
   forbidden actions (texting, calling, deleting, paying…), ambiguity.
4. **Gate**: one request at a time. Others get an immediate "busy" answer instead of queueing.
5. **Model**: one call with a timeout (15 s, or 8 s in Low Power Mode) and cancellation. No retries.
6. **Checks on the answer**: the intent must match the wording (a search needs search words), every search word must
   come from the user (grounding), and the plan builder applies strict character rules.
7. **Validator**: the unchanged port of the Shortcuts validator, which must reproduce 25/25 fixture verdicts.
8. **Confirmation / clarification**: state-changing actions always need a yes. A missing answer, a timeout or a
   cancellation counts as no.
9. **Execution**: only an `ApprovedAction` reaches an executor. It has no public initializer and is re-validated at
   the last moment. `LiveExecutor` reads the schedule or prepares a Safari link that opens only on a tap.

Conversation turns that aren't actions skip steps 6–9. They produce a plain-text reply that `ReplyGuard` cleans
(no markdown or links, and no claims that LYRA "opened" or "sent" anything). A reply is only shown or spoken.

## Voice interaction pipeline

```mermaid
stateDiagram-v2
    [*] --> idle
    idle --> listening: mic or Siri
    listening --> thinking: user stops
    listening --> idle: silence
    thinking --> speaking: reply ready
    speaking --> listening: follow-up
    speaking --> listening: barge-in
    speaking --> idle: done
    idle --> [*]: screen closed
```

- **Transitions:** "user stops" means 1.2 s of quiet after speech; "silence" means nothing was heard for 7 s;
  "follow-up" is hands-free mode listening again (at most 12 turns); "barge-in" is tapping the mic while LYRA
  speaks; "screen closed" also covers the app going to the background.
- **Input:** `OnDeviceListener` uses `SpeechAnalyzer` / `SpeechTranscriber` on the device. The microphone is on only
  while the voice screen is open and a turn is running. `SilenceEndpointer` is a small energy-based voice activity
  detector that ends a turn after 1.2 s of quiet following speech. It is pure code, so it is unit-tested.
- **Turn-taking:** `TurnTaking` is a pure state machine (idle → listening → thinking → speaking). `VoiceConversation`
  is an actor that runs it, so a barge-in can't race with a reply that is about to start.
- **Output:** `SystemSpeaker` wraps `AVSpeechSynthesizer`. Replies are split into sentences with Apple's tokenizer and
  spoken with a short pause after each (`SpeakingStyle`), which sounds less mechanical than one long utterance.
  `stop()` interrupts at once, and cancelling the task stops speech that hasn't started yet.
- **Shared memory:** Chat and the voice screen share one `DialogueSession`: at most 8 turns, expiring after 10
  minutes, never written to disk.
- **Leaving the app** stops the microphone and speech at once. There is no wake word and no background listening.

## Resource management

- One model request at a time, a 20-calls-per-minute budget across the app, and a timeout on every wait.
- If the device heats up during a model call, the call is cancelled.
- No background loops or timers. A source-scan test (`EnergyPrivacyTests`) fails if one is added.
- The voice orb animates only while listening or speaking, and stops when the app isn't active or Reduce Motion is on.
  The Home sky is drawn once per time of day, not animated.
- Sentinel's sentence vectors ship with the app, so the index isn't rebuilt on the phone (load time 0.006–0.09 s on the Mac).

## Rules that hold across layers

- Raw model output is never executed or forwarded as a plan.
- Text from messages, calendars, conversations or briefings is data. It can be shown or spoken, but never turned into
  an action, unless the user says it as a new request (which goes through the full path above).
- Conversations, briefing context and message content live in memory only. `AppSettings` keeps preferences (name,
  voice, speed, appearance, quiet hours) in `UserDefaults`; the activity history is one protected JSON file
  (`ActivityStore`). Nothing is synced or uploaded.
- LYRAKit has no networking (a source-scan test enforces it). The app's only request is the opt-in weather forecast.
  Tests can't reach the real model.

## Where untrusted text comes from, and what it can do

| Source | Can it cause an action? |
|---|---|
| The user's typed or spoken request | Only through the full request path |
| Typed App Intent parameters (Siri, Shortcuts) | Only through the full path (no model; still screened, built, grounded, validated, confirmed) |
| The model's answer | Never directly: it fills a typed struct that is checked against the user's own words |
| LYRA's conversational replies | Never: shown or spoken only |
| Calendar and reminder text | Never: quoted in briefings; as a plan step it can only become a screened search |
| Mail and Messages content (Sentinel) | Never: produces a label, an urgency and a privacy-safe alert |
| A follow-up such as "search for that" | Only as a search built from the user's own earlier words, through the full path |
