# Communication: calling LYRA

The goal is to talk to LYRA the way you would talk to a person on a call. You call, LYRA answers, you have a
two-way conversation, and you hang up. When something genuinely needs you, LYRA should be able to reach out. This
document covers:
- what is built and how it was tested,
- what is still unverified,
- what Apple's platforms allow,
- what a real phone number would take.

Calls are kept separate from alarms and ordinary notifications. A LYRA alarm says it is an alarm. A request to call
says it is a request. Neither is ever shown as a ringing call.

## Status

| Capability | Status |
|---|---|
| Call LYRA from the iPhone (CallKit) to LYRA on your Mac, over your home network | **Built.** Network path, encryption and conversation verified between the iOS Simulator and the Mac app (below). Not yet run on the physical iPhone, which is waiting for the developer profile to be trusted |
| Two-way conversation: speech recognition, Foundation Models, Guardian, speech | **Verified end to end** with recorded questions played into the call |
| Interrupt (barge-in), mute, hang up | Built. Hang-up verified. Interrupt and mute need the iPhone |
| Call back from Phone → Recents | Built (`INStartCallIntent`); needs the iPhone |
| Unpaired devices refused | **Verified** (wrong code refused during the TLS handshake; repeated failures throttled) |
| Mac unavailable, connection lost | **Verified** (clear messages within 10 s and 0.4 s respectively) |
| LYRA asks you to call (notification with **Call LYRA**) | Built: policy unit-tested, purpose greeting verified. Notifications need the iPhone |
| LYRA rings your iPhone like a phone call | Through the **telephone line**: an ordinary phone call to your number, so no PushKit and no paid Apple membership. **Built and tested against a simulated carrier; not yet connected to a real one** |
| A real phone number for LYRA (call it from the Phone app anywhere; LYRA calls your phone) | **Built, not live.** SIP over TLS, SRTP audio, digest login, caller verification, dialing policy, Mac settings and proactive triggers are implemented and tested against a simulated carrier. Carrier TLS checked against voip.ms and Telnyx with handshake-only probes. A live call needs a carrier account and your approval ([below](#telephone-line-a-real-number-for-lyra)) |
| FaceTime identity for LYRA | **Not possible** in a supported way (see research) |

## How a LYRA call works

You pair once. The Mac shows a 20-character code (31 possible characters per position, about 99 bits), and you type
it on the iPhone. Both devices keep it in the Keychain, on that device only. It is stretched with HKDF-SHA256 into
a 256-bit pre-shared key.

1. You tap **Call LYRA** (Assistant toolbar, You → Calls, or Phone → Recents). CallKit starts an outgoing call, so
   it shows on the lock screen and in Recents and uses the normal audio routes.
2. The iPhone finds the Mac with Bonjour (`_lyracall._tcp`) on the local network. Cellular is never used.
3. TLS 1.2 with `TLS_ECDHE_PSK_WITH_CHACHA20_POLY1305_SHA256`: the pairing key authenticates both sides, and a
   fresh elliptic-curve exchange per call gives forward secrecy. Both sides drop a connection that negotiated any
   other suite.
4. CallKit activates the audio session. Only then does the microphone start, with Apple's voice processing (echo
   cancellation and noise suppression).
5. Audio travels as 16 kHz mono 16-bit PCM in 20 ms frames, about 256 kbit/s. A jitter buffer holds 40 ms to
   reorder late frames.
6. On the Mac, the caller's audio feeds `SpeechAnalyzer`, and `SilenceEndpointer` ends the turn after 1.2 s of
   quiet. The words go through the same `DialogueSession`, Guardian pipeline and Foundation Models as the app.
   The reply is rendered with the chosen voice, streamed in real time, and captioned.
7. Speaking over LYRA for about 0.3 s, or tapping **Interrupt**, stops LYRA mid-sentence.
8. Either side hangs up. Two silent turns, or 20 minutes, end the call politely.

Nothing is recorded. Captions are shown, not saved, and the conversation memory is wiped at hang-up.

**Diagnostic log.** Both the release and debug builds write call events to Apple's unified log (subsystem
`app.lyra`, category `calls`). The events are:
- call states,
- frame counts,
- speech render timings,
- system error codes such as "unknown PSK identity" or "connection reset".

Never logged: words, captions, audio, names, phone numbers or network addresses.

- **Info entries** (most of them) are kept only in memory by the system. They appear in Console while you watch,
  and are lost unless a diagnostic collection (for example a sysdiagnose) happens at the time.
- **Two error entries** ("CallKit refused the call", "weaker TLS suite negotiated") are written to the system's
  log store. iOS and macOS delete them on their own schedule, typically within days.

LYRA has no log file of its own and sends no logs anywhere. Reply-latency logging and recorded-question playback
exist only in DEBUG Simulator builds.

## What was tested, and how

