import Foundation

/// Where this Mac's SIP and media endpoints are, as the carrier should see them.
public struct SIPLocalEndpoint: Sendable, Equatable {
    public var host: String, port: Int, mediaHost: String, mediaPort: Int
    public init(host: String, port: Int, mediaHost: String, mediaPort: Int) {
        self.host = host; self.port = port; self.mediaHost = mediaHost; self.mediaPort = mediaPort
    }
}

/// Random tokens for tags, branches and Call-IDs; injectable so tests are deterministic.
public struct SIPRandom: Sendable {
    let next: @Sendable () -> UInt64
    public init(_ next: @escaping @Sendable () -> UInt64) { self.next = next }
    public static let system = SIPRandom { UInt64.random(in: .min ... .max) }
    func token() -> String { String(next(), radix: 36) }
}

/// Shared header building for a dialog.
struct SIPHeaders {
    let config: TelephonyConfiguration
    let local: SIPLocalEndpoint
    let random: SIPRandom

    var ourURI: String { "sip:\(config.username)@\(config.registrar)" }
    func via() -> String { "SIP/2.0/TLS \(local.host):\(local.port);branch=z9hG4bK\(random.token());rport" }
    var contact: String { "<sip:\(config.username)@\(local.host):\(local.port);transport=tls>" }
    func uri(for n: PhoneNumber) -> String { "sip:\(n.e164.dropFirst())@\(config.registrar)" }     // 1NPANXXXXXX

    func request(_ method: String, uri: String, from: String, to: String, callID: String, cseq: Int, via: String? = nil) -> SIPMessage {
        SIPMessage(.request(method: method, uri: uri), headers: [
            .init("Via", via ?? self.via()), .init("Max-Forwards", "70"), .init("From", from), .init("To", to),
            .init("Call-ID", callID), .init("CSeq", "\(cseq) \(method)"), .init("User-Agent", "LYRA"),
        ])
    }

    /// A response to `request`, copying the headers RFC 3261 §8.2.6 requires.
    static func response(to request: SIPMessage, code: Int, reason: String, toTag: String?) -> SIPMessage {
        var headers = request.allHeaders("Via").map { SIPMessage.Header("Via", $0) }
        for name in ["From", "Call-ID", "CSeq"] { if let v = request.header(name) { headers.append(.init(name, v)) } }
        var to = request.header("To") ?? ""
        if let toTag, SIPMessage.tag(in: to) == nil { to += ";tag=\(toTag)" }
        headers.append(.init("To", to))
        return SIPMessage(.response(code: code, reason: reason), headers: headers)
    }
}

/// Keeps LYRA's number registered with the carrier. The Mac connects outward over TLS, so no port on the home
/// network is opened; the carrier sends calls back down that same connection.
public struct SIPRegistration: Sendable {
    public enum Outcome: Sendable, Equatable { case send(SIPMessage), registered(refreshAfterSeconds: Int), failed(String) }
    public static let requestedExpiry = 600

    private let h: SIPHeaders
    private let credentials: DigestCredentials
    private let callID: String, fromTag: String
    private var cseq = 0
    private var answeredNonces: Set<String> = []
    private var nonceCount: UInt32 = 0

    public init(config: TelephonyConfiguration, credentials: DigestCredentials, local: SIPLocalEndpoint, random: SIPRandom = .system) {
        h = SIPHeaders(config: config, local: local, random: random)
        self.credentials = credentials
        callID = "\(random.token())@lyra"; fromTag = random.token()
    }

    public mutating func start(authorization: String? = nil, header: String = "Authorization") -> SIPMessage {
        cseq += 1
        var m = h.request("REGISTER", uri: "sip:\(h.config.registrar)", from: "<\(h.ourURI)>;tag=\(fromTag)", to: "<\(h.ourURI)>",
                          callID: callID, cseq: cseq)
        m.set("Contact", h.contact)
        m.set("Expires", "\(Self.requestedExpiry)")
        if let authorization { m.set(header, authorization) }
        return m
    }

