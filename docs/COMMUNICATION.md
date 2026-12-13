# Communication: calling LYRA

The goal is to talk to LYRA the way you would talk to a person on a call: you call, LYRA answers, you have a
two-way conversation and hang up. Later, LYRA should be able to call you when something genuinely needs you. This
document explains:
- what is built,
- what Apple's platforms allow,
- what a real phone number would take,
- what is blocked, and why.

Alarms and notifications are kept completely separate from calls. A LYRA alarm says it is an alarm and is never
shown as a call.

## Status

| Capability | Status |
|---|---|
| Call LYRA from the iPhone (CallKit) to LYRA on your Mac, over your home network | **Built.** Compiles for iOS and macOS; TLS pre-shared-key handshake verified on the Mac (right key connects, wrong key refused). Not yet run iPhone-to-Mac |
| Two-way conversation in the call (speech recognition, Foundation Models, Guardian, speech) | **Built** on the Mac endpoint, reusing `VoiceConversation` and `DialogueSession` unchanged |
| Interrupting LYRA mid-sentence (barge-in), mute, hang up | **Built** |
| Call LYRA back from Phone → Recents | **Built** (`INStartCallIntent`); not yet tried on the iPhone |
| Saving LYRA as a contact and dialling it from the Phone keypad | **Not possible** without a real phone number (see below) |
| LYRA calling you (proactive calls) | **Policy built and tested; ringing blocked.** Waking an iPhone app for an incoming VoIP call needs PushKit, and PushKit needs a paid Apple Developer Program membership |
| A real phone number that rings LYRA | **Not built.** Needs a telephone carrier account and a monthly fee; waiting for approval |
| FaceTime identity for LYRA on the Mac | **Not pursued.** No supported API to answer FaceTime automatically or to send synthesized audio into a FaceTime call |

## How a LYRA call works today

The iPhone and the Mac each run LYRA. You pair them once: the Mac shows a 20-character code, and you type it on the
iPhone. Both store it in the Keychain. The code is stretched with HKDF into a 256-bit key, which becomes a TLS
pre-shared key. A device without it can't complete the TLS handshake, so it never reaches LYRA. Every call is
encrypted.

1. You tap **Call LYRA** in the Assistant (phone icon) or in You → Calls, or tap LYRA in Phone → Recents.
2. CallKit starts an outgoing call. iOS treats it like any call: it shows on the lock screen, appears in Recents and
   uses the normal audio routes.
3. The iPhone finds the Mac with Bonjour (`_lyracall._tcp`) on the local network and connects over TLS. Cellular is
   never used.
4. CallKit activates the audio session. Only then does the microphone start, with Apple's voice processing (echo
   cancellation and noise suppression), so LYRA doesn't hear itself.
5. Audio travels as 16 kHz mono PCM in 20 ms frames, about 256 kbit/s, which is fine on Wi-Fi.
6. On the Mac, `NetworkSpeechInput` feeds the caller's audio to `SpeechAnalyzer`, and `SilenceEndpointer` decides
   when you've stopped talking. The words go to the same `DialogueSession` and security pipeline as the app. The
   reply is rendered with the chosen Apple voice and streamed back in real time, with captions.
7. If you start talking over LYRA for about 0.3 s, or tap **Interrupt**, LYRA stops mid-sentence and listens.
8. Either side can hang up. Two silent turns in a row, or 20 minutes, end the call politely.

Nothing is recorded. Captions are shown, not saved, and the conversation memory is wiped when the call ends.

**What this isn't:** it isn't a phone call. There is no number, it works only while your iPhone and Mac are on the
same network, and the Mac must be awake with LYRA open and *Answer calls* on.

## Diagram 12: two-way communication architecture