The iPhone app can't run its call on this Mac's Simulator through CallKit: Apple's Simulator refuses CallKit
transactions (error `requesttransaction` code 1). So a DEBUG-only Simulator path connects without CallKit and
without a microphone. It uses the same discovery, TLS, framing, endpoint and conversation code. Recorded questions,
generated with macOS `say` at 16 kHz, are played into the call as if spoken. Both apps log privacy-safe events.

Measured on 13 December 2026, Simulator and Mac app on one M-series MacBook:

| Check | Result |
|---|---|
| Dial → TLS → active | 160–280 ms over 10 calls |
| LYRA's greeting (3.9 s of speech) rendered | 170–820 ms (mostly 200–340 ms) |
| Audio frames delivered | 198 of 198 on every complete greeting; no loss on loopback |
| Schedule question ("What's on my schedule today?"), no model | First reply audio **1.4 s** after the caller stopped (1.2 s of that is the end-of-speech wait) |
| General question (one Foundation Models call) | First reply audio **2.0 s** after the caller stopped |
| Recognition | Schedule question correct. "Give me one tip for studying for a maths exam" heard as "…a math set"; the answer was still on topic |
| Three calls in a row | All connected and ended cleanly on both sides |
| Wrong pairing code | Refused at the handshake ("unknown PSK identity"); the endpoint counted the failure |
| Mac endpoint not running | "LYRA's Mac didn't answer" after 10 s |
| Mac killed mid-call | iPhone ended the call as *connection lost* within 0.4 s |
| Plain-PSK downgrade (`scripts/check-call-tls.swift`) | Dropped before any data |
| Request-to-call greeting | "Hi, it's LYRA, your AI assistant. Thanks for calling. I wanted to talk because there's news about a job application." |

**Telephone-quality audio** (13 December 2026). The same questions were converted to 8 kHz μ-law, as a phone
line carries them, and back to 16 kHz:
- recognition was correct for both, including "maths exam", which the wideband test had misheard;
- the reply to the schedule question started 1.4 s after the speaker stopped, and the model-backed answer 3.5 s
  after.

A third question, "Remind me to call the dentist tomorrow at nine", exposed a bug. The model answered by reciting
the earlier sample schedule without its "sample data" label. Now:
- reminder requests get a fixed, honest answer without the model,
- model replies that list schedule times are replaced,
- re-tested in a call, LYRA said adding reminders by voice isn't built yet and pointed to Home → Tasks.

Bugs these tests found, all fixed and committed:
- **End of speech was never detected when the caller started talking in the first frame.** The voice became the
  noise floor, so every turn ran to the 15 s limit. The same fix applies to the in-app microphone, with a
  regression test.
- **The Mac stayed "in a call" after a hang-up.** The recognition results stream never ended without audio. The
  speech input now closes on hang-up, and the results get a 2 s grace period.
- **A muted iPhone sent nothing, which stalled end-of-speech detection.** It now sends silence.
- **Remote hang-up, lost connection and an unreachable Mac were mislabelled.** They are now reported separately.

**Not yet verified:**
- the physical iPhone,
- CallKit UI and Recents,
- echo cancellation with a real speaker and microphone,
- barge-in by voice,
- mute,
- Wi-Fi latency between two devices,
- battery and thermal behaviour during a call,
- the Mac asleep.

Sleeping this Mac would disrupt the session, so it wasn't done. When a Mac sleeps, its listener stops answering,
which is the same path as the "not running" test above.

## Security audit

