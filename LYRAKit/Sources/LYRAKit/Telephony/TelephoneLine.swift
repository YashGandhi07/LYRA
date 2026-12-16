import Foundation

/// Failed passphrases across calls. A forged caller ID gets three tries a call; this stops someone simply calling
/// again. Five failures within an hour pause verification for an hour. Calls still work without personal
/// information, and the owner can always use the app.
public struct VerificationGuard: Codable, Sendable, Equatable {
    public static let window: TimeInterval = 3_600, pause: TimeInterval = 3_600
    public static let maxFailures = 5
    public private(set) var failures: [Date] = []
    public private(set) var pausedUntil: Date?
    public init() {}

    public func isPaused(now: Date) -> Bool { pausedUntil.map { now < $0 } ?? false }

    public mutating func recordFailure(now: Date) {
        failures = failures.filter { now.timeIntervalSince($0) < Self.window && $0 <= now } + [now]
        if failures.count >= Self.maxFailures { pausedUntil = now.addingTimeInterval(Self.pause); failures = [] }
    }
}

public enum TelephoneLineEvent: Sendable, Equatable {
    case send(SIPMessage)
    case startMedia(MediaPlan)
    case stopMedia
    case say(String)                                        // speak on the call
    case endAfterSpeaking                                   // hang up once the last `say` has been heard
    case verified(purpose: CallReason?)                     // personal information may now be used; explain `purpose`
    case converse(String, personalDataAllowed: Bool)        // the caller's words, for the conversation
    case registered(refreshAfterSeconds: Int)
    case registrationFailed(String)
    case callEnded(CallEndReason, purpose: CallReason?)
    case optedOut                                           // the caller asked LYRA to stop calling
}

/// LYRA's telephone line: one registration and at most one call. Pure (messages, words and the time in; messages and
/// events out), so the whole flow is testable without a carrier. The app owns the TLS connection, the audio, the
/// timers and the speech.
public struct TelephoneLine: Sendable {
    public enum Stage: Sendable, Equatable { case idle, ringingOut, verifying, conversation }
    public enum Refusal: Error, Sendable, Equatable { case notRegistered, busy, dialPolicy(OutboundDialPolicy.Refusal) }

    let config: TelephonyConfiguration
    let credentials: DigestCredentials
    let local: SIPLocalEndpoint
    let random: SIPRandom
    let verifier: PassphraseVerifier?
    var registration: SIPRegistration
    var call: SIPCall?
    var mediaStarted = false
    var personal = false

    public private(set) var registered = false
    public private(set) var stage: Stage = .idle
    public private(set) var purpose: CallReason?            // why LYRA called, on an outbound call
    public private(set) var callback: CallbackContext?      // a call the user missed, for when they call back
    public private(set) var verification: VerificationGuard

    public init(config: TelephonyConfiguration, credentials: DigestCredentials, local: SIPLocalEndpoint,
                verifier: PassphraseVerifier?, verification: VerificationGuard = .init(), random: SIPRandom = .system) {
        self.config = config; self.credentials = credentials; self.local = local; self.verifier = verifier
        self.verification = verification; self.random = random
        registration = SIPRegistration(config: config, credentials: credentials, local: local, random: random)
    }

    public var inCall: Bool { call != nil }
    public var personalDataAllowed: Bool { personal }

    // MARK: Registration

    public mutating func start() -> [TelephoneLineEvent] { [.send(registration.start())] }

    public mutating func stop(now: Date) -> [TelephoneLineEvent] {
        registered = false
        return hangUp(now: now) + [.send(registration.stop())]
    }

    // MARK: Messages from the carrier

    public mutating func receive(_ m: SIPMessage, now: Date) -> [TelephoneLineEvent] {
        if m.statusCode != nil, m.cseq?.method == "REGISTER" {
            switch registration.handle(m) {
            case .send(let r): return [.send(r)]
            case .registered(let s): registered = true; return [.registered(refreshAfterSeconds: s)]
            case .failed(let why): registered = false; return [.registrationFailed(why)]
            }
        }
        if m.method == "INVITE", m.callID != call?.id { return incoming(m, now: now) }
        guard var c = call, m.callID == c.id else {
            // Outside any call: answer keep-alive OPTIONS, refuse other requests, ignore stray responses.
            guard let method = m.method, method != "ACK" else { return [] }
            return [.send(method == "OPTIONS" ? SIPHeaders.response(to: m, code: 200, reason: "OK", toTag: nil)
                                              : SIPHeaders.response(to: m, code: 481, reason: "Call/Transaction Does Not Exist", toTag: nil))]
        }
        let events = c.handle(m)
        call = c
        return translate(events, now: now)
    }

