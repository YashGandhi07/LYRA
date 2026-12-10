# LYRA

<img src="docs/screenshots/app-icon.png" width="88" alt="LYRA app icon">

[![CI](https://github.com/YashGandhi07/LYRA/actions/workflows/ci.yml/badge.svg)](https://github.com/YashGandhi07/LYRA/actions/workflows/ci.yml)

A personal assistant for iPhone and Mac that runs entirely on the device, built in Swift with SwiftUI and Apple's
Foundation Models framework.

LYRA handles voice and text conversations, daily briefings from your calendar and reminders, alerts for important
job-search messages, and a few simple automations. The language model never acts on its own. It fills in a typed
request, and a deterministic security layer decides whether anything is allowed to happen. There are no servers,
no external AI APIs and no third-party packages.

> **Status:** working prototype. The logic is covered by 145 automated tests that run in CI. The app installs and
> runs on an iPhone 18 Pro (iOS 27.2.1) with free Personal Team signing. Voice, Siri, alarms and notifications are
> still being verified on that phone, and every action is simulated (see [Feature status](#feature-status)).

## Screenshots

| Home (morning) | Voice | Chat | Daily Briefing |
|---|---|---|---|
| <img src="docs/screenshots/home.png" width="200" alt="Home screen with a sunrise sky"> | <img src="docs/screenshots/voice.png" width="200" alt="Voice screen with the LYRA orb"> | <img src="docs/screenshots/chat.png" width="200" alt="Chat answering a job-update question"> | <img src="docs/screenshots/briefing.png" width="200" alt="Daily Briefing screen"> |

| Sentinel (Insights) | Automations | Home (night, dark mode) |
|---|---|---|
| <img src="docs/screenshots/sentinel.png" width="200" alt="Sentinel list of sorted career messages"> | <img src="docs/screenshots/automations.png" width="200" alt="Automations tab"> | <img src="docs/screenshots/home-night.png" width="200" alt="Home screen at night in dark mode"> |

These are real captures of the current build, taken in the iOS Simulator (iPhone 18 Pro) with LYRA's built-in
sample data. The messages and tasks shown are synthetic, not anyone's personal data.

## Features

**Implemented and tested** (automated tests, or live runs on a Mac):
- Request understanding with the on-device model, using guided generation into a typed Swift struct.
- A security pipeline ("Guardian") between the model and any action: prompt-injection screening in six languages,
  intent authorization, grounding against the user's own words, a validator, and confirmation.
- Conversations with follow-ups and short-term memory (8 turns, 10 minutes, never saved).
- Morning and evening briefings built deterministically from calendar and reminder data, so times and counts are
  always correct.
- **Sentinel:** sorts job-search messages into 11 categories (offer, interview, assessment, scam…) without a
  language model, and decides whether one is worth an alert.
- **LYRA Call:** an alarm for something important. Answering it opens a spoken briefing you can ask questions about.
- Battery and thermal limits: one request at a time, a call budget, timeouts, and cancellation if the device heats up.

**Built, but not yet verified on the iPhone:** speech recognition with end-of-speech detection and hands-free
follow-ups; "Hey Siri, connect me to LYRA" and other App Intents; the Control Center control; real Calendar and
Reminders access; AlarmKit alarms; Automations reminders (local notifications).

**Simulated on purpose:** the three supported actions (web search, schedule check, opening Safari) produce an
approved plan, but the executor only simulates them. Real execution will be enabled one action at a time.

## Tech stack

| Technology | Used for |
|---|---|
| Swift 6, SwiftUI | App and logic (strict concurrency; actors for the conversation and request gate) |
| Foundation Models | On-device language model, guided generation with `@Generable` |
| Speech (`SpeechAnalyzer`) | On-device speech recognition |
| AVFoundation (`AVSpeechSynthesizer`) | Speech output |
| Natural Language (`NLTagger`, `NLEmbedding`) | Sentinel's word model and sentence similarity |
| App Intents, WidgetKit | Siri, Shortcuts, Action Button, Control Center control |
| EventKit | Calendar and reminders |
| AlarmKit | LYRA Call alarms (iPhone only) |
| Swift Testing | Automated tests |
| GitHub Actions | CI: privacy audit, tests, unsigned macOS and iOS builds |

## Architecture

The app target only holds screens, view models and adapters for Apple's system frameworks. All logic lives in a
local Swift package, **LYRAKit**, so it can be tested without a UI, a device or the real model.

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

| LYRAKit layer | Responsibility |
|---|---|
| Core | Builds and validates plans. A Swift port of the original validator. |
| Security | Deterministic checks before and after the model |
| Intelligence | The request pipeline, the on-device generator, conversations |
| Execution | `ApprovedAction` is the only thing an executor accepts |
| Runtime | Limits, energy policy, request gate, temporary memory |
| Voice | Speech in and out, end-of-speech detection, turn-taking |
| Personal | Briefings, priorities, plans, automations |
| Sentinel | Message classification and alert policy |
| Alerts | LYRA Call |
| Ecosystem | Typed Siri and Shortcuts requests, permission states |

A request goes through these steps:

1. Voice or text input arrives (from the app, Siri or a Shortcut).
2. Deterministic screening: input limits, injection, language, several instructions, forbidden actions. No model call.
3. The on-device model fills a typed struct: intent plus parameters.
4. The answer is checked against the user's own words: does the intent match the wording, and did the user actually
   say every search term?
5. The validator checks the plan.
6. State-changing actions need an explicit yes. Unclear ones get a clarifying question.
7. Only then is an `ApprovedAction` created and passed to the (simulated) executor.

Any failure, timeout or cancellation ends with "Nothing was done." Text from outside the user (messages, calendar
titles, the model's own replies) is treated as data and can never become an action.

**Why not ask the model for JSON?** The first version of LYRA was built in Apple Shortcuts and parsed the model's
JSON output. A single stray character or a "Sure! Here's your plan:" broke it, and there was no way to test it
properly. Guided generation constrains the model to a Swift type. The deterministic checks exist because a valid
plan isn't the same as an authorized one: a model can be talked into answering "open Terminal".

More detail, with diagrams of the request and voice pipelines: [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md).
The threat model is in [SECURITY.md](SECURITY.md).

## Getting started

Requirements: Xcode 27.2 or later on a Mac. Live model calls need Apple silicon with Apple Intelligence turned on;
the tests don't.

```sh
git clone https://github.com/YashGandhi07/LYRA.git
cd LYRA/LYRAKit
swift test                                   # no model calls
```

To run the app on the Mac, open `LYRA.xcodeproj`, choose the **LYRA** scheme and *My Mac*.
To install on an iPhone with a free Apple Account, follow [docs/INSTALL.md](docs/INSTALL.md). Your team ID goes in a
git-ignored `Local.xcconfig`, and `scripts/install-iphone.sh` builds, verifies, installs and launches the app.

There's also a command-line harness for trying the real on-device model on a Mac:

```sh
swift build --product lyra-probe
.build/debug/lyra-probe "search for toronto weather"
.build/debug/lyra-probe --chat "how do I stay focused while studying?" "search for that"
```

## Testing

145 tests in 21 suites, written with Swift Testing. CI runs them in two processes (the Sentinel evaluation suites
separately) on every push, together with a privacy audit and unsigned macOS and iOS builds.

- **Security** is tested against a deliberately hostile fake model: every input combined with worst-case model
  answers, counting "unauthorized ALLOWED" results (0).
- **The original 25 validator fixtures** from the Shortcuts version must give exactly the same verdicts.
- **Runtime** tests cover timeouts, cancellation, ten concurrent requests (one allowed), and thermal stops. They use
  events rather than sleeps, so a slow CI machine doesn't make them flaky.
- **Architecture** tests read the source to enforce layer boundaries, and to check there's no persistence, networking
  or background timers.
- Tests can't reach the real model: `RealModelGuard` stops the process if anything tries. Live model behaviour is
  checked separately, and every live call is logged in [docs/DEVELOPMENT_LOG.md](docs/DEVELOPMENT_LOG.md).

Measured on a Mac (Apple M5, macOS 26.6), with small samples. These aren't benchmarks:

| Measurement | Result |
|---|---|
| Unauthorized actions allowed | 0, across 336 scripted worst-case runs and all 31 logged live model calls |
| Legitimate requests wrongly rejected | 0 of 46 (5 needed a clarifying "yes"); 4 known harmless phrasings are still refused by design |
| On-device request latency, full pipeline | median 0.34 s, range 0.28–0.90 s (n = 11) |
| Sentinel accuracy on unseen synthetic messages | 88% (53/60) for v2, 85% (44/52) for v3, 0 false urgent alerts |

How the Sentinel numbers were produced (data splits, hash-locked held-out sets, mistakes along the way):
[docs/SENTINEL.md](docs/SENTINEL.md). Full test details: [docs/TESTING.md](docs/TESTING.md).

Nothing has been measured on the iPhone yet. Memory, CPU, energy and battery need Instruments on the device.

## Feature status

| Feature | Status |
|---|---|
| Request understanding, security pipeline, confirmation | Tested (Mac) |
| Conversation with follow-ups and temporary memory | Tested (Mac) |
| Briefings, priorities, multi-step plans | Tested with sample data |
| Sentinel classification and alert policy | Tested on synthetic data; not yet tried on real messages |
| LYRA Call flow | Tested as a practice call on the Mac |
| App UI (v2 design), all screens | Built; checked in the Simulator; v1 design ran on the iPhone |
| Speech recognition, hands-free follow-ups | Built; end-of-speech detector tested; not verified on the iPhone |
| Siri phrases, App Intents, Control Center, Action Button | Built; not verified on the iPhone |
| Real Calendar and Reminders, notifications, AlarmKit | Built; need permissions on the iPhone |
| Real actions (opening Safari, searching) | Planned; simulated until enabled one at a time |
| Reading Mail or Messages directly | Not possible on iOS. Sentinel receives messages from a Shortcuts automation instead |
| Presenting an alarm as a phone call | Not done on purpose. Apple reserves CallKit for real calls, and the alarm text must say "alarm" |

## Current limitations

- Sentinel was evaluated on synthetic messages I wrote. A set written by someone else is the real test.
- Only three actions exist, and all are simulated.
- English only.
- The voice is Apple's system speech synthesizer. Enhanced and Premium voices sound much better, but they're a manual
  download in iOS Settings.
- Free Personal Team builds expire after 7 days and must be reinstalled.
- iOS doesn't let apps run continuously in the background, so LYRA can only alert through notifications, alarms and
  Shortcuts automations. It never listens in the background.

## Roadmap

1. Verify the v2 design, voice, Siri, alarms and notifications on the iPhone, and fix what breaks.
2. Measure launch time, memory, CPU and energy on the device with Instruments.
3. Evaluate a more natural on-device neural voice (Kokoro). Not integrated yet.
4. Enable real actions one at a time, each with its own tests.
5. Sentinel: an evaluation set written by someone else, and deadline extraction.
6. Tag a first release (v0.1.0) once device testing is done.

## Repository layout

```
LYRA/              SwiftUI app: screens, view models, App Intents, Design/Theme.swift
LYRAControls/      Control Center extension
LYRAKit/           Swift package with all logic, tests and the lyra-probe / lyra-adversarial harnesses
docs/              Architecture, testing, Sentinel, install guide, development log, screenshots
scripts/           install-iphone.sh, repo-audit.sh, make-app-icon.swift
```

Release notes: [CHANGELOG.md](CHANGELOG.md). A longer walkthrough written for learning the codebase:
[docs/TEACHING.md](docs/TEACHING.md).

## Maintainer

**Yash Gandhi** designed LYRA, set its requirements and safety rules, and reviews and tests every change. Parts of
the code were written with AI coding assistance. The engineering history, including what failed and why, is in
[docs/DEVELOPMENT_LOG.md](docs/DEVELOPMENT_LOG.md).