| Area | Finding | Status |
|---|---|---|
| Authentication | Only a device with the pairing key completes TLS. The key is derived with HKDF; the identity is a hash of it, never the code | OK |
| Code strength | 20 characters from a 31-letter alphabet ≈ 99 bits. Brute-forcing the handshake offline or online is infeasible | OK |
| Forward secrecy | Was plain PSK (none). Changed to ECDHE-PSK | Fixed |
| Downgrade | Offering one suite didn't stop a plain-PSK client: the server negotiated `0x00A8`. Both sides now check the negotiated suite and drop anything else before data flows | Fixed, scripted check |
| Replay | TLS record sequence numbers and per-connection keys reject replayed or reordered records; a recorded session can't be replayed into a new one | OK (TLS) |
| Unauthorized attempts | `HandshakeThrottle`: 5 failures in a minute pause the endpoint for two minutes | Added, unit-tested |
| Busy endpoint | One call at a time; a second caller gets a hang-up after authenticating, and nothing if it can't | OK |
| Untrusted input | Frames are length-checked (16 KB limit), malformed frames end the call, caller names are cleaned, and purpose values must be known kinds | OK, unit-tested |
| Credential storage | Keychain, `AfterFirstUnlockThisDeviceOnly`; not synced, not in the repository | OK |
| Exposure | Local network only; cellular prohibited; no port forwarding, relay or public server | OK |
| Logs | States, counts, timings and system error codes only, never words, audio, numbers or addresses. Info entries stay in memory; two error entries go to the system log store under its normal retention | OK, documented above |
| Telephone callers | Caller ID can be forged, so it is only a claim. Only the approved number is answered; anyone else gets a 603 decline. Nothing personal is said until the spoken passphrase matches: PBKDF2-SHA256, 600,000 iterations, 16-byte random salt, constant-time comparison, three tries a call, and five failures in an hour pause checks for an hour | Built, tested (simulated carrier) |
| Telephone dialing | LYRA dials only the one approved number. Emergency and service codes (911, 988, 411…) and star codes are refused | Built, tested |
| Telephone signaling | SIP over TLS only (TLS 1.2 minimum), certificate checked against system roots for the carrier's host name, no override. Registration goes outward from the Mac, so no ports are opened. Forward secrecy required by default | Built; certificate validation confirmed against toronto1.voip.ms and sip.telnyx.com (handshake only) |
| Telephone audio | SRTP AES_CM_128_HMAC_SHA1_80 (RFC 3711) with SDES keys (RFC 4568); fresh random key per call; 80-bit authentication tag checked in constant time before decryption; 64-packet replay window; plain RTP offers and answers refused (no downgrade); re-INVITEs refused. Encrypted only between the Mac and the carrier: **not end-to-end**, the carrier and the telephone network can hear the call | Built; RFC 3711 vectors and an independent OpenSSL/Python implementation agree |
| Telephone credentials | SIP password, carrier settings and passphrase hash in the Keychain (`AfterFirstUnlockThisDeviceOnly`), never in UserDefaults, files or logs. Descriptions of credentials and keys are redacted | Built |
| Voicemail privacy | If nobody speaks after LYRA's call is answered, LYRA hangs up without a message. The opening says only the kind of reason, never details | Built, tested |
| Remaining risk | Anyone who learns the pairing code and is on the same network could call the Mac and talk to LYRA. Replace the code from the Mac if it leaks. Actions still go through the Guardian, and destructive ones aren't available | Documented |

## Diagram 12: calling architecture and trust boundaries

```mermaid
flowchart LR
    subgraph TB1["Trust boundary: your iPhone"]
        UIC["Call LYRA<br/>button, Recents, request notification"]
        CK["CallKit"]
        VP["Audio engine<br/>voice processing"]
        CLI["LYRACallClient"]
        KC1[("Keychain<br/>pairing key")]
    end
    subgraph TB2["Trust boundary: home network, TLS ECDHE-PSK"]
        LINK["CallLink frames<br/>purpose · hello · audio · caption · control"]
    end
    subgraph TB3["Trust boundary: your Mac"]
        EP["LYRAEndpoint<br/>one call · throttle"]
        KC2[("Keychain<br/>pairing key")]
        NIN["NetworkSpeechInput"]
        VC["VoiceConversation"]
        GU["Guardian pipeline"]
        FM[("Foundation Models")]
        NOUT["NetworkSpeechOutput"]
    end
    PSTN["Phone number via SIP carrier<br/>PLANNED, needs approval"]
    PK["PushKit ringing<br/>BLOCKED, paid program"]

    UIC --> CK --> CLI
    VP --> CLI
    KC1 -.-> CLI
    CLI <--> LINK <--> EP
    KC2 -.-> EP
    EP --> NIN --> VC --> GU
    VC --> FM
    VC --> NOUT --> EP
    PSTN -. planned .-> EP
    PK -. blocked .-> CK

    classDef blue fill:#DBEAFE,stroke:#2563EB,color:#0B254F,stroke-width:1.5px
    classDef purple fill:#EDE9FE,stroke:#7C3AED,color:#2E1065,stroke-width:1.5px
    classDef amber fill:#FEF3C7,stroke:#D97706,color:#451A03,stroke-width:1.5px
    classDef teal fill:#CCFBF1,stroke:#0D9488,color:#042F2E,stroke-width:1.5px
    classDef rose fill:#FFE4E6,stroke:#E11D48,color:#4C0519,stroke-width:1.5px
    classDef slate fill:#E2E8F0,stroke:#475569,color:#0F172A,stroke-width:1.5px
    classDef red fill:#FEE2E2,stroke:#DC2626,color:#450A0A,stroke-width:1.5px,stroke-dasharray:6 4
    classDef planned fill:#F8FAFC,stroke:#64748B,color:#334155,stroke-dasharray:6 4
    class UIC,CK,VP blue
    class CLI,EP teal
    class LINK slate
    class NIN,VC,FM,NOUT purple
    class GU amber
    class KC1,KC2 rose
    class PSTN planned
    class PK red
```

## Diagram 13: outgoing call (you call LYRA)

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
    P->>M: Bonjour, TLS handshake with pairing key
    alt wrong key, or Mac not there
        M--xP: refused / no answer within 10 s
        P->>K: report ended
    else paired
        P->>M: purpose (if LYRA asked), hello
        P->>K: connected, audio session on, microphone on
        M-->>P: greeting audio and caption
        loop each turn
            U->>P: speaks
            P->>M: 20 ms audio frames
            M->>G: words after 1.2 s of quiet
            G-->>M: checked reply or action result
            M-->>P: reply audio and caption
        end
        U->>P: Hang up
        P->>M: hangUp
        P->>K: end, microphone off
    end