    private mutating func incoming(_ invite: SIPMessage, now: Date) -> [TelephoneLineEvent] {
        let (newCall, replies) = SIPCall.incoming(invite, config: config, local: local, busy: call != nil, random: random)
        var out = replies.map(TelephoneLineEvent.send)
        guard var c = newCall else { return out }
        let answered = c.answer()                            // LYRA picks up straight away
        call = c; purpose = nil; personal = false
        out += translate(answered, now: now)
        if verifier == nil || verification.isPaused(now: now) {
            stage = .conversation
            out.append(.say(verifier == nil ? TelephoneScript.noPassphraseGreeting : TelephoneScript.verificationPausedGreeting))
        } else {
            stage = .verifying
            out.append(.say(TelephoneScript.ownerCallGreeting))
        }
        return out
    }

    // MARK: LYRA calls the user

    /// Rings the approved number, and only that number. The proactive-call policy decides whether to call at all.
    public mutating func place(_ reason: CallReason) -> Result<[TelephoneLineEvent], Refusal> {
        guard registered else { return .failure(.notRegistered) }
        guard call == nil else { return .failure(.busy) }
        switch SIPCall.outgoing(to: config.approvedNumber.e164, config: config, credentials: credentials, local: local, random: random) {
        case .failure(let r): return .failure(.dialPolicy(r))
        case .success(let (c, invite)):
            call = c; purpose = reason; stage = .ringingOut; personal = false
            return .success([.send(invite)])
        }
    }

    // MARK: What the caller says

    public mutating func heard(_ text: String, now: Date) -> [TelephoneLineEvent] {
        guard var c = call, stage == .verifying || stage == .conversation else { return [] }
        if TelephoneScript.isOptOut(text) { return [.optedOut, .say(TelephoneScript.optedOut)] }
        guard stage == .verifying else { return [.converse(text, personalDataAllowed: personal)] }
        if TelephoneScript.isSkip(text) {
            stage = .conversation
            return [.say(TelephoneScript.skipped)]
        }
        guard let verifier, !verification.isPaused(now: now) else {
            stage = .conversation
            return [.say(TelephoneScript.verificationPausedGreeting)]
        }
        let result = c.verify(spoken: text, with: verifier)
        call = c
        switch result {
        case .verified:
            stage = .conversation; personal = true
            var explain = purpose
            if explain == nil, let cb = callback, cb.isValid(now: now) { explain = cb.reason }
            callback = nil
            let follow = explain.map { "I called because \($0.kind.spokenOpening)." } ?? "What can I do for you?"
            return [.say(TelephoneScript.verified + follow), .verified(purpose: explain)]
        case .tryAgain:
            verification.recordFailure(now: now)
            return [.say(TelephoneScript.tryAgain)]
        case .lockedOut:
            verification.recordFailure(now: now)
            return [.say(TelephoneScript.lockedOut), .endAfterSpeaking]
        }
    }

    /// Nobody spoke after an outbound call was answered: most likely voicemail. LYRA leaves no message, hangs up, and
    /// treats the call as missed.
    public mutating func noResponse(now: Date) -> [TelephoneLineEvent] {
        guard var c = call, c.direction == .outbound, stage == .verifying else { return [] }
        let events = c.hangUp()
        call = c
        return translate(events, now: now, override: .unanswered)
    }

    /// LYRA or the user ends the call (or a ring timeout).
    public mutating func hangUp(now: Date) -> [TelephoneLineEvent] {
        guard var c = call else { return [] }
        let events = c.hangUp()
        call = c
        return translate(events, now: now)
    }

    // MARK: Internals

