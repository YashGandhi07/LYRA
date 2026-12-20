# LYRA

<img src="docs/screenshots/app-icon.png" width="96" alt="LYRA app icon: an iridescent sphere on graphite">

A native personal AI assistant for iOS and macOS, built with SwiftUI and Apple Foundation Models. It focuses on
on-device intelligence, voice interaction, personal automation and productivity insights.

[![CI](https://github.com/YashGandhi07/LYRA/actions/workflows/ci.yml/badge.svg)](https://github.com/YashGandhi07/LYRA/actions/workflows/ci.yml)

## Contents

1. [Overview](#overview)
2. [Screenshots](#screenshots)
3. [Features and implementation status](#features-and-implementation-status)
4. [Technology stack](#technology-stack)
5. [System design](#system-design)
6. [High-level architecture](#high-level-architecture)
7. [Core components](#core-components)
8. [Request processing pipeline](#request-processing-pipeline)
9. [Voice architecture](#voice-architecture)
10. [Productivity tracking](#productivity-tracking)
    - [Health and nutrition](#health-and-nutrition)
11. [Automation architecture](#automation-architecture)
12. [Local data persistence](#local-data-persistence)
13. [Privacy and security](#privacy-and-security)
14. [Communication architecture](#communication-architecture)
15. [Account, membership and Apple Wallet](#account-membership-and-apple-wallet)
16. [Performance and resource management](#performance-and-resource-management)
17. [Getting started](#getting-started)
18. [Testing and continuous integration](#testing-and-continuous-integration)
19. [Current limitations](#current-limitations)
20. [Roadmap](#roadmap)
21. [Maintainer](#maintainer)

## Overview

LYRA is a day-to-day assistant for iPhone and Mac. You can talk to it or type to it. It plans your day from your
calendar and reminders, reads you a morning briefing, and runs focus and study sessions. It keeps an honest record
of where your time went, and handles a small set of real actions after checking them first. Career updates are one
module among several, not the centre of the app.

The language model is Apple's on-device Foundation Models. The model never acts on its own: it fills in a typed
Swift request, and a deterministic security layer decides whether anything may happen. Conversations, analysis and
speech all run on the device. The only internet request in the app is an optional weather forecast, which is off
until you turn it on. Calls to LYRA stay on your home network. LYRA uses no servers, no external AI APIs and no third-party packages.

> **Status:** working prototype, version 0.1. All logic is covered by 377 automated tests in CI. The app has been
> installed and run on an iPhone 18 Pro with free Personal Team signing. Device verification of the current
> design, voice and Siri is still in progress (see [Features and implementation status](#features-and-implementation-status)).

## Screenshots

| Home | Assistant | Daily Briefing |
|---|---|---|
| <img src="docs/screenshots/home.png" width="230" alt="Home: planet sky, greeting, Calendar, Reminders, Messages and Updates tiles"> | <img src="docs/screenshots/assistant.png" width="230" alt="Assistant answering a schedule question with a schedule card"> | <img src="docs/screenshots/briefing.png" width="230" alt="Daily Briefing with a landscape header and a play button"> |

| Automations | Insights | Voice | You |
|---|---|---|---|
| <img src="docs/screenshots/automations.png" width="170" alt="Automations: focus session and routine toggles"> | <img src="docs/screenshots/insights.png" width="170" alt="Insights: productivity score, bar chart, task ring and time totals"> | <img src="docs/screenshots/voice.png" width="170" alt="Voice screen with the iridescent orb"> | <img src="docs/screenshots/you.png" width="170" alt="You: voices, response style, speaking speed"> |

**These are iOS Simulator captures (iPhone 18 Pro) of the current build.** They use LYRA's built-in sample day,
and Insights uses a debug-only synthetic history. Both are labelled *Sample data* in the app. No personal data is
shown. Screenshots from the physical iPhone will replace them once the design has been approved on the device.

## Features and implementation status

Each feature has one of four statuses:
- **Verified on iPhone:** run on the physical device.
- **Tested:** automated tests, or live runs on a Mac.
- **Built:** compiles and works in the Simulator, but not yet confirmed on the device.
- **Planned / not possible:** not built yet, or not something iOS allows apps to do.

| Area | Feature | Status |
|---|---|---|
| Assistant | Natural conversation with follow-ups and 8-turn temporary memory | Tested (Mac, live model) |
| | General questions, planning, study help, with today's date as context | Built |
| | Response cards (schedule, tasks) and suggested follow-ups | Built |
| | Schedule questions answered without the model, from the calendar | Tested |
| Actions | Read today's schedule (EventKit) | Tested; real data needs Calendar access |
| | Web search, and "open Safari": a checked link opened by your tap, or by Siri after its confirmation | Tested; built in the app |
| | Add a reminder, mark one done (with undo) | Built; needs Reminders access |
| | Texting, calling, payments, deleting, arbitrary apps | Refused by design |
| Briefing | Greeting, date, schedule, priorities, reminders, important update, spoken briefing | Tested with sample data |
| | Weather, sunrise, sunset, hourly forecast (Open-Meteo, opt-in) | Built; off by default |
| | Commute times | Planned: needs a maps service |
| Insights | Today / 7D / 30D / 90D, score, task completion, focus, study, deep work, goals, comparisons | Tested |
| | Bar, donut and ring charts (Swift Charts) | Built |
| | Measured, recorded and scheduled time kept apart | Tested |
| Health & Nutrition | Meal log (breakfast to drinks), saved foods, favourites, goals you set, Today / 7D / 30D / 90D | Tested (logic); built (screens) |
| | Typed or dictated meals ("two rotis, dal and rice") split into foods, with the missing amounts asked for | Tested |
| | Nutrition Facts label scan (Canadian bilingual and US) and barcode scan, on the device | Reader tested; camera path needs the iPhone |
| | Apple Health: steps, energy burned, workouts, sleep, weight; meals written once, never double-counted | Built; needs the HealthKit capability and the iPhone |
| | Health questions to the assistant, answered from your own data without the model; briefing line; Insights card; meal, water and activity reminders | Tested (logic); built (app) |
| | Food suggestions from a meal photo (on-device Vision), amounts always asked | Built; not yet tried on real photos |
| | Food database search (USDA FoodData Central, Canadian Nutrient File), online barcode lookup (Open Food Facts) | Tested offline; network off until approved |
| Automations | Morning briefing, smart reminders, follow-ups, study routine, plan tomorrow (local notifications) | Built |
| | Focus and study sessions saved to Insights, including ones that finish while LYRA is closed | Built |
| | Custom routines (up to 10) | Tested |
| | Job alerts from Mail or Messages | Built; uses a Shortcuts personal automation |
| | Travel updates | Planned: shown with no switch |
| Apple integration | Siri, hands-free, spoken answers without opening the app: "Ask LYRA what I have planned tomorrow", briefing, food and steps today, add a reminder (Lock Screen, after confirmation), Ask LYRA anything (on-device model) | Answer paths verified on iPhone (diagnostic); spoken Siri phrases need your test |
| | Personal answers need the iPhone unlocked (Siri asks for Face ID) | Built (App Intents authentication policy) |
| | App Shortcuts, Action Button | Built |
| | Control Center control | Built |
| | Wake-up alarm and urgent alerts (AlarmKit) | Built |
| Voice | On-device speech recognition (SpeechAnalyzer), end-of-speech detection, barge-in, hands-free follow-ups | Speech model install verified on iPhone; live conversation needs your test |
| | Apple's English speech model installed through AssetInventory on first use (free, once), then offline | Verified on iPhone ("installed") |
| | Best installed Apple voice, previews, speed, speaking style | Built |
| | Nicole, on-device neural voice (Kokoro, af_nicole, Core ML); Apple voice as fallback | Verified on iPhone (loads, renders); prepared only when voice is about to be used |
| Calls | Call LYRA from the iPhone (CallKit) to LYRA on your Mac: encrypted two-way voice on the home network | Verified Simulator ↔ Mac (conversation, 1.4–2.0 s reply latency, refusal of unpaired devices); not yet on the iPhone |
| | LYRA asks you to call (notification with Call LYRA), with quiet hours, limits and instant opt-out | Built; policy tested; needs the iPhone |
| | LYRA ringing your iPhone | Blocked: needs PushKit (paid Apple Developer Program) |
| | A real phone number for LYRA | Researched; needs a carrier account and approval |
| Personalisation | Name from onboarding or the account profile, kept across launches and updates, synced to the account, greeting by local time | Built; on iPhone after your registration |
| | Looks (Executive, Editorial, Midnight, Forest), home background and layout | Built (Simulator) |
| Account | Email-first registration and sign-in with emailed codes, password sign-in and recovery, two-factor (TOTP and recovery codes), devices and sessions, export, deletion | Server tested (25 tests); real email verified (Gmail); app flow needs your test |
| LYRA Cloud | Owner dashboard (role + TOTP), account suspension, security events, append-only audit, operational settings; end-to-end encrypted vault; encrypted backups with recovery drill | Tested (75 server tests); drill passed on the development database |
| LYRA Pay | Contactless payments through Apple's NFC & SE Platform: frontend, interfaces, requirements | Prepared, not active: needs Apple's entitlement, a licensed partner and network tokens |
| Wallet | Personal cardholder: credit/debit profiles (last four only), student, membership, loyalty, gift and custom cards; encrypted; Face ID for details; imported holder photos | Verified on iPhone (self-test, rendering) |
| Not possible | Reading Mail or Messages directly; Screen Time data; presenting an alarm as a phone call | Not allowed by iOS, or not done on purpose |

The full audit, with what each feature does and how it was checked, is in [docs/FEATURES.md](docs/FEATURES.md).
Measured accuracy (and what has not been measured yet) is in [docs/ACCURACY.md](docs/ACCURACY.md).

## Technology stack

| Technology | Used for |
|---|---|
| Swift 6, SwiftUI | App and logic, strict concurrency; actors for the conversation and the request gate |
| Foundation Models | On-device language model; guided generation into `@Generable` Swift types |
| Speech (`SpeechAnalyzer`) | On-device speech recognition |
| AVFoundation | Speech output (`AVSpeechSynthesizer`) and the microphone |
| Natural Language | Sentinel's word model and sentence similarity |
| EventKit | Calendar and reminders: reading, adding and completing reminders |
| Swift Charts | Insights charts |
| App Intents, WidgetKit | Siri, Shortcuts, Action Button, Control Center |
| AlarmKit, UserNotifications | Alarms, urgent alerts, routine reminders |
| Core Location, URLSession | Opt-in weather only: one approximate location, one HTTPS request |
| Swift Testing, GitHub Actions | Tests and CI |

## System design

Twenty-one colour-coded diagrams cover the system from the top down. The main architecture is below; the rest are in
[docs/SYSTEM_DESIGN.md](docs/SYSTEM_DESIGN.md):

1. High-level system architecture (below)
2. [Low-level component architecture](docs/SYSTEM_DESIGN.md#2-low-level-component-architecture)
3. [Request processing pipeline](docs/SYSTEM_DESIGN.md#3-request-processing-pipeline)
4. [Voice processing architecture](docs/SYSTEM_DESIGN.md#4-voice-processing-architecture)
5. [Productivity analytics architecture](docs/SYSTEM_DESIGN.md#5-productivity-analytics-architecture)
6. [Automation architecture](docs/SYSTEM_DESIGN.md#6-automation-architecture)
7. [Security and trust boundaries](docs/SYSTEM_DESIGN.md#7-security-and-trust-boundaries)
8. [Conversation state machine](docs/SYSTEM_DESIGN.md#8-conversation-state-machine)
9. [Data model and entity relationships](docs/SYSTEM_DESIGN.md#9-data-model-and-entity-relationships)
10. [Runtime and resource management](docs/SYSTEM_DESIGN.md#10-runtime-and-resource-management)
11. [Deployment and CI/CD](docs/SYSTEM_DESIGN.md#11-deployment-and-cicd)
12. [Calling architecture and trust boundaries](docs/COMMUNICATION.md#diagram-12-calling-architecture-and-trust-boundaries)
13. [Outgoing call](docs/COMMUNICATION.md#diagram-13-outgoing-call-you-call-lyra)
14. [Incoming: LYRA reaches out](docs/COMMUNICATION.md#diagram-14-incoming-lyra-reaches-out)
15. [Audio processing](docs/COMMUNICATION.md#diagram-15-audio-processing)
16. [Authentication and pairing](docs/COMMUNICATION.md#diagram-16-authentication-and-pairing)
17. [Call lifecycle](docs/COMMUNICATION.md#diagram-17-call-lifecycle)
18. [Proactive calling policy](docs/COMMUNICATION.md#diagram-18-proactive-calling-policy)
19. [Telephone line architecture](docs/COMMUNICATION.md#diagram-19-telephone-line-architecture-built-carrier-connection-not-live)
20. [You call LYRA's number](docs/COMMUNICATION.md#diagram-20-you-call-lyras-number-built-carrier-not-live)
21. [LYRA calls you](docs/COMMUNICATION.md#diagram-21-lyra-calls-you-built-carrier-not-live)

The colours mean the same thing in every diagram:

| Colour | Meaning |
|---|---|
| Blue | Presentation and Apple platform integrations |
| Purple | Intelligence and language processing |
| Amber | Security and authorization |
| Teal | Application services |
| Rose | Storage and persistence |
| Slate | Runtime and infrastructure |
| Green | Successful execution |
| Red | Rejected requests and errors |

A dashed box means *planned*.

## System overview

Colours: blue, the app on the device; green, on-device intelligence; red, the Secure Element (LYRA Pay, future);
purple, LYRA Cloud; amber, owner administration; grey, external services.

```mermaid
flowchart LR
    classDef app fill:#1f3a5f,stroke:#7fa7d9,color:#fff
    classDef ai fill:#1f4d3a,stroke:#7fc9a0,color:#fff
    classDef se fill:#5c1f1f,stroke:#e08a8a,color:#fff
    classDef server fill:#3d2a5c,stroke:#b394e6,color:#fff
    classDef admin fill:#5c4416,stroke:#e0b45c,color:#fff
    classDef ext fill:#3a3a3a,stroke:#9a9a9a,color:#fff

    subgraph Device["iPhone / Mac"]
        UI["SwiftUI app<br/>Home · Assistant · Automations · Insights · You"]:::app
        WAL["Cardholder<br/>AES-GCM vault · Face ID"]:::app
        PAY["LYRA Pay frontend<br/>inactive platform interface"]:::app
        SIRI["App Intents<br/>Siri · Shortcuts"]:::app
        KIT["LYRAKit pipeline<br/>checks · validator"]:::ai
        FM["Foundation Models<br/>on-device LLM"]:::ai
        VOICE["SpeechAnalyzer · Nicole (Core ML)"]:::ai
        SE["Secure Element<br/>(future, Apple-approved applet)"]:::se
    end
    subgraph Cloud["LYRA Cloud"]
        API["FastAPI<br/>auth · account · vault · admin"]:::server
        PG[("PostgreSQL<br/>forced RLS per customer")]:::server
        BK[("AES-256-GCM backups")]:::server
    end
    DASH["Owner dashboard<br/>role + TOTP"]:::admin
    MAIL["Resend<br/>transactional email"]:::ext
    ISS["Issuer · network tokens · Apple<br/>(LYRA Pay, future)"]:::ext

    SIRI --> KIT --> FM
    UI --> KIT
    UI --> VOICE
    UI --> WAL
    UI --> PAY -.-> SE
    UI -- "TLS · tokens" --> API --> PG --> BK
    DASH -- "TLS · admin + MFA" --> API
    API --> MAIL
    ISS -. "tokens straight to the SE" .-> SE
```

### Data flow: what leaves the device

```mermaid
flowchart TB
    classDef local fill:#1f4d3a,stroke:#7fc9a0,color:#fff
    classDef e2e fill:#1f3a5f,stroke:#7fa7d9,color:#fff
    classDef server fill:#3d2a5c,stroke:#b394e6,color:#fff
    classDef never fill:#5c1f1f,stroke:#e08a8a,color:#fff

    A["Wallet cards · health · nutrition · conversations · calendar · voice"]:::local
    B["Items the customer chooses to sync"]:::e2e
    C["Email · name · settings · signed-in devices · security events"]:::server
    D["Card numbers · CVVs · PINs · banking passwords"]:::never

    A -->|stays on the device| A1["Device only"]:::local
    B -->|encrypted on the device first| B1["LYRA Cloud stores ciphertext<br/>no admin access"]:::e2e
    C -->|TLS| C1["LYRA Cloud, row-level security<br/>admin sees metadata only"]:::server
    D -->|never accepted| D1["Not stored anywhere in LYRA"]:::never
```

Security: [docs/THREAT_MODEL.md](docs/THREAT_MODEL.md) · operations and recovery: [docs/ADMIN.md](docs/ADMIN.md) ·
account server: [docs/BACKEND.md](docs/BACKEND.md) · payments: [docs/LYRA_PAY.md](docs/LYRA_PAY.md).

## High-level architecture

```mermaid
flowchart LR
    subgraph Entry["Entry points"]
        UI["SwiftUI screens<br/>Home · Assistant · Automations<br/>Insights · You"]
        SIRI["Siri and Shortcuts<br/>App Intents"]
        CC["Control Center control"]
        ALARM["AlarmKit alarm"]
    end
    subgraph Services["App services"]
        TALK["TalkModel"]
        BRIEF["BriefingModel"]
        AUTO["AutomationsModel"]
        INS["InsightsModel"]
        WX["WeatherService"]
    end
    subgraph Kit["LYRAKit"]
        PIPE["Pipeline and<br/>DialogueSession"]
        GUARD["Guardian checks<br/>and PlanValidator"]
        EXEC["LiveExecutor"]
        SENT["Sentinel"]
        ANALYTICS["ProductivityReport"]
        RT["RequestGate · energy policy"]
    end
    FM[("Foundation Models<br/>on device")]
    subgraph Store["On-device storage"]
        PREFS[("UserDefaults")]
        ACT[("activity.json")]
    end
    EK["EventKit"]
    NOTIF["UserNotifications"]
    SAFARI["Safari"]
    OM["Open-Meteo<br/>opt-in"]
    KOKORO["Neural voice<br/>planned"]

    UI --> TALK & BRIEF & AUTO & INS
    SIRI --> PIPE
    CC --> SIRI
    ALARM --> UI
    TALK --> PIPE
    BRIEF --> PIPE
    PIPE --> FM
    PIPE --> GUARD --> EXEC
    EXEC --> EK
    EXEC -. "link, opened by a tap" .-> SAFARI
    SIRI --> SENT
    INS --> ANALYTICS
    AUTO --> NOTIF
    AUTO --> ACT
    INS --> ACT
    BRIEF --> EK
    WX -. "approximate position" .-> OM
    TALK --> PREFS
    RT -. limits .-> PIPE
    TALK -. planned .-> KOKORO

    classDef blue fill:#DBEAFE,stroke:#2563EB,color:#0B254F,stroke-width:1.5px
    classDef purple fill:#EDE9FE,stroke:#7C3AED,color:#2E1065,stroke-width:1.5px
    classDef amber fill:#FEF3C7,stroke:#D97706,color:#451A03,stroke-width:1.5px
    classDef teal fill:#CCFBF1,stroke:#0D9488,color:#042F2E,stroke-width:1.5px
    classDef rose fill:#FFE4E6,stroke:#E11D48,color:#4C0519,stroke-width:1.5px
    classDef slate fill:#E2E8F0,stroke:#475569,color:#0F172A,stroke-width:1.5px
    classDef green fill:#DCFCE7,stroke:#16A34A,color:#052E16,stroke-width:1.5px
    classDef planned fill:#F8FAFC,stroke:#64748B,color:#334155,stroke-dasharray:6 4
    class UI,SIRI,CC,ALARM,EK,NOTIF,SAFARI,OM blue
    class TALK,BRIEF,AUTO,INS,WX teal
    class PIPE,FM,SENT,ANALYTICS purple
    class GUARD amber
    class EXEC green
    class RT slate
    class PREFS,ACT rose
    class KOKORO planned
```

The app target holds screens, view models and thin adapters for Apple frameworks. Every rule lives in **LYRAKit**,
a local Swift package with no UI, no networking and no file writes. That separation means the whole decision layer
runs in tests without a device, a UI or the real model. It also means the app could be redesigned twice without
changing a single test.

## Core components

| Component | Where | What it does |
|---|---|---|
| `Pipeline` | LYRAKit/Intelligence | Runs one request through limits, screening, the model, grounding, the validator and confirmation |
| `DialogueSession` | LYRAKit/Intelligence | One conversation: routes each turn to an action, a model-free schedule read, or a reply |
| `RequestScreen`, `IntentSafety` | LYRAKit/Security | Deterministic checks before the model: injection in six languages, forbidden actions, ambiguity |
| `PlanBuilder`, `PlanValidator` | LYRAKit/Core | Builds the plan from checked values; a Swift port of LYRA's original Shortcuts validator |
| `ApprovedAction`, `LiveExecutor` | LYRAKit/Execution | The only path to an action. `ApprovedAction` has no public initializer |
| `VoiceConversation`, `TurnTaking` | LYRAKit/Voice | Turn-taking state machine and the actor that runs it |
| `BriefingBuilder`, `Planner` | LYRAKit/Personal | Briefings and priorities, built deterministically so times and counts are always right |
| `ActivityArchive`, `ProductivityReport` | LYRAKit/Productivity | The tracking model and every Insights calculation |
| `OpenMeteo`, `WeatherPolicy` | LYRAKit/Weather | Request building, checked decoding and refresh rules; the app makes the call |
| Sentinel | LYRAKit/Sentinel | Sorts career messages into 11 categories without a language model |
| `TalkModel`, `BriefingModel`, `InsightsModel`, `AutomationsModel` | LYRA | View models |
| `ActivityStore`, `WeatherService`, `EventKitReminderWriter` | LYRA | Adapters that touch the file system, the network or EventKit |

## Request processing pipeline

1. A request arrives as text or speech in the app, or as a typed App Intent from Siri or Shortcuts.
2. **Energy:** if the device is too hot, the request is refused. Low Power Mode tightens the limits.
3. **Screening, with no model:** input limits, prompt injection, unsupported languages, several instructions in
   one, and forbidden actions (texting, calling, paying, deleting).
4. **Gate:** one model request at a time. Another request gets an immediate "busy" answer instead of waiting.
5. **Model:** one call with a timeout and cancellation, and no retries. The model fills a typed struct.
6. **Grounding:** the intent must match the wording, and every search word must come from the user.
7. **Validator:** the plan builder's strict character rules, then the validator's verdict.
8. **Confirmation:** anything that changes something needs your explicit yes.
9. **Execution:** only an `ApprovedAction` reaches `LiveExecutor`. It is re-validated at that moment.

Any failure, timeout or cancellation ends with "Nothing was done" and the reason. Plain schedule questions
("What's on my schedule today?") skip the model entirely: they become a typed request that still passes every
check. The flowchart is [diagram 3](docs/SYSTEM_DESIGN.md#3-request-processing-pipeline).

**Why not ask the model for JSON?** LYRA started as an Apple Shortcuts project that parsed the model's JSON. One
stray character, or a "Sure! Here's your plan:", broke it, and it couldn't be tested. Guided generation constrains
the model to a Swift type. The checks still exist, because a well-formed plan isn't an authorized one: a model can
be talked into answering "open Terminal".

## Voice architecture

- **Listening:** `OnDeviceListener` uses `SpeechAnalyzer` on the device. The microphone is on only while the voice
  screen is open and a turn is running. There is no wake word and no background listening.
- **End of speech:** `SilenceEndpointer` ends a turn after 1.2 seconds of quiet that follows speech. It is plain code,
  so it is unit-tested.
- **Turn-taking:** a pure state machine (idle, listening, thinking, speaking), run by an actor so a barge-in can't
  race a reply ([diagram 8](docs/SYSTEM_DESIGN.md#8-conversation-state-machine)).
- **Speaking:** `SystemSpeaker` uses the best installed Apple voice. It splits replies into sentences, pauses briefly
  between them, and stops at once when interrupted.
- **Feedback prevention:** LYRA doesn't listen while it speaks. A tap interrupts speech before the microphone opens.
- **Neural voice:** Kokoro's af_nicole is the preferred candidate. It has not been downloaded or integrated; the
  evaluation and the approval it needs are in [docs/VOICE.md](docs/VOICE.md).

## Productivity tracking

Insights shows only what LYRA can actually see. Every record carries one kind of evidence:

- **Measured:** a focus or study session that LYRA timed.
- **Recorded:** time you entered yourself.
- **Scheduled:** a calendar event. It proves the time was booked, not that it was used, so meetings never count
  toward the score.

The score is the average of task completion (from Reminders) and progress toward your daily focus target. If only
one of the two is available, that one is the score. If neither is, there is no score at all, rather than a 0%.
Every period is compared with the previous period of the same length. All formulas, with the reasons for the
weights: [docs/PRODUCTIVITY.md](docs/PRODUCTIVITY.md).

LYRA can't see Screen Time, other apps, Messages or calls, and Insights never suggests that it can.

## Health and nutrition

Meals are logged in LYRA and kept on the device. Each value says where it came from (a package label, your own
entry, or a named database), estimates are marked, and a nutrient no source gave is shown as unknown, never as 0.
LYRA ships no nutrition numbers of its own. Calories eaten (from your log) and calories burned (from Apple Health)
stay in separate cards. Goals are optional and yours. Details, formulas and diagrams: [docs/HEALTH.md](docs/HEALTH.md).

## Automation architecture

Every switch does one real thing, and the screen says what that is:
- Routines are local notifications, scheduled on the device and checked against notification permission.
- Focus sessions save a measured record when they end, even if LYRA was closed at the time.
- Job alerts need a Shortcuts personal automation, and the switch is labelled *Uses Shortcuts*. iOS doesn't let apps
  read Mail or Messages.
- Travel updates aren't built yet. They are shown as *Planned*, with no switch.

Diagram: [automation architecture](docs/SYSTEM_DESIGN.md#6-automation-architecture). Setup steps for the Shortcuts
automation: [docs/INSTALL.md](docs/INSTALL.md).

## Local data persistence

| Data | Where | Lifetime |
|---|---|---|
| Name, onboarding, voice, speed, appearance, quiet hours, routines, Insights target | `UserDefaults` | Until changed; kept across updates |
| Activity history | `Application Support/LYRA/activity.json`, versioned JSON, written atomically, protected until first unlock | 400 days, at most 20,000 records |
| Weather forecast (if on) | `UserDefaults`, with a rounded position | Hidden after 6 hours; deleted when weather is turned off |
| Conversation | Memory only | 8 turns, 10 minutes |
| Sentinel results | Memory only | This session, at most 50 |
| Calendar, reminders | Apple's EventKit | Owned by Calendar and Reminders |

Onboarding is shown once. Its completion and your name are saved immediately. If the flag were ever lost while
other settings still exist, LYRA treats the app as already set up instead of asking again (tested in
`OnboardingTests`). The entities and their relationships are in
[diagram 9](docs/SYSTEM_DESIGN.md#9-data-model-and-entity-relationships).

## Privacy and security

- **No servers, no accounts, no analytics.** Nothing leaves your devices except two opt-in features. Weather sends
  an approximate position (rounded to about 11 km) to Open-Meteo over HTTPS, without cookies or identifiers. Calls
  stay on your home network, encrypted with a key that only your paired iPhone and Mac hold.
- **The model can't act.** It fills a typed struct that is checked against your own words. Text from messages,
  calendars or the model's own replies is data: it can be shown or spoken, never executed.
- **Changes need you.** Searches open only when you tap. Reminders change only when you tap. Anything
  state-changing from Siri needs the system confirmation prompt.
- **Permissions are asked only from a button you press**, and each prompt says exactly what is read.
- **The repository is audited on every push** for credentials, signing material, personal paths and emails.

The full threat model, with every source of untrusted text: [SECURITY.md](SECURITY.md) and
[diagram 7](docs/SYSTEM_DESIGN.md#7-security-and-trust-boundaries).

## Communication architecture

LYRA can take a real voice call. From the iPhone you call LYRA running on your Mac:
- CallKit places the call, so it shows on the lock screen and in Phone → Recents.
- The audio travels over your home network, encrypted with TLS ECDHE-PSK: a key from one-time pairing, plus
  forward secrecy.
- The Mac hears you, thinks and answers, using the same conversation engine and security checks as the app.

You can interrupt LYRA mid-sentence, mute, or hang up. Nothing is recorded.

Tested between the iOS Simulator and the Mac app with recorded questions:
- LYRA answered a schedule question 1.4 s after the caller stopped speaking, and a general question 2.0 s after.
- An unpaired device was refused.
- A lost connection was reported within 0.4 s.

These tests found and fixed four bugs. The physical iPhone hasn't been tested yet.

LYRA can also **ask you to call**, but only when you turn this on. When genuinely important news arrives, it sends a
notification with **Call LYRA** and **Stop LYRA calls** buttons. It follows quiet hours, an urgency threshold and a
daily limit. It never asks twice about the same thing, and it doesn't ask again the same day after you dismiss
one.

**A real phone number (built, not live).** LYRA's telephone line lets you call LYRA from the ordinary Phone app
anywhere, and lets LYRA ring your phone for events you choose (appointments, urgent reminders, a daily call, job
news relayed from the iPhone). It uses a SIP carrier: SIP over TLS from the Mac (no open ports) and SRTP-encrypted
audio between the Mac and the carrier. Beyond the carrier it's an ordinary phone call, so **it isn't end-to-end
encrypted**. Callers are checked with a spoken passphrase because caller ID can be faked.

| | Status |
|---|---|
| SIP, SRTP, caller verification, proactive triggers, Mac settings | **Implemented**, covered by automated tests |
| Calls against a simulated carrier (real encoded SIP and SRTP) | **Verified in tests** |
| Carrier TLS certificates (voip.ms, Telnyx) | **Checked** with handshake-only probes |
| Calls over a real carrier | **Not verified**: needs an approved account and number |

What it is not, yet:
- **The phone number isn't live.** Until a carrier account is approved, calls work only on the same Wi-Fi, with the
  Mac awake and LYRA open.
- **FaceTime isn't used.** macOS offers no supported way for an app to answer FaceTime or speak into a FaceTime call.

Full design, test results, security audit, phone-number options with costs, and ten call diagrams: [docs/COMMUNICATION.md](docs/COMMUNICATION.md).

## Account, membership and Apple Wallet

LYRA works fully in local mode; an account is optional until sign-in and recovery are verified on the iPhone. You → Account holds the owner profile, security
(an optional Face ID lock), data export and deletion, and the Privacy & Legal and Help & Support centres.

| Part | Status |
|---|---|
| Founder Edition membership card in the approved cardholder style (black leather, stitched seam, LYRA jacquard, metal wordmark), 3D tilt, flip, haptics; reference-style screen with lock, details, daily call limit and hold-to-reveal sheets | Built; checked in the Simulator |
| Membership number (50 random bits + check symbol), real creation date, one card per device | Built and tested |
| Card details, export and deletion behind Face ID or the passcode | Built; Face ID needs the iPhone |
| Apple Wallet: pass contents, signing script, Apple's Add to Apple Wallet button, signature check | Built and tested with a throwaway certificate; a real pass needs a paid Pass Type ID |
| Email sign-in, codes, recovery, two-factor, devices | Built and tested: [docs/BACKEND.md](docs/BACKEND.md) |
| Sign in with Apple | Server verification built and tested; the app button needs the paid Developer Program |
| Privacy Policy, Terms, AI, telephone consent, retention, third parties, open source, security reporting | Drafts for review, in the app and in [`LYRA/Legal`](LYRA/Legal) |

The card is drawn once and never animates at rest; Reduce Motion replaces 3D motion with a fade and Low Power Mode
turns off the tilt lighting. Wallet uses Apple's poster generic layout (iOS 27 and later) with a generic fallback; it
can't show the in-app animations. Eight diagrams and the App Store readiness review: [docs/ACCOUNT.md](docs/ACCOUNT.md).

## Performance and resource management

LYRA does work only when you do something. LYRAKit has no background tasks, timers or polling loops, and a
source-scan test fails if one is added. The one exception is in the Mac app and only while you've turned the
telephone line on: it keeps one TLS connection to the carrier (a keep-alive every 30 seconds) and, if you've
enabled call triggers, checks your calendar and reminders every 5 minutes.

- One model request at a time, at most 20 calls a minute, and a timeout on every call.
- If the device heats up, model calls are refused, or cancelled if one is already running. Low Power Mode lowers
  the input limits and timeouts, and makes weather refresh every 2 hours instead of every 30 minutes.
- The voice orb animates only while LYRA listens or speaks. It stays still when idle, with Reduce Motion, or when
  the app is in the background.
- The microphone and location services stop as soon as a turn or a weather refresh ends.

Measured on a Mac (Apple M5, macOS 26.6), with small samples. These are not benchmarks:

| Measurement | Result |
|---|---|
| Full request pipeline with the on-device model | median 0.34 s, range 0.28–0.90 s (n = 11) |
| Sentinel index load (vectors ship with the app) | 0.006–0.09 s |
| Mac app idle, 10 s after launch (debug build, telephone line off) | 78–81 MB memory footprint, 0.0% CPU in three 3-second samples, 5 threads, no network connections (13 Dec 2026) |
| LYRA call, speech render on the Mac (Apple voice, 16 kHz) | 3.9 s of speech rendered in 0.33 s; 8.3 s in 0.20 s (13 Dec 2026 call test) |
| LYRA call, reply start after the caller stops speaking (Simulator ↔ Mac) | 1.4 s (schedule), 2.0–3.5 s (model replies) |
| iPhone 18 Pro, launch to first frame (Debug build, Instruments App Launch, 3 runs) | 146–149 ms |
| iPhone 18 Pro, idle on Home for 28 s (Instruments Activity Monitor) | 0.0 % CPU (1.5 ms of CPU time), 50 MB memory footprint, 12 idle wake-ups, no disk writes, not keeping the phone awake |
| Nicole on the Mac (M5) | 0.17 s per piece after warm-up; first call 8.6 s ([VOICE.md](docs/VOICE.md)) |
| Nicole on the iPhone (CPU + Neural Engine) | preparation 6.1 s once after launch; real-time factor 0.129; an 11.6 s reply rendered in 0.97 s before playback |
| Nicole on the iPhone, streaming | first audio 0.35 s; 11.60 s reply played in 11.61 s; interrupt honoured at once |
| iPhone with Nicole loaded, idle (Activity Monitor, 20 s) | 67 MB footprint (50 MB without Nicole), 0.01 s CPU in 20 s, thermal state Nominal |

iPhone measurements so far (16 Dec 2026) are a Debug build at rest on Home. Not measured yet: energy and battery over
normal use, memory and CPU during voice conversations, calls and Health screens, Nicole on the iPhone, and heat.
LYRA does not claim zero battery impact.

## Getting started

Requirements: Xcode 27.2 or later. Live model calls need Apple silicon with Apple Intelligence turned on; the tests
don't.

```sh
git clone https://github.com/YashGandhi07/LYRA.git
cd LYRA/LYRAKit
swift test                       # 377 tests, no model calls
```

Run the app on a Mac: open `LYRA.xcodeproj`, choose the **LYRA** scheme and *My Mac*. Install it on an iPhone with
free signing: [docs/INSTALL.md](docs/INSTALL.md).

To try the real on-device model from the command line on a Mac:

```sh
swift build --product lyra-probe
.build/debug/lyra-probe "search for toronto weather"
.build/debug/lyra-probe --chat "how do I stay focused while studying?" "search for that"
```

Repository layout:

```
LYRA/              SwiftUI app: screens, view models, App Intents, adapters, Calls/, Design/Theme.swift
LYRAControls/      Control Center extension
LYRAKit/           Swift package: all logic, tests, and the lyra-probe and lyra-adversarial harnesses
docs/              System design, features, communication, productivity, voice, testing, Sentinel, install, log
scripts/           install-iphone.sh, repo-audit.sh, make-artwork.swift (icon, orb, planet, landscapes)
```

## Testing and continuous integration

377 tests in 74 suites, written with Swift Testing. CI runs them on every pull request in three processes: 331 general
tests, then the 13 runtime wall-clock tests on their own, then the 32 Sentinel evaluation tests and the CPU-heavy
production-cost passphrase test, kept apart so nothing can slow the timing checks. The same run also does a privacy
audit, unsigned builds for macOS and iOS, and a Release build checked for debug-only hooks ([diagram 11](docs/SYSTEM_DESIGN.md#11-deployment-and-cicd)).

- **Security:** checked against a deliberately hostile fake model. Every input is combined with worst-case model
  answers, and the test counts "unauthorized ALLOWED" results: 0 of 336.
- **Compatibility:** the original Shortcuts validator's 25 fixtures must give exactly the same verdicts.
- **Runtime:** timeouts, cancellation, ten concurrent requests (one allowed) and thermal stops. These tests wait for
  events, not sleeps, so a slow CI machine doesn't make them flaky.
- **Productivity:** ranges, buckets, clipping, previous-period comparisons, scoring, the no-data state, archive
  versioning and pruning.
- **Actions and weather:** links only from checked terms, the schedule read, reminder drafts, Open-Meteo request
  privacy, malformed and implausible replies, and refresh rules.
- **Onboarding:** asked once, the flag recovered if lost, names cleaned.
- **Architecture:** source scans enforce layer boundaries and forbid networking, file writes and timers in LYRAKit.
- Tests can't reach the real model: `RealModelGuard` stops the process if anything tries.

Details: [docs/TESTING.md](docs/TESTING.md). Sentinel's evaluation method, with hash-locked held-out sets:
[docs/SENTINEL.md](docs/SENTINEL.md).

## Current limitations

- The account server runs on the developer's Mac for testing (free); public hosting needs approval. Accounts become
  mandatory only after registration, sign-in and recovery are verified on the iPhone.
- Sign in with Apple's app button, Apple Wallet pass signing and LYRA ringing the iPhone (PushKit) need the paid Apple
  Developer Program. Apple Pay is not built and needs a merchant account and approval.
- Calls work only on the same Wi-Fi, with LYRA open on the Mac. There is no phone number.
- Commute times and travel updates aren't built.
- The legal documents are drafts and haven't been reviewed by a lawyer.
- English only.
- Sentinel was evaluated on synthetic messages written for the project.
- Free Personal Team builds expire after 7 days and must be reinstalled. Your data is kept.
- iOS doesn't let apps run continuously in the background. Alerts come from notifications, alarms and Shortcuts.

## Roadmap

1. Owner's hands-on test on the iPhone: registration, voice, Siri phrases, wallet gestures, calls, Health.
2. Two-factor setup screens in the app (the server and the sign-in step already support it).
3. Public hosting for the account server (free tier, with approval); then make accounts mandatory.
4. Calls: iPhone-to-Mac test; with approval, PushKit and a SIP number.
5. First tagged release, v0.1.0.

## Maintainer

**Yash Gandhi** designed LYRA, set its requirements and safety rules, and reviews and tests every change. Parts of
the code were written with AI coding assistance. The engineering history, including what failed and why, is in
[docs/DEVELOPMENT_LOG.md](docs/DEVELOPMENT_LOG.md). Release notes: [CHANGELOG.md](CHANGELOG.md).