```

## Diagram 14: incoming (LYRA reaches out)

What is built is a request to call. Real ringing is planned behind PushKit.

```mermaid
sequenceDiagram
    autonumber
    participant S as Sentinel (Shortcuts message check)
    participant Pol as ProactiveCallPolicy
    participant N as Notification
    actor U as You
    participant P as LYRA on iPhone
    participant M as LYRA on Mac
    S->>Pol: important news, urgency, item key
    alt off, quiet hours, not urgent enough, limit, already asked, dismissed today
        Pol-->>S: ordinary notification or nothing
    else allowed
        Pol->>N: "LYRA would like to talk" with Call LYRA and Stop LYRA calls
        alt Call LYRA
            U->>P: tap
            P->>M: genuine CallKit call, purpose = job news
            M-->>U: "Hi, it's LYRA, your AI assistant… I wanted to talk because…"
        else Stop LYRA calls
            U->>P: tap: all asks off at once
        else dismissed
            P->>Pol: record, no more asks today
        end
    end
    Note over Pol,P: Planned: with PushKit, the Mac could ring the iPhone as a real incoming call
```

## Diagram 15: audio processing

```mermaid
flowchart LR
    subgraph Phone["iPhone"]
        MIC["Microphone"] --> AEC["Voice processing<br/>echo cancel, noise suppression"] --> RS1["Resample to 16 kHz Int16"] --> FR1["20 ms frames<br/>silence while muted"]
        JB["Jitter buffer<br/>40 ms"] --> PL["Player node"] --> SPK["Speaker or AirPods"]
    end
    subgraph Mac["Mac"]
        BI["Barge-in check<br/>15 loud frames while LYRA speaks"]
        RS2["Resample for SpeechAnalyzer"] --> SA["SpeechAnalyzer<br/>on device"]
        EPD["SilenceEndpointer<br/>1.2 s quiet"]
        TTS["AVSpeechSynthesizer<br/>render to 16 kHz"] --> PACE["Real-time pacing<br/>20 ms per frame"]
    end
    FR1 -- encrypted --> BI
    BI --> RS2
    BI --> EPD
    EPD -. ends turn .-> SA
    PACE -- encrypted --> JB

    classDef blue fill:#DBEAFE,stroke:#2563EB,color:#0B254F,stroke-width:1.5px
    classDef purple fill:#EDE9FE,stroke:#7C3AED,color:#2E1065,stroke-width:1.5px
    classDef slate fill:#E2E8F0,stroke:#475569,color:#0F172A,stroke-width:1.5px
    class MIC,SPK,AEC blue
    class RS1,FR1,JB,PL,RS2,PACE slate
    class BI,SA,EPD,TTS purple
```

## Diagram 16: authentication and pairing

```mermaid
sequenceDiagram
    autonumber
    actor U as You
    participant Mac as LYRA on Mac
    participant KM as Mac Keychain
    participant Ph as LYRA on iPhone
    participant KP as iPhone Keychain
    U->>Mac: Create a pairing code
    Mac->>KM: store code (this device only)
    Mac-->>U: shows XXXXX-XXXXX-XXXXX-XXXXX
    U->>Ph: types the code
    Ph->>KP: store code (this device only)
    Note over Mac,Ph: Each call: key = HKDF-SHA256(code), identity = hash of key
    Ph->>Mac: ClientHello, PSK identity, ECDHE share
    Mac-->>Ph: ServerHello, ECDHE share, Finished (proves key)
    Ph->>Mac: Finished (proves key)
    Mac->>Mac: negotiated suite is 0xCCAC? else drop
    Ph->>Ph: negotiated suite is 0xCCAC? else drop
    Note over Mac: 5 failed handshakes in 60 s, refuse all for 120 s
    U->>Mac: New code: old iPhone pairing stops working at once
```

## Diagram 17: call lifecycle

`CallMachine` is a pure function, tested for every path.

```mermaid
stateDiagram-v2
    direction LR
    [*] --> idle
    idle --> dialing: dial
    idle --> ringing: incomingRing (planned, PushKit)
    dialing --> authenticating: transportReady
    dialing --> ended: unreachable / busy / 10 s
    ringing --> authenticating: answered
    ringing --> ended: declined / 30 s
    authenticating --> active: authenticated
    authenticating --> ended: authenticationFailed / 10 s
    active --> ended: hang up / remote hang up / connection lost / 20 min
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

## Diagram 18: proactive calling policy