```mermaid
flowchart LR
    subgraph Phone["iPhone"]
        UIC["Call LYRA button<br/>or Phone Recents"]
        CK["CallKit<br/>CXProvider · CXCallController"]
        VP["AVAudioEngine<br/>voice processing: echo cancel"]
        CLI["LYRACallClient"]
        JB["JitterBuffer"]
    end
    subgraph Net["Home network · TLS 1.2 PSK · Bonjour"]
        LINK["CallLink<br/>CallFrame: hello · audio · caption · control"]
    end
    subgraph Mac["Mac running LYRA"]
        EP["LYRAEndpoint<br/>NWListener, one call at a time"]
        NIN["NetworkSpeechInput<br/>SpeechAnalyzer · SilenceEndpointer"]
        VC["VoiceConversation"]
        DS["DialogueSession"]
        GU["Guardian pipeline"]
        FM[("Foundation Models")]
        NOUT["NetworkSpeechOutput<br/>AVSpeechSynthesizer render"]
    end
    PSTN["Telephone number<br/>proposed, needs carrier"]
    PK["PushKit incoming calls<br/>blocked, needs paid program"]

    UIC --> CK --> CLI
    VP -- "16 kHz PCM" --> CLI
    CLI <--> LINK <--> EP
    EP --> NIN --> VC --> DS --> GU
    DS --> FM
    VC --> NOUT --> EP
    LINK -- "audio frames" --> JB --> VP
    PSTN -. proposed .-> EP
    PK -. blocked .-> CK

    classDef blue fill:#DBEAFE,stroke:#2563EB,color:#0B254F,stroke-width:1.5px
    classDef purple fill:#EDE9FE,stroke:#7C3AED,color:#2E1065,stroke-width:1.5px
    classDef amber fill:#FEF3C7,stroke:#D97706,color:#451A03,stroke-width:1.5px
    classDef teal fill:#CCFBF1,stroke:#0D9488,color:#042F2E,stroke-width:1.5px
    classDef slate fill:#E2E8F0,stroke:#475569,color:#0F172A,stroke-width:1.5px
    classDef red fill:#FEE2E2,stroke:#DC2626,color:#450A0A,stroke-width:1.5px
    classDef planned fill:#F8FAFC,stroke:#64748B,color:#334155,stroke-dasharray:6 4
    class UIC,CK,VP blue
    class CLI,EP,JB teal
    class LINK slate
    class NIN,VC,DS,FM,NOUT purple
    class GU amber
    class PSTN planned
    class PK red
```

## Diagram 13: call sequences

The user calls LYRA (built):

```mermaid
sequenceDiagram
    autonumber
    actor U as You
    participant P as LYRA on iPhone
    participant K as CallKit
    participant M as LYRA on Mac
    participant G as Dialogue and Guardian
    U->>P: Tap Call LYRA (or Recents)
    P->>K: CXStartCallAction
    K-->>P: perform start
    P->>M: Bonjour lookup, TLS handshake with pairing key
    alt wrong or missing key
        M--xP: handshake refused
        P->>K: report ended (unanswered)
    else paired
        M-->>P: hello
        P->>K: reportOutgoingCall connected
        K-->>P: audio session active, microphone on
        M-->>P: "Hi, it's LYRA, your AI assistant."
        loop each turn
            U->>P: speaks
            P->>M: audio frames
            M->>G: words after end of speech
            G-->>M: checked reply or action result
            M-->>P: speech frames and caption
        end
        U->>P: Hang up
        P->>M: control hangUp
        P->>K: CXEndCallAction, microphone off
    end
```

LYRA calls you (proposed; blocked on PushKit):

```mermaid
sequenceDiagram
    autonumber
    participant S as Trigger (alarm time, Sentinel, deadline)
    participant M as LYRA on Mac
    participant Pol as ProactiveCallPolicy
    participant A as Apple push service
    participant P as LYRA on iPhone
    actor U as You
    S->>M: something needs you
    M->>Pol: reason, urgency, ledger
    alt off, quiet hours, not urgent, limit, already called or declined before
        Pol-->>M: notify instead, or nothing
    else allowed
        Pol-->>M: call
        M->>A: VoIP push (needs paid program)
        A->>P: wake app, report incoming call
        P->>U: system incoming call screen
        alt answered
            U->>P: Answer
            P->>M: TLS call as above
            M-->>U: introduces itself as an AI, says why it called
        else declined or ignored
            P->>M: declined / unanswered
            M->>Pol: record, no retry today
        end
    end
```

## Diagram 14: call lifecycle

`CallMachine` is a pure function, tested for every path in `CommunicationTests`.

```mermaid
stateDiagram-v2
    direction LR
    [*] --> idle
    idle --> dialing: dial
    idle --> ringing: incomingRing (needs PushKit)
    dialing --> authenticating: transportReady
    dialing --> ended: unreachable / busy / connectTimeout
    ringing --> authenticating: answered
    ringing --> ended: declined / ringTimeout
    authenticating --> active: authenticated
    authenticating --> ended: authenticationFailed / timeout
    active --> ended: localHangUp / remoteHangUp / transportLost / 20 min
    ended --> [*]

    classDef calm fill:#E2E8F0,stroke:#475569,color:#0F172A
    classDef guard fill:#FEF3C7,stroke:#D97706,color:#451A03
    classDef live fill:#DCFCE7,stroke:#16A34A,color:#052E16
    classDef ring fill:#DBEAFE,stroke:#2563EB,color:#0B254F
    classDef stop fill:#FEE2E2,stroke:#DC2626,color:#450A0A
    class idle calm
    class dialing,ringing ring
    class authenticating guard
    class active live
    class ended stop
```

The microphone is allowed only in `active` (`CallMachine.microphoneAllowed`).

## Calling safety

