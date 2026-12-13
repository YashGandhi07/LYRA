# System design

Eleven diagrams describe how LYRA is built (three more, for calls, are in [COMMUNICATION.md](COMMUNICATION.md)), from the whole system down to single state machines. Each one shows
only components that exist in this repository. Anything not built yet is drawn with a dashed outline and marked
*planned*.

All diagrams are Mermaid, so they live next to the code and change with it. Every diagram uses the same colours:

| Colour | Meaning | Examples |
|---|---|---|
| Blue | Presentation and Apple platform integrations | SwiftUI screens, Siri, Shortcuts, EventKit, AlarmKit |
| Purple | Intelligence and language processing | Foundation Models, `Pipeline`, `DialogueSession`, Sentinel |
| Amber | Security and authorization | `RequestScreen`, grounding, `PlanValidator`, confirmation |
| Teal | Application services | `TalkModel`, `BriefingModel`, `AutomationsModel`, `WeatherService` |
| Rose | Storage and persistence | `UserDefaults`, `activity.json`, the weather cache |
| Slate | Runtime and infrastructure | `RequestGate`, energy policy, call budget, CI |
| Green | Successful execution | `ApprovedAction`, `LiveExecutor`, a saved record |
| Red | Rejected requests and errors | "Nothing was done", refused data |

Solid arrows are calls or data flow. Dotted arrows are limits, policies or optional flows. A dashed box is planned.