```mermaid
flowchart TB
    R["Reason: kind, urgency, item key"] --> E{"Calls from LYRA on?"}
    E -- no --> S1["Nothing"]
    E -- yes --> P{"Mac paired?"}
    P -- no --> N1["Ordinary notification"]
    P -- yes --> D{"Asked about this item<br/>in the last 7 days?"}
    D -- yes --> S2["Nothing"]
    D -- no --> U{"Scheduled by you<br/>(wake-up, set time)?"}
    U -- yes --> L
    U -- no --> T{"Urgent enough?"}
    T -- no --> N2["Ordinary notification"]
    T -- yes --> Q{"Quiet hours?"}
    Q -- yes --> N3["Ordinary notification"]
    Q -- no --> M{"Dismissed or missed<br/>one today?"}
    M -- yes --> N4["Ordinary notification"]
    M -- no --> L{"Under daily limit<br/>and 60 min since last?"}
    L -- no --> N5["Ordinary notification"]
    L -- yes --> C["Ask to call<br/>(built)"]
    C -. planned .-> RING["Ring the iPhone<br/>needs PushKit"]

    classDef amber fill:#FEF3C7,stroke:#D97706,color:#451A03,stroke-width:1.5px
    classDef green fill:#DCFCE7,stroke:#16A34A,color:#052E16,stroke-width:1.5px
    classDef slate fill:#E2E8F0,stroke:#475569,color:#0F172A,stroke-width:1.5px
    classDef planned fill:#F8FAFC,stroke:#64748B,color:#334155,stroke-dasharray:6 4
    class E,P,D,U,T,Q,M,L amber
    class C green
    class R,S1,S2,N1,N2,N3,N4,N5 slate
    class RING planned
```

Colours: blue presentation and devices, purple intelligence and speech, amber security and policy, teal services,
rose storage, slate runtime and transport, green success, red blocked. A dashed outline means planned or not
available.

## Telephone line: a real number for LYRA

This is the only way to get all three things you asked for:
- save LYRA as a contact,
- call it from the normal Phone app anywhere,
- have LYRA call your phone.

### Diagram 19: telephone line architecture (built; carrier connection not live)

```mermaid
flowchart LR
    subgraph You["Your iPhone, anywhere"]
        PH["Phone app<br/>contact 'LYRA'"]
        REL["LYRA app<br/>career news → ask Mac to call<br/>BUILT"]
    end
    PSTN["Public telephone network<br/>NOT encrypted"]
    subgraph Carrier["SIP carrier (Canada) · NOT CONNECTED, needs approval"]
        DID["LYRA's Ontario number"]
        REG["SIP registrar"]
    end
    subgraph Mac["Your Mac, awake, LYRA open · no inbound ports"]
        KC[("Keychain<br/>SIP password · settings<br/>passphrase hash")]
        TS["TelephoneService<br/>TLS 1.2+ · system trust<br/>forward secrecy required<br/>BUILT"]
        LINE["TelephoneLine<br/>registration · one call<br/>passphrase · callback · opt-out<br/>BUILT, simulated carrier"]
        MED["SRTP AES-CM-128 / HMAC-SHA1-80<br/>μ-law 8 kHz ↔ 16 kHz<br/>BUILT"]
        VC["Voice processing<br/>speech recognition · dialogue<br/>Apple voice (Nicole PLANNED)"]
        TRIG["Event triggers<br/>appointments · urgent reminders<br/>daily call · iPhone relay<br/>BUILT, off by default"]
        POL["ProactiveCallPolicy<br/>quiet hours · urgency · limits<br/>dial policy: your number only"]
    end
    PH <--> PSTN <--> DID
    DID --- REG
    REG <-- "SIP over TLS, opened by the Mac" --> TS
    DID <-. "SRTP (Mac ↔ carrier only)" .-> MED
    KC --> TS
    TS <--> LINE
    LINE --> MED <--> VC
    REL -- "paired TLS-PSK link" --> TRIG
    TRIG --> POL --> LINE

    classDef planned fill:#F8FAFC,stroke:#64748B,color:#334155,stroke-dasharray:6 4
    classDef teal fill:#CCFBF1,stroke:#0D9488,color:#042F2E,stroke-width:1.5px
    classDef amber fill:#FEF3C7,stroke:#D97706,color:#451A03,stroke-width:1.5px
    classDef blue fill:#DBEAFE,stroke:#2563EB,color:#0B254F,stroke-width:1.5px
    classDef purple fill:#EDE9FE,stroke:#7C3AED,color:#2E1065,stroke-width:1.5px
    classDef rose fill:#FFE4E6,stroke:#E11D48,color:#4C0519,stroke-width:1.5px
    class PSTN,DID,REG planned
    class TS,LINE,MED,TRIG teal
    class POL amber
    class PH,REL blue
    class VC purple
    class KC rose
```

**Your questions, answered for this architecture:**