    /// Unregisters (Expires: 0) when LYRA's telephone line is turned off.
    public mutating func stop() -> SIPMessage {
        var m = start()
        m.set("Expires", "0")
        return m
    }

    public mutating func handle(_ r: SIPMessage) -> Outcome {
        guard let code = r.statusCode, r.callID == callID, r.cseq?.number == cseq else { return .failed("Unexpected reply") }
        switch code {
        case 200..<300:
            let granted = Int(r.header("Expires") ?? "") ?? Int(SIPMessage.parameter("expires", in: r.header("Contact") ?? "") ?? "")
                ?? Self.requestedExpiry
            return .registered(refreshAfterSeconds: max(30, granted * 8 / 10))     // refresh before it lapses
        case 401, 407:
            let header = code == 401 ? "WWW-Authenticate" : "Proxy-Authenticate"
            guard let c = r.header(header).flatMap(DigestChallenge.parse) else { return .failed("The carrier asked for an unsupported login method") }
            // A second challenge for a nonce already answered means the password is wrong; don't loop.
            guard !answeredNonces.contains(c.nonce) || c.stale else { return .failed("The carrier didn't accept the SIP password") }
            answeredNonces.insert(c.nonce)
            nonceCount += 1
            let auth = credentials.authorization(for: c, method: "REGISTER", uri: "sip:\(h.config.registrar)",
                                                 cnonce: h.random.token(), nonceCount: nonceCount)
            return .send(start(authorization: auth, header: code == 401 ? "Authorization" : "Proxy-Authorization"))
        case 100..<200:
            return .failed("Provisional reply to REGISTER")
        default:
            return .failed("The carrier refused registration (\(code))")
        }
    }
}

/// Where to send audio and the keys for each direction. Only ever built from an encrypted (SRTP) negotiation.
public struct MediaPlan: Sendable, Equatable {
    public var remote: SDPSession
    public var sendKey: SRTPMasterKey             // LYRA's key: protects what LYRA sends
    public var receiveKey: SRTPMasterKey          // the carrier's key: checks what LYRA receives
}

public enum SIPCallEvent: Sendable, Equatable {
    case send(SIPMessage)
    case mediaReady(MediaPlan)        // start SRTP with this plan
    case ended(CallEndReason)
}

/// One telephone call, either direction. Pure: messages in, messages and events out. The app owns the network,
/// the audio and the timers (ring timeout, verification).
public struct SIPCall: Sendable {
    public enum Direction: Sendable, Equatable { case inbound, outbound }

    public let direction: Direction
    public private(set) var state: CallState
    public private(set) var trust: TelephoneTrust
    public private(set) var remoteMedia: SDPSession?
    public private(set) var failedPassphrases = 0

    private let h: SIPHeaders
    private let credentials: DigestCredentials?
    private let callID: String
    public var id: String { callID }
    private let localTag: String
    private var remoteTag: String?
    private var remoteTarget: String          // where in-dialog requests go
    private var invite: SIPMessage            // the INVITE (ours or theirs)
    private var localCSeq: Int
    private var answeredNonces: Set<String> = []
    private let sessionID: UInt64
    private let localKey: SRTPMasterKey
    private var remoteCrypto: SDESCrypto?
    private var lastAnswer: SIPMessage?       // our 200 OK, resent if the carrier repeats its INVITE
    public var media: MediaPlan? {
        guard let remoteMedia, let remoteCrypto else { return nil }
        return MediaPlan(remote: remoteMedia, sendKey: localKey, receiveKey: remoteCrypto.key)
    }

    // MARK: Inbound