    private mutating func translate(_ events: [SIPCallEvent], now: Date, override: CallEndReason? = nil) -> [TelephoneLineEvent] {
        var out: [TelephoneLineEvent] = []
        for e in events {
            switch e {
            case .send(let m): out.append(.send(m))
            case .mediaReady(let plan):
                mediaStarted = true
                out.append(.startMedia(plan))
                if stage == .ringingOut, let purpose {
                    if verifier == nil || verification.isPaused(now: now) {
                        stage = .conversation
                        out.append(.say(TelephoneScript.outboundOpeningUnverified(name: config.ownerName, reason: purpose.kind)))
                    } else {
                        stage = .verifying
                        out.append(.say(TelephoneScript.outboundOpening(name: config.ownerName, reason: purpose.kind)))
                    }
                }
            case .ended(let reason):
                let r = override ?? reason
                let direction = call?.direction
                if mediaStarted { out.append(.stopMedia) }
                if direction == .outbound, let purpose, r.userDidNotAnswer || r == .busy {
                    callback = CallbackContext(reason: purpose, missedAt: now)
                }
                out.append(.callEnded(r, purpose: purpose))
                call = nil; stage = .idle; purpose = nil; mediaStarted = false; personal = false
            }
        }
        return out
    }
}

// MARK: - Audio

/// LYRA's voice (16 kHz) into 20 ms SRTP packets of 8 kHz μ-law. Sequence number, timestamp and stream ID start at
/// random values (RFC 3550).
public struct TelephoneMediaSender: Sendable {
    private var srtp: SRTPContext
    private let ssrc: UInt32
    private var sequence: UInt16
    private var timestamp: UInt32
    private var pending: [Int16] = []
    public static let samplesPerPacket16k = 320

    public init(key: SRTPMasterKey, random: SIPRandom = .system) {
        srtp = SRTPContext(key)
        ssrc = UInt32(truncatingIfNeeded: random.next())
        sequence = UInt16(truncatingIfNeeded: random.next() & 0x7FFF)
        timestamp = UInt32(truncatingIfNeeded: random.next())
    }

    /// Leftover samples (less than 20 ms) wait for the next call.
    public mutating func packets(for pcm16k: [Int16]) -> [Data] {
        pending += pcm16k
        var out: [Data] = []
        while pending.count >= Self.samplesPerPacket16k {
            let chunk = Array(pending.prefix(Self.samplesPerPacket16k))
            pending.removeFirst(Self.samplesPerPacket16k)
            let packet = RTPPacket(sequence: sequence, timestamp: timestamp, ssrc: ssrc,
                                   payload: MuLaw.encode(TelephoneResampler.downsample(chunk)))
            out.append(srtp.protect(packet))
            sequence &+= 1; timestamp &+= RTPPacket.samplesPerPacket
        }
        return out
    }
}

/// SRTP packets from the carrier into 16 kHz audio. Anything that fails authentication, replays, or isn't μ-law
/// audio (for example DTMF events) is dropped and counted.
public struct TelephoneMediaReceiver: Sendable {
    private var srtp: SRTPContext
    public private(set) var accepted = 0
    public private(set) var rejected = 0
    public static let maxDatagram = 1_500

    public init(key: SRTPMasterKey) { srtp = SRTPContext(key) }

    public mutating func audio(from datagram: Data) -> [Int16] {
        guard datagram.count <= Self.maxDatagram, let p = try? srtp.unprotect(datagram) else { rejected += 1; return [] }
        guard p.payloadType == RTPPacket.pcmu, p.payload.count <= 480 else { return [] }
        accepted += 1
        return TelephoneResampler.upsample(MuLaw.decode(p.payload))
    }
}

// MARK: - Actions during a phone call

/// What LYRA may do during a telephone call. The schedule is read only after the passphrase; links can't be tapped
/// on a phone call, so searches and app requests are explained instead of prepared.
public struct PhoneCallExecutor: ActionExecutor {
    let inner: any ActionExecutor
    let personalAllowed: @Sendable () -> Bool

    public init(inner: any ActionExecutor, personalAllowed: @escaping @Sendable () -> Bool) {
        self.inner = inner; self.personalAllowed = personalAllowed
    }

    public static let scheduleLocked = "I can't share your schedule on this call until you've said your passphrase."
    public static let noLinks = "I can't open links on a phone call. Ask me in the LYRA app and I'll get it ready for you."

    public func execute(_ action: ApprovedAction) async -> ExecutionResult {
        switch action.intent {
        case .checkSchedule:
            guard personalAllowed() else { return ExecutionResult(simulated: false, message: Self.scheduleLocked) }
            return await inner.execute(action)
        case .searchWeb, .openApp:
            return ExecutionResult(simulated: false, message: Self.noLinks)
        case .unsupported:
            return await inner.execute(action)
        }
    }
}