| Question | Answer |
|---|---|
| Genuine telephone number? | Yes, a Canadian number from the carrier, for example in an Ontario area code |
| Call it from the Phone app away from home? | Yes. It's an ordinary phone call; the carrier sends it to your Mac over the internet |
| Can LYRA call you? | Yes, an ordinary incoming phone call to your approved number, showing LYRA's number. Save it as a contact named LYRA |
| Answer while the iPhone is locked? | Yes. It's a normal carrier call, so iOS rings it like any call |
| Paid Apple Developer membership or PushKit? | **No.** The iPhone side is the built-in Phone app. PushKit is only needed for ringing *inside the LYRA app* |
| Mac must be awake? | Yes, with LYRA open. Otherwise the carrier sends callers to voicemail (configurable) and LYRA can't call out |
| Public ports exposed? | No. The Mac registers outward over TLS and keeps that connection open (keep-alive every 30 s); calls arrive over it. The Mac sends the first audio packet from its media port (symmetric RTP), which opens the router's mapping for the carrier's replies. voip.ms supports this with its sub-account NAT setting; confirm on the first live call |
| Can local Foundation Models and speech handle it? | Yes in tests: telephone-quality questions were recognised correctly, with replies starting 1.4–3.5 s after the caller stopped speaking (Simulator ↔ Mac). The telephone line itself adds network delay |
| One provider for both directions? | Yes. voip.ms and Telnyx both sell numbers that receive calls and make calls showing that number |

**What's built and how it's verified:**

| Part | Verified by |
|---|---|
| SIP parsing, framing, digest login (MD5, SHA-256), registration and refresh, calls both ways, cancel, busy, repeated INVITEs | Automated tests against a simulated carrier that exchanges real encoded messages; RFC 2617/7616 vectors |
| SRTP and SDES | RFC 3711 B.2/B.3 vectors; packets computed independently with OpenSSL and Python; tamper, wrong-key, replay and wrap tests |
| TelephoneLine: verification, skip, lockout across calls, voicemail handling, callback context, spoken opt-out | Automated tests |
| Proactive triggers and the iPhone → Mac relay frames | Automated tests (selection logic and frame decoding); the relay path itself is not yet run on devices |
| Mac TelephoneService: TLS connection, SRTP socket, call loop, Settings screen, reconnection with backoff | Builds; carrier TLS handshake checked with `scripts/check-carrier-tls.swift`. **Not run against a carrier** |
| Live calls, NAT behaviour, carrier audio quality | **Not verified**: needs an approved account |

**Before the first live call:** approve the provider and cost; on voip.ms, create a sub-account with Encrypted SIP
Traffic on, NAT on, G.711u allowed, and LYRA's number routed to it; decide on forward secrecy (next section);
then enter the account in LYRA → Settings → Calls on the Mac.

### voip.ms compatibility (checked 13 December 2026)

| Item | Finding | LYRA |
|---|---|---|
| TLS port and servers | TLS on 5061; Toronto servers toronto1–toronto10.voip.ms, Montreal montreal1–10 | Default port 5061; enter for example `toronto1.voip.ms` |
| Certificate | Let's Encrypt, valid for all those names; **verified** with LYRA's own TLS settings | Passes system trust, no override needed |
| TLS version and key exchange | **TLS 1.2 only, RSA key exchange only** (suite 0x009D measured; ECDHE, DHE and TLS 1.3 refused) | LYRA refuses by default (forward secrecy required). Accepting it means a future leak of voip.ms's server key could decrypt recorded signaling, including the SRTP keys |
| SRTP | Per sub-account "Encrypted SIP Traffic"; once on, plain SIP is refused; SDES key exchange | Matches: SDES, SRTP mandatory. The exact suites offered aren't published; LYRA uses AES_CM_128_HMAC_SHA1_80 and skips _32 lines |
| Codecs | G.711u available | LYRA uses G.711u (PCMU) only |
| Caller ID | Outgoing caller ID set per sub-account; incoming as 10 or 11 digits | Both forms parsed; caller ID treated as a claim |
| Registration refresh, recovery | Standard SIP registration | Refresh at 80% of the granted time; reconnect with backoff 30 s → 10 min |
| AI calls | The [acceptable-use policy](https://voip.ms/acceptable-use-policy) bars unsolicited bulk communications including robocalls, and flags high-volume automated traffic with short calls or a low answer rate. Nothing found about an assistant calling its own account holder | LYRA calls only the owner's approved number, at most a few times a day; low volume. Read the current policy before approval |

**Telnyx comparison:** sip.telnyx.com negotiated TLS 1.3 with forward secrecy and a publicly trusted certificate,
so it works with LYRA's default settings. Its Canadian rates and fees need confirming in its portal (see the cost
table below).

### Diagram 20: you call LYRA's number (built; carrier not live)