    /// A call to LYRA's number. Only the approved number is answered; anyone else is declined without a word,
    /// because caller ID can't prove identity and a stranger has nothing to gain from LYRA.
    public static func incoming(_ invite: SIPMessage, config: TelephonyConfiguration, local: SIPLocalEndpoint,
                                busy: Bool, random: SIPRandom = .system) -> (call: SIPCall?, replies: [SIPMessage]) {
        guard invite.method == "INVITE", let callID = invite.callID, let from = invite.header("From"),
              invite.header("To") != nil, invite.cseq?.method == "INVITE", !invite.allHeaders("Via").isEmpty else {
            return (nil, [])                                                // not a usable request: drop it
        }
        let tag = random.token()
        func reply(_ code: Int, _ reason: String) -> SIPMessage { SIPHeaders.response(to: invite, code: code, reason: reason, toTag: tag) }
        // P-Asserted-Identity is the carrier's own assertion; From is whatever the caller sent. Neither is proof.
        let claimed = SIPMessage.user(in: invite.header("P-Asserted-Identity") ?? from)
        let trust = TelephoneTrust.initial(callerID: claimed, approved: config.approvedNumber)
        guard trust != .stranger else { return (nil, [reply(603, "Decline")]) }
        guard !busy else { return (nil, [reply(486, "Busy Here")]) }
        // Audio must be SRTP with a supported key. Plain RTP is refused, so the audio can't be silently downgraded.
        guard let offer = SDPSession.parse(invite.body), offer.acceptsPCMU, let crypto = offer.usableCrypto else {
            return (nil, [reply(488, "Not Acceptable Here")])
        }
        let target = invite.header("Contact").flatMap { c -> String? in
            guard let l = c.firstIndex(of: "<"), let r = c.firstIndex(of: ">") else { return nil }
            return String(c[c.index(after: l)..<r])
        } ?? "sip:\(config.registrar)"
        let call = SIPCall(direction: .inbound, state: .ringing, trust: trust, remoteMedia: offer,
                           h: SIPHeaders(config: config, local: local, random: random), credentials: nil, callID: callID,
                           localTag: tag, remoteTag: SIPMessage.tag(in: from), remoteTarget: target, invite: invite,
                           localCSeq: 0, sessionID: random.next() & 0xFFFF_FFFF, localKey: .make(random), remoteCrypto: crypto)
        return (call, [SIPHeaders.response(to: invite, code: 100, reason: "Trying", toTag: nil), reply(180, "Ringing")])
    }

    /// Picks up an inbound call.
    public mutating func answer() -> [SIPCallEvent] {
        guard direction == .inbound, state == .ringing, let remoteCrypto, let media else { return [] }
        var ok = SIPHeaders.response(to: invite, code: 200, reason: "OK", toTag: localTag)
        ok.set("Contact", h.contact)
        ok.set("Content-Type", "application/sdp")
        ok.body = SDPSession(address: h.local.mediaHost, port: h.local.mediaPort, payloadTypes: [0, 101], secure: true,
                             crypto: [SDESCrypto(tag: remoteCrypto.tag, key: localKey)]).encoded(sessionID: sessionID)
        state = .active
        lastAnswer = ok
        return [.send(ok), .mediaReady(media)]
    }

    // MARK: Outbound

    /// LYRA calls the approved number, and only that number.
    public static func outgoing(to dialed: String, config: TelephonyConfiguration, credentials: DigestCredentials,
                                local: SIPLocalEndpoint, random: SIPRandom = .system) -> Result<(SIPCall, SIPMessage), OutboundDialPolicy.Refusal> {
        switch OutboundDialPolicy.check(dialed, approved: config.approvedNumber) {
        case .failure(let r): return .failure(r)
        case .success(let number):
            let h = SIPHeaders(config: config, local: local, random: random)
            let tag = random.token(), callID = "\(random.token())@lyra"
            var call = SIPCall(direction: .outbound, state: .dialing, trust: .claimedOwner, remoteMedia: nil, h: h,
                               credentials: credentials, callID: callID, localTag: tag, remoteTag: nil,
                               remoteTarget: h.uri(for: number), invite: SIPMessage(.request(method: "INVITE", uri: "")),
                               localCSeq: 1, sessionID: random.next() & 0xFFFF_FFFF, localKey: .make(random), remoteCrypto: nil)
            call.invite = call.makeInvite(authorization: nil, header: "")
            return .success((call, call.invite))
        }
    }