These rules are enforced in code, and the policy is unit-tested:

- **Explicit opt-in.** Answering on the Mac is off until turned on. Proactive calls are off by default
  (`ProactiveCallSettings.enabled = false`).
- **Approved devices only.** TLS pre-shared key from pairing; an unpaired device can't connect, and nothing is said
  to it.
- **Quiet hours, urgency threshold, daily limit (3) and spacing (60 min)** for proactive calls. A wake-up or
  conversation you scheduled yourself isn't held back by urgency or quiet hours.
- **No duplicates and no nagging.** LYRA never calls twice about the same item within a week. After a declined or
  missed call it doesn't call again that day; it sends a notification instead.
- **Clear AI identification.** Every proactive call starts with "it's LYRA, your AI assistant" and the reason.
- **No third-party calls, no caller-ID spoofing, no emergency calls.** LYRA has no way to dial a telephone number
  at all.
- **No recording.** Captions aren't saved; conversation memory is wiped at hang-up. The call ledger, once proactive
  calls exist, keeps only date, reason type and outcome, for 30 days.
- **Credentials stay on the device.** The pairing code is in the Keychain (this device only). Nothing about calls
  is in the repository.

## Research: platform restrictions

**CallKit** shows VoIP calls in the system UI. Apple requires it to be used only for real calls. That is why LYRA
uses it only for a real network audio session with the Mac. An on-device "call" with no remote party would not be
a genuine call, and LYRA doesn't create one.

**PushKit (VoIP push)** is the only supported way to wake an iPhone app for an incoming call while the app isn't
running. iOS requires every VoIP push to be reported to CallKit as a call, so it can't be used for reminders. It
needs the Push Notifications capability, which Apple's free Personal Team signing doesn't provide. **Blocker:** LYRA
can't ring the iPhone until the project has a paid Apple Developer Program membership (99 USD a year).

**FaceTime on the Mac.** macOS has no API for an app to answer a FaceTime call, to read the remote audio
programmatically, or to inject synthesized speech into the call. The workarounds would be UI scripting to press
Answer and a virtual audio device to inject speech. They would be fragile, would need an extra Apple Account for a
separate identity, and would bypass FaceTime's design. LYRA doesn't use them.

**Contacts and the Phone keypad.** The Phone app dials telephone numbers and FaceTime identities. A third-party app
can appear in Recents (as LYRA does through CallKit) and be called back from there. Dialling an app-specific handle
from the keypad would need either a real number or the default-calling-app entitlement, which Apple grants
separately.

**The Mac as the endpoint** keeps intelligence and speech on your own hardware. When the Mac is asleep, offline, or
LYRA is closed, the iPhone shows "LYRA's Mac didn't answer" within 10 seconds. Nothing is queued or retried.

## Research: a real phone number

A number that any phone can dial needs a telephone carrier that connects the public phone network (PSTN) to
software. No Apple-only or offline option provides one.

| Option | Gives a dialable number? | Cost (list prices, Dec 2026, US) | What it needs | Privacy |
|---|---|---|---|---|
| LYRA local call (built) | No | Free | Same Wi-Fi, Mac awake | Stays on your network |
| FaceTime identity on the Mac | No (an Apple Account handle) | Free | Separate Apple Account; no supported automation | Apple relays the call |
| SIP trunk (for example Telnyx) + SIP client on the Mac | **Yes** | About $1.00 a month per number, about $0.0032 a minute inbound, plus about $1.50 a month if emergency-calling registration is required | Carrier account, SIP registration from the Mac (outbound, so no public server is needed), a SIP/RTP stack | The carrier carries call audio and metadata; the speech processing stays on the Mac |
| Programmable voice (for example Twilio) | **Yes** | About $1.15 a month per number, plus per-minute and platform fees | Carrier account and a public webhook or media stream | Audio streams through the provider's cloud |
| Carrier eSIM or second line | Yes, but a phone line, not software | Monthly plan | A second device; can't be answered by software on iOS | Normal carrier |

The SIP trunk is the cheapest route that keeps intelligence local. LYRA would register to the carrier from the Mac
and receive calls on the number. The audio would then go through the same `VoiceConversation` pipeline as today.
It needs:
- a SIP and RTP implementation on the Mac (a third-party library or a substantial amount of new code),
- a paid carrier account,
- a decision on emergency-calling registration rules.

**None of this has been set up.** No number has been purchased, no account registered and no server exposed. It
needs the maintainer's approval of the provider, the cost and the dependency first.

Sources: Apple's CallKit, PushKit and Network framework documentation, Apple's peer-to-peer TLS-PSK networking
sample, Apple Developer Forums answers on Personal Team capabilities, and Telnyx's published number and SIP pricing
pages, including their Twilio comparison. Checked 2026-12-13.