```mermaid
sequenceDiagram
    autonumber
    actor U as You (Phone app)
    participant C as Carrier (NOT CONNECTED)
    participant M as LYRA on Mac
    participant V as Voice conversation
    Note over M,C: The Mac keeps a TLS registration open (outbound)
    U->>C: dial LYRA's number
    C->>M: INVITE (caller ID = your number, a claim)
    alt any other number or hidden
        M-->>C: 603 Decline (nothing said)
    else your approved number
        M-->>C: 100 Trying, 180 Ringing, 200 OK (μ-law)
        M->>V: "Hi, it's LYRA, your AI assistant. Please say your passphrase."
        U->>V: passphrase
        alt matches (3 tries)
            V-->>U: personal answers allowed (schedule, reminders, news)
        else no match
            V-->>U: "I can't verify you on this call…" then BYE
        end
        U->>C: hang up
        C->>M: BYE, 200 OK
    end
```

### Diagram 21: LYRA calls you (built; carrier not live)

```mermaid
sequenceDiagram
    autonumber
    participant S as Trigger (important news, your wake-up time)
    participant P as ProactiveCallPolicy + dial policy
    participant M as LYRA on Mac
    participant C as Carrier (NOT CONNECTED)
    actor U as You (iPhone, can be locked)
    S->>P: reason, urgency, item key
    alt off, quiet hours, not urgent, limit, repeat, dismissed today
        P-->>S: notification or nothing
    else allowed
        P->>M: call the approved number only
        M->>C: INVITE (digest login), caller ID = LYRA's number
        C->>U: ordinary phone call from "LYRA"
        alt answered
            M->>U: "Hi Sam, it's LYRA, your AI assistant. I'm calling because there's news about a job application. Please say your passphrase…"
            U->>M: passphrase, then a normal conversation
        else declined / no answer / voicemail
            M->>C: CANCEL or BYE (no message left)
            M->>P: record missed: no retry today, notification instead
        end
    end
```

### Canadian providers (checked 13 December 2026)

Prices are list prices in **US dollars** from the providers' public pages and help articles. Several pages
disagree, so every figure must be confirmed in the provider's portal before approval. Nothing has been bought and
no account exists.

| | **voip.ms** (Montreal) | **Telnyx** | **Twilio** |
|---|---|---|---|
| Ontario numbers | Yes (Ontario and Quebec locations listed) | Yes (437 Toronto and 289 Hamilton listed) | Yes (Canadian local numbers) |
| Number per month | $0.85–$1.10 (pages differ; new Ontario locations $0.99 per a support note) | $1.00 | $1.15 |
| Incoming per minute | ~$0.01 (per-minute plan) | From ~$0.0032 (general starting rate; Canada to confirm); a third-party listing says $0.0075 | $0.0085 |
| Outgoing per minute (to Canada) | ~$0.01 (rate by destination) | ~$0.005–$0.009 (to confirm) | ~$0.014 (US figure; Canada to confirm) |
| 911 | $1.50/month + $1.50 once, when activated | Not confirmed | $0.75/month per number |
| Other fees | None found | Optional channel billing ($12/month for 10 channels) instead of per-minute inbound; the per-minute option has no channel fee (**confirm**) | Voice AI features cost extra |
| Currency and tax | USD plus Canadian sales tax (in Ontario, 13% HST); tax ID rules for BC, MB and SK only | USD; Canadian tax handling not confirmed | USD; Canadian tax handling not confirmed |
| Minimum funding | $15 USD first deposit; unused balance refundable within 90 days | Not confirmed | Not confirmed |
| Verification | Compliance review of new accounts; may ask for government ID | Canadian local numbers need no documents per its table, but account-level identity verification may be required | Not confirmed |
| Calls both ways on one number | Yes | Yes | Yes |
| SIP registration from the Mac (no open ports) | Yes, standard SIP registration | Yes, credential-based SIP connection | Possible with SIP Domains; the usual design needs a public webhook |
| Encrypted signaling and media | TLS + SRTP per sub-account; TLS has **no forward secrecy** (measured) | TLS 1.3 with forward secrecy (measured); SRTP supported | Supported |

**Estimated monthly cost.** Assumptions: half the minutes incoming and half outgoing, voip.ms at $1.10 a number and
$0.01 a minute, 13% HST.

| Minutes a month | Without 911 | With 911 ($1.50/month) | In CAD at an *assumed* 1.40 CAD/USD |
|---|---|---|---|
| 30 | $1.58 | $3.28 | $2.21 / $4.59 |
| 100 | $2.37 | $4.07 | $3.32 / $5.70 |
| 300 | $4.63 | $6.33 | $6.48 / $8.86 |

Telnyx at its general listed rates would be a little cheaper per minute ($1.13 / $1.43 / $2.28 before 911 and
tax), if those rates apply to Canadian numbers. Twilio: about $1.49 / $2.28 / $4.53 before 911 and tax, plus
$0.75/month for a registered emergency address.

**Recommendation: voip.ms.**
- It is a Canadian company with Ontario numbers.
- It is the cheapest at low use, with no channel fees.
- It supports standard SIP registration from the Mac, and encrypted signaling and media are offered.
- First-time cost: the $15 USD deposit (it pays for months of use) and the 911 activation fee if required.