    private func makeInvite(authorization: String?, header: String) -> SIPMessage {
        var m = h.request("INVITE", uri: remoteTarget, from: "\"LYRA\" <\(h.ourURI)>;tag=\(localTag)", to: "<\(remoteTarget)>",
                          callID: callID, cseq: localCSeq)
        m.set("Contact", h.contact)
        m.set("Allow", "INVITE, ACK, BYE, CANCEL, OPTIONS")
        m.set("Content-Type", "application/sdp")
        if let authorization { m.set(header, authorization) }
        m.body = SDPSession(address: h.local.mediaHost, port: h.local.mediaPort, secure: true,
                            crypto: [SDESCrypto(tag: 1, key: localKey)]).encoded(sessionID: sessionID)
        return m
    }

    // MARK: Messages from the carrier

    public mutating func handle(_ m: SIPMessage) -> [SIPCallEvent] {
        guard m.callID == callID else { return [] }
        if let method = m.method { return handleRequest(m, method) }
        guard direction == .outbound, let code = m.statusCode, let cseq = m.cseq, cseq.method == "INVITE", cseq.number == localCSeq else {
            return []                                                     // replies to BYE/CANCEL need nothing
        }
        switch code {
        case 100: return []
        case 180, 183: if state == .dialing { state = .ringing }; return []
        case 200..<300:
            guard state == .dialing || state == .ringing, let answer = SDPSession.parse(m.body), answer.acceptsPCMU,
                  let crypto = answer.usableCrypto, crypto.tag == 1 else {
                // An answer LYRA can't use (including unencrypted audio): acknowledge, then hang up cleanly.
                let ack = ackFor2xx(m)
                state = .ended(.connectionLost)
                return [.send(ack), .send(bye()), .ended(.connectionLost)]
            }
            remoteTag = SIPMessage.tag(in: m.header("To") ?? "")
            if let c = m.header("Contact"), let l = c.firstIndex(of: "<"), let r = c.firstIndex(of: ">") {
                remoteTarget = String(c[c.index(after: l)..<r])
            }
            remoteMedia = answer
            remoteCrypto = crypto
            state = .active
            return [.send(ackFor2xx(m)), .mediaReady(media!)]
        case 401, 407:
            let ack = ackForFailure(m)
            let header = code == 401 ? "WWW-Authenticate" : "Proxy-Authenticate"
            guard let credentials, let c = m.header(header).flatMap(DigestChallenge.parse),
                  !answeredNonces.contains(c.nonce) || c.stale else {
                state = .ended(.unreachable)
                return [.send(ack), .ended(.unreachable)]
            }
            answeredNonces.insert(c.nonce)
            localCSeq += 1
            let auth = credentials.authorization(for: c, method: "INVITE", uri: remoteTarget, cnonce: h.random.token(), nonceCount: 1)
            invite = makeInvite(authorization: auth, header: code == 401 ? "Authorization" : "Proxy-Authorization")
            return [.send(ack), .send(invite)]
        default:
            let reason: CallEndReason = switch code {
            case 486, 600: .busy
            case 603: .declined
            case 408, 480, 487: .unanswered
            default: .unreachable
            }
            state = .ended(reason)
            return [.send(ackForFailure(m)), .ended(reason)]
        }
    }

    private mutating func handleRequest(_ m: SIPMessage, _ method: String) -> [SIPCallEvent] {
        switch method {
        case "INVITE" where direction == .inbound && m.cseq?.number == invite.cseq?.number:
            // The carrier repeated its INVITE (our reply was lost): answer again, change nothing.
            if state == .ringing { return [.send(SIPHeaders.response(to: invite, code: 180, reason: "Ringing", toTag: localTag))] }
            if state == .active, let lastAnswer { return [.send(lastAnswer)] }
            return []
        case "INVITE":
            // A re-INVITE could change where audio goes or its keys. Not supported: refuse, keep the call as it is.
            return [.send(SIPHeaders.response(to: m, code: 488, reason: "Not Acceptable Here", toTag: nil))]
        case "ACK":
            return []                                                     // the caller confirmed our 200 OK
        case "BYE":
            let ok = SIPHeaders.response(to: m, code: 200, reason: "OK", toTag: nil)
            let wasActive = state == .active
            state = .ended(wasActive ? .remoteHangUp : .declined)
            return [.send(ok), .ended(wasActive ? .remoteHangUp : .declined)]
        case "CANCEL" where direction == .inbound && state == .ringing:
            state = .ended(.unanswered)
            return [.send(SIPHeaders.response(to: m, code: 200, reason: "OK", toTag: localTag)),
                    .send(SIPHeaders.response(to: invite, code: 487, reason: "Request Terminated", toTag: localTag)),
                    .ended(.unanswered)]
        case "OPTIONS":
            return [.send(SIPHeaders.response(to: m, code: 200, reason: "OK", toTag: nil))]
        default:
            return [.send(SIPHeaders.response(to: m, code: 405, reason: "Method Not Allowed", toTag: nil))]
        }
    }