1. [High-level system architecture](#1-high-level-system-architecture)
2. [Low-level component architecture](#2-low-level-component-architecture)
3. [Request processing pipeline](#3-request-processing-pipeline)
4. [Voice processing architecture](#4-voice-processing-architecture)
5. [Productivity analytics architecture](#5-productivity-analytics-architecture)
6. [Automation architecture](#6-automation-architecture)
7. [Security and trust boundaries](#7-security-and-trust-boundaries)
8. [Conversation state machine](#8-conversation-state-machine)
9. [Data model and entity relationships](#9-data-model-and-entity-relationships)
10. [Runtime and resource management](#10-runtime-and-resource-management)
11. [Deployment and CI/CD](#11-deployment-and-cicd)

---

## 1. High-level system architecture

The app target holds screens, view models and adapters for Apple frameworks. All decisions live in the LYRAKit
package, which has no UI, no networking and no file writes, so it can be tested on its own. The only network
request in the whole app is the opt-in weather forecast.

```mermaid
flowchart LR
    subgraph Entry["Entry points"]
        UI["SwiftUI screens<br/>Home · Assistant · Automations<br/>Insights · You"]
        SIRI["Siri and Shortcuts<br/>App Intents"]
        CC["Control Center control"]
        ALARM["AlarmKit alarm<br/>Answer button"]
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
        RT["RequestGate · energy policy<br/>call budget"]
    end
    FM[("Foundation Models<br/>on device")]
    subgraph Store["On-device storage"]
        PREFS[("UserDefaults<br/>preferences")]
        ACT[("activity.json")]
    end
    EK["EventKit<br/>Calendar · Reminders"]
    NOTIF["UserNotifications"]
    SAFARI["Safari"]
    OM["Open-Meteo<br/>opt-in, HTTPS"]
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

## 2. Low-level component architecture

LYRAKit's layers are folders in one Swift module. `ArchitectureTests.layerBoundaries` reads the source and fails if
a lower layer reaches up, for example if Core used the model or any LYRAKit file imported a UI framework.

```mermaid
flowchart TB
    subgraph App["LYRA app target"]
        direction LR
        V["Views<br/>HomeView · ChatView · BriefingView<br/>AutomationsView · InsightsView · SettingsView"]
        M["View models<br/>TalkModel · BriefingModel · CallModel<br/>AutomationsModel · InsightsModel"]
        A["Adapters<br/>SystemPermissions · EventKitReminderWriter<br/>AlarmKitScheduler · ActivityStore · WeatherService"]
        I["App Intents<br/>AskLYRA · CheckSchedule · SearchWeb<br/>OpenSafari · ClassifyJobMessage"]
    end
    subgraph Kit["LYRAKit package"]
        direction LR
        ECO["Ecosystem<br/>TypedRequest · LocalQueries<br/>ResponseCard · permissions"]
        INT["Intelligence<br/>Pipeline · OnDeviceGenerator<br/>DialogueSession · ReplyGuard"]
        SEC["Security<br/>RequestScreen · LanguageGate<br/>IntentSafety"]
        CORE["Core<br/>PlanBuilder · PlanValidator"]
        EXE["Execution<br/>ApprovedAction · LiveExecutor<br/>WebLinks · ScheduleSummary"]
        VOICE["Voice<br/>TurnTaking · VoiceConversation<br/>SystemSpeaker · OnDeviceListener"]
        PERS["Personal<br/>BriefingBuilder · Planner · PlanRunner<br/>Automation · CustomRoutine · Onboarding"]
        PROD["Productivity<br/>ActivityArchive · ActivityValidator<br/>ProductivityReport"]
        WEA["Weather<br/>OpenMeteo · WeatherPolicy"]
        SEN["Sentinel<br/>JobRules · JobWordModel<br/>SemanticJobIndex"]
        AL["Alerts<br/>LYRACall · AlarmScheduling"]
        RUN["Runtime<br/>PipelineLimits · RequestGate<br/>CallBudget · EphemeralStore"]
    end
    EXT["LYRAControls extension<br/>Control Center control"]

    V --> M --> A
    M --> INT & VOICE & PERS & PROD
    A --> WEA
    I --> ECO --> INT
    EXT --> I
    INT --> SEC
    INT --> CORE --> EXE
    VOICE --> INT
    PERS --> INT
    AL --> PERS
    SEN --> RUN
    RUN -. limits .-> INT

    classDef blue fill:#DBEAFE,stroke:#2563EB,color:#0B254F,stroke-width:1.5px
    classDef purple fill:#EDE9FE,stroke:#7C3AED,color:#2E1065,stroke-width:1.5px
    classDef amber fill:#FEF3C7,stroke:#D97706,color:#451A03,stroke-width:1.5px
    classDef teal fill:#CCFBF1,stroke:#0D9488,color:#042F2E,stroke-width:1.5px
    classDef slate fill:#E2E8F0,stroke:#475569,color:#0F172A,stroke-width:1.5px
    classDef green fill:#DCFCE7,stroke:#16A34A,color:#052E16,stroke-width:1.5px
    class V,I,EXT,ECO blue
    class M,A,PERS,PROD,WEA,AL teal
    class INT,VOICE,SEN purple
    class SEC,CORE amber
    class EXE green
    class RUN slate
```

## 3. Request processing pipeline

Every request that could lead to an action takes this path, whether it was typed, spoken, or came from Siri or a
Shortcut. Siri and Shortcuts requests skip the model (they are already typed), but not the checks. Any failure,
timeout or cancellation ends in red: nothing is done, and the user is told why.

```mermaid
flowchart TD
    IN["Request<br/>typed · spoken · Siri · Shortcut"] --> EN{"Device cool<br/>enough?"}
    EN -- "serious or critical" --> X["Nothing was done<br/>reason shown"]
    EN -- yes --> LIM{"Within input<br/>limits?"}
    LIM -- no --> X
    LIM -- yes --> SCR{"RequestScreen<br/>injection · language<br/>forbidden actions"}
    SCR -- refused --> X
    SCR -- passes --> GATE{"RequestGate<br/>free?"}
    GATE -- busy --> X
    GATE -- yes --> MOD["Foundation Models<br/>guided generation into<br/>GeneratedRequest"]
    MOD -- "timeout or error" --> X
    MOD --> GR{"Grounded in the<br/>user's own words?"}
    GR -- no --> X
    GR -- yes --> PB["PlanBuilder<br/>strict character rules"]
    PB -- invalid --> X
    PB --> VAL{"PlanValidator<br/>verdict"}
    VAL -- REJECTED --> X
    VAL -- ALLOWED --> CONF{"Changes<br/>anything?"}
    CONF -- yes --> ASK["Ask the user"]
    ASK -- "no · timeout · cancel" --> X
    ASK -- yes --> APP["ApprovedAction<br/>re-validated"]
    CONF -- no --> APP
    APP --> EXE["LiveExecutor"]
    EXE --> OUT1["Schedule read<br/>from EventKit"]
    EXE --> OUT2["Safari link<br/>opened by a tap"]

    classDef blue fill:#DBEAFE,stroke:#2563EB,color:#0B254F,stroke-width:1.5px
    classDef purple fill:#EDE9FE,stroke:#7C3AED,color:#2E1065,stroke-width:1.5px
    classDef amber fill:#FEF3C7,stroke:#D97706,color:#451A03,stroke-width:1.5px
    classDef slate fill:#E2E8F0,stroke:#475569,color:#0F172A,stroke-width:1.5px
    classDef green fill:#DCFCE7,stroke:#16A34A,color:#052E16,stroke-width:1.5px
    classDef red fill:#FEE2E2,stroke:#DC2626,color:#450A0A,stroke-width:1.5px
    class IN,ASK blue
    class MOD purple
    class SCR,GR,PB,VAL,CONF,LIM amber
    class EN,GATE slate
    class APP,EXE,OUT1,OUT2 green
    class X red
```

`ApprovedAction` has no public initializer: the only way to get one is an `Outcome` whose plan the validator
accepts again at the moment of execution. A tampered plan or forged verdict yields no action
(`ArchitectureTests.tamperedOutcomesAreNotExecutable`).

## 4. Voice processing architecture

The microphone is on only while the voice screen is open and a turn is running. Speech recognition and synthesis
both run on the device. Leaving the screen or the app stops both at once.

```mermaid
flowchart TB
    subgraph In["Hearing"]
        direction LR
        MIC["Microphone<br/>AVAudioEngine tap"] --> LIS["OnDeviceListener<br/>SpeechAnalyzer"] --> EP["SilenceEndpointer<br/>1.2 s quiet ends a turn"]
    end
    subgraph Think["Thinking"]
        direction LR
        VC["VoiceConversation actor<br/>runs TurnTaking"] --> DS["DialogueSession<br/>8 turns · 10 min"] --> ROUTE{"TurnRouter"}
        ROUTE -- action --> PIPE["Request pipeline<br/>diagram 3"]
        ROUTE -- conversation --> FM["Foundation Models"] --> RG["ReplyGuard"]
    end
    subgraph Out["Speaking"]
        direction LR
        SPK["SystemSpeaker<br/>sentence pauses · speed"] --> OUT["Speaker"]
        ORB["Voice orb"]
        KOK["Kokoro neural voice<br/>planned, awaiting approval"]
    end
    EP --> VC
    PIPE --> SPK
    RG --> SPK
    SPK -. "word events" .-> ORB
    LIS -. "level" .-> ORB
    VC -. "barge-in stops speech" .-> SPK
    KOK -. planned .-> SPK

    classDef blue fill:#DBEAFE,stroke:#2563EB,color:#0B254F,stroke-width:1.5px
    classDef purple fill:#EDE9FE,stroke:#7C3AED,color:#2E1065,stroke-width:1.5px
    classDef amber fill:#FEF3C7,stroke:#D97706,color:#451A03,stroke-width:1.5px
    classDef planned fill:#F8FAFC,stroke:#64748B,color:#334155,stroke-dasharray:6 4
    class MIC,OUT,ORB blue
    class LIS,EP,VC,DS,ROUTE,FM,SPK purple
    class RG,PIPE amber
    class KOK planned
```

## 5. Productivity analytics architecture

Insights never invents a number. Each record carries its evidence: **measured** (a focus or study session LYRA
timed), **recorded** (entered by the user) or **scheduled** (a calendar event, which proves only that time was
booked). With no data the score is empty, not zero. Formulas: [PRODUCTIVITY.md](PRODUCTIVITY.md).

```mermaid
flowchart LR
    FOCUS["Focus and study sessions<br/>Automations tab"] -- measured --> VAL
    MANUAL["Record activity sheet"] -- recorded --> VAL
    VAL{"ActivityValidator<br/>≤ 12 h · not future<br/>≤ 400 days old"}
    VAL -- refused --> ERR["Shown as an error<br/>nothing saved"]
    VAL -- valid --> ARC["ActivityArchive<br/>versioned · ≤ 20,000"]
    ARC --> FILE[("activity.json<br/>Application Support<br/>file protection")]
    CAL["EventKit calendar"] -- scheduled --> REP
    REM["EventKit reminders"] -- "due · completed" --> REP
    ARC --> REP["ProductivityReport<br/>range · buckets · breakdown<br/>focus achievement · score"]
    PREV["Previous period<br/>same length"] --> REP
    REP --> CH["Swift Charts<br/>bars · donut · rings"]

    classDef blue fill:#DBEAFE,stroke:#2563EB,color:#0B254F,stroke-width:1.5px
    classDef purple fill:#EDE9FE,stroke:#7C3AED,color:#2E1065,stroke-width:1.5px
    classDef amber fill:#FEF3C7,stroke:#D97706,color:#451A03,stroke-width:1.5px
    classDef teal fill:#CCFBF1,stroke:#0D9488,color:#042F2E,stroke-width:1.5px
    classDef rose fill:#FFE4E6,stroke:#E11D48,color:#4C0519,stroke-width:1.5px
    classDef red fill:#FEE2E2,stroke:#DC2626,color:#450A0A,stroke-width:1.5px
    class FOCUS,MANUAL,CAL,REM,CH blue
    class VAL amber
    class ARC,REP,PREV teal
    class FILE rose
    class ERR red
```

## 6. Automation architecture

Every switch in Automations does exactly one real thing, and the screen says what that is. Reminders are local
notifications scheduled on the device; nothing runs in the background. Anything that depends on Apple's Shortcuts
app is labelled "Uses Shortcuts", and anything not built yet is labelled "Planned" with no switch.

```mermaid
flowchart TB
    subgraph Toggles["Automations tab"]
        R1["Morning briefing · Smart reminders<br/>Follow-ups · Study routine · Plan tomorrow"]
        R2["Focus session<br/>timed"]
        R3["Job alerts<br/>Uses Shortcuts"]
        R4["Custom routines<br/>up to 10"]
        R5["Wake-up alarm"]
        R6["Travel updates<br/>planned"]
    end
    PERM{"Permission<br/>granted?"}
    R1 & R4 --> PERM
    PERM -- no --> OFF["Switch stays off<br/>with the reason"]
    PERM -- yes --> UN["UNUserNotificationCenter<br/>daily local notification"]
    R2 --> SES["Session start and end<br/>saved in UserDefaults"]
    SES --> ACT["ActivityStore<br/>measured record"]
    SES --> UN
    R3 --> SC["Shortcuts personal automation<br/>When I receive a message"]
    SC --> INT["ClassifyJobMessage intent"]
    INT --> SEN["Sentinel"] --> POL{"NotificationPolicy<br/>quiet hours · cap"}
    POL -- notify --> UN
    POL -. "urgent, if enabled" .-> AK["AlarmKit alarm"]
    R5 --> AK
    AK --> CALL["LYRA Call screen<br/>spoken briefing"]

    classDef blue fill:#DBEAFE,stroke:#2563EB,color:#0B254F,stroke-width:1.5px
    classDef purple fill:#EDE9FE,stroke:#7C3AED,color:#2E1065,stroke-width:1.5px
    classDef amber fill:#FEF3C7,stroke:#D97706,color:#451A03,stroke-width:1.5px
    classDef teal fill:#CCFBF1,stroke:#0D9488,color:#042F2E,stroke-width:1.5px
    classDef rose fill:#FFE4E6,stroke:#E11D48,color:#4C0519,stroke-width:1.5px
    classDef red fill:#FEE2E2,stroke:#DC2626,color:#450A0A,stroke-width:1.5px
    classDef planned fill:#F8FAFC,stroke:#64748B,color:#334155,stroke-dasharray:6 4
    class R1,R2,R3,R4,R5,UN,SC,INT,AK,CALL blue
    class PERM,POL amber
    class SES teal
    class ACT rose
    class SEN purple
    class OFF red
    class R6 planned
```

## 7. Security and trust boundaries

Three boundaries matter: between the user and everything else, between the model and any action, and between the
device and the network. Text that crosses a boundary inward is treated as data. It can be shown or spoken, never
executed.

```mermaid
flowchart LR
    subgraph Trusted["Trusted: the user's own request"]
        U["Typed or spoken words"]
        TAP["Taps and confirmations"]
    end
    subgraph Untrusted["Untrusted text: data only"]
        MSG["Mail and Messages content<br/>via Shortcuts"]
        CALT["Calendar and reminder titles"]
        MOUT["Model output"]
        SIRIP["Siri parameters"]
    end
    subgraph Guard["Guardian: deterministic checks"]
        S1["RequestScreen"]
        S2["Grounding"]
        S3["PlanValidator"]
        S4["Confirmation"]
    end
    subgraph Device["Device boundary"]
        EXE["LiveExecutor"]
        EK["EventKit"]
        STORE[("Local storage<br/>file protection")]
    end
    NET["Open-Meteo<br/>approximate position only"]
    BLOCK["Refused<br/>Nothing was done"]

    U --> S1 --> S2 --> S3 --> S4 --> EXE
    TAP --> S4
    SIRIP --> S1
    MOUT --> S2
    MSG -- "label and urgency only" --> SENT["Sentinel classifier"]
    CALT -- "quoted, never run" --> BRF["Briefing text"]
    S1 & S2 & S3 & S4 -- fail --> BLOCK
    EXE --> EK
    EXE -. "Safari link, by a tap" .-> SAF["Safari"]
    TAP -- "add or tick a reminder" --> EK
    TAP -- "turn weather on" --> NET

    classDef blue fill:#DBEAFE,stroke:#2563EB,color:#0B254F,stroke-width:1.5px
    classDef purple fill:#EDE9FE,stroke:#7C3AED,color:#2E1065,stroke-width:1.5px
    classDef amber fill:#FEF3C7,stroke:#D97706,color:#451A03,stroke-width:1.5px
    classDef rose fill:#FFE4E6,stroke:#E11D48,color:#4C0519,stroke-width:1.5px
    classDef green fill:#DCFCE7,stroke:#16A34A,color:#052E16,stroke-width:1.5px
    classDef red fill:#FEE2E2,stroke:#DC2626,color:#450A0A,stroke-width:1.5px
    classDef slate fill:#E2E8F0,stroke:#475569,color:#0F172A,stroke-width:1.5px
    class U,TAP,EK,SAF,NET blue
    class MSG,CALT,MOUT,SIRIP slate
    class S1,S2,S3,S4 amber
    class EXE green
    class STORE rose
    class SENT,BRF purple
    class BLOCK red
```

## 8. Conversation state machine

`TurnTaking` is a pure function from (state, event) to (state, effect), so every transition is unit-tested.
`VoiceConversation` is an actor that applies it, which is why a barge-in can't race a reply that is about to start.

```mermaid
stateDiagram-v2
    direction LR
    [*] --> idle
    idle --> listening: talkPressed / startListening
    listening --> thinking: heard(text) / handle
    listening --> idle: heardNothing
    thinking --> speaking: replyReady / speak
    speaking --> idle: speechEnded
    speaking --> listening: talkPressed / stopSpeaking (barge-in)
    idle --> listening: hands-free follow-up (max 12 turns)
    listening --> idle: cancel
    thinking --> idle: cancel
    speaking --> idle: cancel / stopSpeaking
    idle --> [*]: screen closed or app inactive

    classDef calm fill:#E2E8F0,stroke:#475569,color:#0F172A
    classDef ear fill:#DBEAFE,stroke:#2563EB,color:#0B254F
    classDef mind fill:#EDE9FE,stroke:#7C3AED,color:#2E1065
    classDef voice fill:#DCFCE7,stroke:#16A34A,color:#052E16
    class idle calm
    class listening ear
    class thinking mind
    class speaking voice
```

Slate is idle, blue is listening (platform input), purple is thinking (model) and green is speaking (a reply was
produced).

## 9. Data model and entity relationships

What LYRA keeps, and where. Everything stays on the device. Conversations, Sentinel results and briefing context
live in memory only and are never written to disk. Calendar events and reminders belong to EventKit: LYRA reads
them, and changes a reminder only when the user taps.

```mermaid
erDiagram
    ACTIVITY_ARCHIVE ||--o{ ACTIVITY_RECORD : contains
    ACTIVITY_ARCHIVE {
        int version "1; newer versions are refused"
        int maxRecords "20000"
    }
    ACTIVITY_RECORD {
        UUID id PK
        enum kind "focus, study, deepWork, meeting, task, automation"
        enum evidence "measured, recorded, scheduled"
        string title "at most 80 characters"
        date start
        date end "at most 12 h after start"
    }
    PREFERENCES ||--o{ CUSTOM_ROUTINE : "automation.custom"
    PREFERENCES {
        bool onboardingComplete
        string preferredName "at most 40 characters"
        string voiceIdentifier
        double speechRate
        string speakingStyle
        int dailyMinutes "Insights target"
        bool weatherEnabled
    }
    CUSTOM_ROUTINE {
        UUID id PK
        string title "at most 60 characters"
        int hour
        int minute
        bool isOn
    }
    PREFERENCES ||--o| WEATHER_SNAPSHOT : "cached forecast"
    WEATHER_SNAPSHOT ||--|{ WEATHER_DAY : "3 days"
    WEATHER_SNAPSHOT ||--o{ WEATHER_HOUR : "next 12 hours"
    WEATHER_SNAPSHOT {
        date fetchedAt "hidden after 6 h"
        double latitude "rounded to 0.1"
        double longitude "rounded to 0.1"
        double temperature
        int code "WMO"
    }
    WEATHER_DAY {
        double high
        double low
        date sunrise
        date sunset
    }
    WEATHER_HOUR {
        date time
        double temperature
    }
    EVENTKIT_EVENT {
        string title "untrusted"
        date start
        date end
    }
    EVENTKIT_REMINDER {
        string identifier "lets LYRA tick it off"
        string title "untrusted"
        date due
        bool isCompleted
    }
    DIALOGUE_TURN {
        enum role "user, lyra"
        string text "memory only, 8 turns, 10 min"
    }
```

Calendar events are never copied into the archive: `ProductivityReport` reads them at display time and counts
meetings as *scheduled* time. Mermaid ER diagrams can't be coloured per entity. Read every entity here as rose (storage), except
`EVENTKIT_*` (blue: owned by Apple's Calendar and Reminders) and `DIALOGUE_TURN` (slate: memory only).

## 10. Runtime and resource management

LYRA does work only when the user does something. There are no background tasks, timers or polling loops, and a
source-scan test (`EnergyPrivacyTests`) fails if one is added to LYRAKit.

```mermaid
flowchart TB
    START["User action<br/>tap · Siri · alarm answer"] --> ENERGY{"EnergyState<br/>thermal · Low Power"}
    ENERGY -- "serious or critical" --> STOP["Refuse model work<br/>rules only"]
    ENERGY -- "Low Power" --> LOW["Tighter limits<br/>200 characters · 8 s timeout<br/>weather every 2 h"]
    ENERGY -- normal --> NORM["Standard limits<br/>500 characters · 15 s timeout<br/>weather every 30 min"]
    LOW & NORM --> GATE["RequestGate<br/>one model request at a time"]
    GATE --> BUDGET["CallBudget<br/>20 calls a minute"]
    BUDGET --> RUN["Model call with timeout<br/>and cancellation"]
    RUN -. "device heats up" .-> CANCEL["Cancelled<br/>Nothing was done"]
    RUN --> DONE["Result shown or spoken"]
    subgraph Idle["When idle"]
        I1["Microphone off"]
        I2["Voice orb still"]
        I3["Location services off"]
        I4["Memory cleared after 10 min"]
    end
    DONE --> Idle

    classDef slate fill:#E2E8F0,stroke:#475569,color:#0F172A,stroke-width:1.5px
    classDef blue fill:#DBEAFE,stroke:#2563EB,color:#0B254F,stroke-width:1.5px
    classDef purple fill:#EDE9FE,stroke:#7C3AED,color:#2E1065,stroke-width:1.5px
    classDef green fill:#DCFCE7,stroke:#16A34A,color:#052E16,stroke-width:1.5px
    classDef red fill:#FEE2E2,stroke:#DC2626,color:#450A0A,stroke-width:1.5px
    class START blue
    class ENERGY,LOW,NORM,GATE,BUDGET,I1,I2,I3,I4 slate
    class RUN purple
    class DONE green
    class STOP,CANCEL red
```

## 11. Deployment and CI/CD

Every push to a pull request runs three jobs. Tests never reach the real model: CI sets `LYRA_BLOCK_REAL_MODEL`, and
`RealModelGuard` stops the process if anything tries. Installing on an iPhone is a local step with free Personal
Team signing, which never touches CI or the repository.

```mermaid
flowchart LR
    DEV["Local development<br/>Xcode 27.2 · Swift 6"] --> PUSH["git push<br/>feature branch"]
    PUSH --> PR["Pull request"]
    subgraph CI["GitHub Actions"]
        A["Privacy and security audit<br/>repo-audit.sh · Ubuntu"]
        T["LYRAKit tests<br/>two processes · no model calls"]
        B["Unsigned builds<br/>macOS and iOS"]
    end
    PR --> A & T & B
    A & T & B --> OK{"All green?"}
    OK -- no --> FIX["Fix and push again"]
    OK -- yes --> REV["Owner review and<br/>iPhone approval"]
    REV --> MAIN["Merge to main"]
    MAIN --> REL["Tagged release<br/>planned"]
    DEV --> LOCAL["scripts/install-iphone.sh<br/>Personal Team signing<br/>Local.xcconfig, git-ignored"]
    LOCAL --> PHONE["iPhone<br/>devicectl install"]

    classDef slate fill:#E2E8F0,stroke:#475569,color:#0F172A,stroke-width:1.5px
    classDef amber fill:#FEF3C7,stroke:#D97706,color:#451A03,stroke-width:1.5px
    classDef blue fill:#DBEAFE,stroke:#2563EB,color:#0B254F,stroke-width:1.5px
    classDef green fill:#DCFCE7,stroke:#16A34A,color:#052E16,stroke-width:1.5px
    classDef red fill:#FEE2E2,stroke:#DC2626,color:#450A0A,stroke-width:1.5px
    classDef planned fill:#F8FAFC,stroke:#64748B,color:#334155,stroke-dasharray:6 4
    class DEV,PUSH,PR,T,B,LOCAL slate
    class A,REV amber
    class PHONE blue
    class OK,MAIN green
    class FIX red
    class REL planned
```