Canadian rules may require 911 service on a number that can make calls. LYRA itself will never dial 911.

Sources:
- voip.ms: [service costs](https://wiki.voip.ms/article/Service_Cost), [FAQ](https://wiki.voip.ms/article/FAQ),
  [finances](https://wiki.voip.ms/article/Finances), [Ontario note](https://main.voip.ms/?p=12947)
- Telnyx: [Canada numbers](https://telnyx.com/phone-numbers/canada), [Canada pricing](https://telnyx.com/pricing/numbers/ca),
  [Elastic SIP pricing](https://telnyx.com/pricing/elastic-sip),
  [required documents](https://support.telnyx.com/en/articles/5469551-international-numbers-required-documents)
- Twilio: [Canada voice pricing](https://www.twilio.com/en-us/voice/pricing/ca)

## Research: what each option really gives you

| Option | Real phone number? | Works away from home? | LYRA can start calls? | Answer on a locked iPhone? | Mac must be awake? | Cost | Apple Developer need | Privacy and security |
|---|---|---|---|---|---|---|---|---|
| **LYRA local call** (built) | No | No, same Wi-Fi only | It can ask you to call (notification). It can't ring | You place the call; CallKit works on the lock screen | Yes, with LYRA open | Free | Free Personal Team works | Stays on your network; end-to-end encrypted between your devices |
| Local call + PushKit | No | No (unless remote access is added) | **Yes**, it rings like a call | **Yes** | Yes | 99 USD/year | **Paid Developer Program** (Push Notifications, VoIP push) | Apple's push service carries only a wake-up signal; audio stays local |
| Local call + remote access (for example a self-hosted VPN or a relay) | No | **Yes** | With PushKit, yes | With PushKit, yes | Yes | Free to a few dollars a month | Paid program for ringing | Needs an approved design. A VPN keeps the Mac closed to the internet; port forwarding is not acceptable |
| **FaceTime Audio** with a separate Apple Account on the Mac | No (an Apple Account handle) | Yes | No supported API | Yes (FaceTime) | Yes | Free | None | No supported way for an app to answer, hear or speak in FaceTime. Workarounds (UI scripting, virtual audio devices) are fragile and against how FaceTime is meant to be used. Not pursued |
| **SIP number** from a carrier (for example Telnyx) + SIP client on the Mac | **Yes** | **Yes** | **Yes**, it can call your number | **Yes**, as an ordinary phone call | Yes (or the call fails over to voicemail if set up) | About $1.00/month per number, about $0.0032–0.0035/min inbound, about $0.005/min outbound; about $1.50/month for emergency registration if required | None | The carrier carries the audio and call records. The Mac registers outbound, so no open ports. Needs TLS/SRTP and an allow-list so only your number can reach LYRA |
| **Programmable voice** (for example Twilio) | **Yes** | **Yes** | **Yes** | **Yes** | Yes, or cloud processing | $1.15/month per number, about $0.0085/min inbound, about $0.014/min outbound; AI and streaming features cost extra | None | Audio is streamed through the provider's cloud, and it needs a public webhook endpoint. Less private than SIP |
| Second carrier line or eSIM | Yes | Yes | No (software can't answer an iOS phone line) | Yes | n/a | Monthly plan | None | Can't be automated on iOS |

**The honest answer to "save LYRA as a contact and call from anywhere":** only a carrier number does that. The
cheapest route that keeps the intelligence on your Mac is a **SIP number registered from the Mac** (about $1 a
month plus a fraction of a cent a minute). It needs:
- your approval of the provider and cost,
- a SIP and media stack on the Mac (a third-party library, or substantial new code, which also needs approval),
- an allow-list so only your own number can call LYRA, and LYRA can call only your number,
- a decision on emergency-calling registration, as some numbers require it.

LYRA itself will never dial emergency services or anyone else.

**For LYRA to ring your iPhone like a real call**, with no number involved, the requirement is the paid Developer
Program (PushKit). A SIP number gives the same experience through the normal Phone app and doesn't need it.

Nothing has been purchased, registered or exposed.

Prices are list prices checked on 13 December 2026. Confirm them on the providers' pages before any approval:
[Twilio Voice pricing (US)](https://www.twilio.com/en-us/voice/pricing/us),
[Twilio phone number pricing](https://www.twilio.com/en-us/phone-numbers/pricing),
[Telnyx Elastic SIP pricing](https://telnyx.com/pricing/elastic-sip),
[Telnyx developer pricing](https://developers.telnyx.com/internal/pages/pricing.md).
Telnyx's pages disagree about inbound channel fees ($12 a month for the first 10 channels on its FAQ, "no channel
fees" on the main page), so that would need confirming.

Platform facts are from Apple's CallKit, PushKit and Network framework documentation. VoIP push must always be
reported to CallKit as a real incoming call, and the Push Notifications capability isn't available to free
Personal Team signing.