    // MARK: Ending

    /// LYRA or the user ends the call: BYE when connected, CANCEL while ringing, 603 for an unanswered inbound.
    public mutating func hangUp() -> [SIPCallEvent] {
        switch (direction, state) {
        case (_, .active):
            state = .ended(.localHangUp)
            return [.send(bye()), .ended(.localHangUp)]
        case (.outbound, .dialing), (.outbound, .ringing):
            state = .ended(.unanswered)
            var cancel = h.request("CANCEL", uri: remoteTarget, from: invite.header("From") ?? "", to: invite.header("To") ?? "",
                                   callID: callID, cseq: localCSeq, via: invite.header("Via"))
            cancel.headers.removeAll { $0.name == "User-Agent" }
            return [.send(cancel), .ended(.unanswered)]
        case (.inbound, .ringing):
            state = .ended(.declined)
            return [.send(SIPHeaders.response(to: invite, code: 603, reason: "Decline", toTag: localTag)), .ended(.declined)]
        default:
            return []
        }
    }

    private mutating func bye() -> SIPMessage {
        localCSeq += 1
        let (from, to): (String, String) = direction == .outbound
            ? ("\"LYRA\" <\(h.ourURI)>;tag=\(localTag)", "<\(remoteTarget)>" + (remoteTag.map { ";tag=\($0)" } ?? ""))
            : ((invite.header("To") ?? "") + ";tag=\(localTag)", invite.header("From") ?? "")
        return h.request("BYE", uri: remoteTarget, from: from, to: to, callID: callID, cseq: localCSeq)
    }

    private func ackFor2xx(_ ok: SIPMessage) -> SIPMessage {
        var target = remoteTarget
        if let c = ok.header("Contact"), let l = c.firstIndex(of: "<"), let r = c.firstIndex(of: ">") { target = String(c[c.index(after: l)..<r]) }
        return h.request("ACK", uri: target, from: invite.header("From") ?? "", to: ok.header("To") ?? "", callID: callID,
                         cseq: localCSeq).replacingCSeq("\(localCSeq) ACK")
    }

    private func ackForFailure(_ r: SIPMessage) -> SIPMessage {
        h.request("ACK", uri: remoteTarget, from: invite.header("From") ?? "", to: r.header("To") ?? "", callID: callID,
                  cseq: localCSeq, via: invite.header("Via"))
    }

    // MARK: Verification

    public enum Verification: Sendable, Equatable { case verified, tryAgain, lockedOut }

    /// Checks a spoken passphrase. Three misses end personal disclosure for this call.
    public mutating func verify(spoken: String, with verifier: PassphraseVerifier) -> Verification {
        guard trust == .claimedOwner, failedPassphrases < PassphraseVerifier.maxAttemptsPerCall else {
            return trust == .verifiedOwner ? .verified : .lockedOut
        }
        if verifier.matches(spoken) { trust = .verifiedOwner; return .verified }
        failedPassphrases += 1
        return failedPassphrases >= PassphraseVerifier.maxAttemptsPerCall ? .lockedOut : .tryAgain
    }
}

private extension SIPMessage {
    func replacingCSeq(_ v: String) -> SIPMessage { var m = self; m.set("CSeq", v); return m }
}
