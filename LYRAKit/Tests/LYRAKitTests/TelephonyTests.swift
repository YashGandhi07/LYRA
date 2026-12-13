import Foundation
import Testing
@testable import LYRAKit

// LYRA's planned telephone line, tested without a network or a carrier account: protocol vectors, audio quality,
// the calling policy, and a simulated carrier that exchanges real encoded SIP messages with LYRA.

private let owner = PhoneNumber("(416) 555-0142")!
private let lyra = PhoneNumber("+1 647 555 0199")!
private let config = TelephonyConfiguration(registrar: "sip.example-carrier.test", username: "100001_lyra",
                                            lyraNumber: lyra, approvedNumber: owner, ownerName: "Sam")
private let local = SIPLocalEndpoint(host: "192.168.1.20", port: 50_601, mediaHost: "192.168.1.20", mediaPort: 40_000)
private let password = "correct horse battery staple"

private func counter() -> SIPRandom {
    final class Box: @unchecked Sendable { var n: UInt64 = 1_000 }
    let b = Box()
    return SIPRandom { b.n += 1; return b.n }
}

/// Sends a message across the "wire": every hop is serialized and parsed again.
private func wire(_ m: SIPMessage) throws -> SIPMessage { try SIPMessage.parse(m.encoded()) }

private func params(_ header: String) -> [String: String] {
    var out: [String: String] = [:]
    for part in header.dropFirst("Digest ".count).components(separatedBy: ", ") {
        let kv = part.split(separator: "=", maxSplits: 1).map(String.init)
        if kv.count == 2 { out[kv[0]] = kv[1].trimmingCharacters(in: CharacterSet(charactersIn: "\"")) }
    }
    return out
}

/// A carrier that knows the account password and checks LYRA's digest answers the way a real one would.
struct SimulatedCarrier {
    let nonce = "b3f1c0a7d29e4e19"
    func challenge(_ request: SIPMessage, code: Int = 401) -> SIPMessage {
        var r = SIPHeaders.response(to: request, code: code, reason: code == 401 ? "Unauthorized" : "Proxy Authentication Required", toTag: "carrier")
        r.set(code == 401 ? "WWW-Authenticate" : "Proxy-Authenticate", "Digest realm=\"carrier\", nonce=\"\(nonce)\", qop=\"auth\", algorithm=MD5")
        return r
    }
    func accepts(_ request: SIPMessage, header: String = "Authorization") -> Bool {
        guard let h = request.header(header), let method = request.method else { return false }
        let p = params(h)
        guard let c = DigestChallenge.parse("Digest realm=\"carrier\", nonce=\"\(nonce)\", qop=\"auth\""),
              let cnonce = p["cnonce"], let nc = p["nc"].flatMap({ UInt32($0, radix: 16) }), let uri = p["uri"] else { return false }
        let expected = DigestCredentials(username: config.username, password: password)
            .response(to: c, method: method, uri: uri, cnonce: cnonce, nonceCount: nc)
        return p["response"] == expected && p["username"] == config.username
    }
    func invite(from caller: String, sdp: SDPSession = SDPSession(address: "203.0.113.9", port: 30_000)) -> SIPMessage {
        var m = SIPMessage(.request(method: "INVITE", uri: "sip:100001_lyra@192.168.1.20:50601;transport=tls"), headers: [
            .init("Via", "SIP/2.0/TLS 203.0.113.5:5061;branch=z9hG4bKcarrier1"), .init("Max-Forwards", "69"),
            .init("From", "<sip:\(caller)@sip.example-carrier.test>;tag=pstn1"),
            .init("To", "<sip:16475550199@sip.example-carrier.test>"), .init("Call-ID", "pstn-call-1"),
            .init("CSeq", "1 INVITE"), .init("Contact", "<sip:\(caller)@203.0.113.5:5061;transport=tls>"),
            .init("Content-Type", "application/sdp"),
        ])
        m.body = sdp.encoded(sessionID: 42)
        return m
    }
}

@Suite("SIP messages")
struct SIPMessageTests {
    @Test func roundTripAndCompactHeaders() throws {
        let raw = "INVITE sip:16475550199@carrier.test SIP/2.0\r\nv: SIP/2.0/TLS a.test;branch=z9hG4bK1\r\nf: <sip:a@b.test>;tag=x\r\nt: <sip:c@d.test>\r\ni: abc@x\r\nCSeq: 7 INVITE\r\nl: 5\r\n\r\nv=0\r\n"
        let m = try SIPMessage.parse(Data(raw.utf8))
        #expect(m.method == "INVITE" && m.callID == "abc@x" && m.cseq?.number == 7 && m.header("From") == "<sip:a@b.test>;tag=x")
        #expect(SIPMessage.tag(in: m.header("From")!) == "x")
        #expect(try SIPMessage.parse(m.encoded()) == m)
    }

    @Test func streamsKeepPartialMessagesForLater() throws {
        let one = SIPMessage(.response(code: 200, reason: "OK"), headers: [.init("Call-ID", "1")], body: Data("hi".utf8)).encoded()
        var buffer = one + one.prefix(10)
        #expect(try SIPMessage.split(from: &buffer).count == 1)
        #expect(buffer.count == 10)
        buffer += one.dropFirst(10)
        #expect(try SIPMessage.split(from: &buffer).count == 1 && buffer.isEmpty)
    }

    @Test func malformedMessagesAreRefused() {
        let bad = [
            "INVITE sip:x SIP/3.0\r\n\r\n", "SIP/2.0 99 Weird\r\n\r\n", "invite sip:x SIP/2.0\r\n\r\n",
            "SIP/2.0 200 OK\r\nCall-ID: 1\r\n folded\r\n\r\n", "SIP/2.0 200 OK\r\nContent-Length: 1\r\nContent-Length: 2\r\n\r\nab",
            "SIP/2.0 200 OK\r\nContent-Length: -1\r\n\r\n", "SIP/2.0 200 OK\r\nBad Header: x\r\n\r\n",
        ]
        for b in bad { #expect(throws: SIPMessage.ParseError.self) { try SIPMessage.parse(Data(b.utf8)) } }
        var huge = Data("SIP/2.0 200 OK\r\nX: ".utf8) + Data(repeating: 65, count: 20_000)
        #expect(throws: SIPMessage.ParseError.tooLarge) { try SIPMessage.split(from: &huge) }
    }

    @Test func headerValuesCannotInjectLines() throws {
        var m = SIPMessage(.response(code: 200, reason: "OK\r\nEvil: 1"))
        m.set("Subject", "hello\r\nVia: injected")
        let back = try SIPMessage.parse(m.encoded())
        #expect(back.header("Evil") == nil && back.allHeaders("Via").isEmpty)
    }
}

@Suite("Digest authentication")
struct DigestTests {
    @Test func rfc2617Vector() throws {
        let c = try #require(DigestChallenge.parse("Digest realm=\"testrealm@host.com\", qop=\"auth,auth-int\", nonce=\"dcd98b7102dd2f0e8b11d0f600bfb0c093\", opaque=\"5ccc069c403ebaf9f0171e9517f40e41\""))
        let r = DigestCredentials(username: "Mufasa", password: "Circle Of Life")
            .response(to: c, method: "GET", uri: "/dir/index.html", cnonce: "0a4f113b", nonceCount: 1)
        #expect(r == "6629fae49393a05397450978507c4ef1")
    }

    @Test func rfc7616Vectors() throws {
        let base = "realm=\"http-auth@example.org\", qop=\"auth, auth-int\", nonce=\"7ypf/xlj9XXwfDPEoM4URrv/xwf94BcCAzFZH4GiTo0v\", opaque=\"FQhe/qaU925kfnzjCev0ciny7QMkPqMAFRtzCUYo5tdS\""
        let creds = DigestCredentials(username: "Mufasa", password: "Circle of Life")
        let cnonce = "f2/wE4q74E6zIJEtWaHKaf5wv/H5QzzpXusqGemxURZJ"
        let md5 = try #require(DigestChallenge.parse("Digest \(base), algorithm=MD5"))
        let sha = try #require(DigestChallenge.parse("Digest \(base), algorithm=SHA-256"))
        #expect(creds.response(to: md5, method: "GET", uri: "/dir/index.html", cnonce: cnonce, nonceCount: 1) == "8ca523f5e9506fed4657c9700eebdbec")
        #expect(creds.response(to: sha, method: "GET", uri: "/dir/index.html", cnonce: cnonce, nonceCount: 1) == "753927fa0e85d155564e2e272a28d1802ca10daf4496794697cf8db5856cb6c1")
    }

    @Test func unknownAlgorithmsAndMissingNoncesAreRefused() {
        #expect(DigestChallenge.parse("Digest realm=\"r\", nonce=\"n\", algorithm=SHA-512-256") == nil)
        #expect(DigestChallenge.parse("Digest realm=\"r\"") == nil)
        #expect(DigestChallenge.parse("Basic realm=\"r\"") == nil)
    }

    @Test func thePasswordNeverAppears() throws {
        let creds = DigestCredentials(username: "u", password: "s3cret-pass")
        let c = try #require(DigestChallenge.parse("Digest realm=\"r\", nonce=\"n\", qop=\"auth\""))
        #expect(!"\(creds)".contains("s3cret"))
        #expect(!creds.authorization(for: c, method: "REGISTER", uri: "sip:r", cnonce: "c", nonceCount: 1).contains("s3cret"))
    }
}

@Suite("Telephone audio")
struct TelephoneAudioTests {
    @Test func muLawKnownValues() {
        #expect(MuLaw.encode(0) == 0xFF && MuLaw.decode(0xFF) == 0)
        #expect(MuLaw.decode(0x80) == 32_124 && MuLaw.decode(0x00) == -32_124)
        #expect(MuLaw.encode(Int16.max) == 0x80 && MuLaw.encode(Int16.min) == 0x00)
        for b in UInt8.min...UInt8.max where b != 0x7F { #expect(MuLaw.encode(MuLaw.decode(b)) == b) }   // 0x7F and 0xFF both mean 0
    }

    /// Speech-band audio through the whole telephone path (16 kHz → 8 kHz → μ-law → back) keeps a telephone-grade
    /// signal-to-noise ratio.
    @Test func telephonePathKeepsSpeechBandAudio() {
        let tone: [Int16] = (0..<16_000).map { i in Int16(8_000 * sin(2 * Double.pi * 440 * Double(i) / 16_000)) }
        let narrow = TelephoneResampler.downsample(tone)
        let back = TelephoneResampler.upsample(MuLaw.decode(MuLaw.encode(narrow)))
        #expect(narrow.count == 8_000 && back.count == 16_000)
        var signal = 0.0, noise = 0.0
        for i in 100..<15_900 { let s = Double(tone[i]), e = Double(back[i]) - s; signal += s * s; noise += e * e }
        let snr = 10 * log10(signal / noise)
        #expect(snr > 25, "SNR \(snr) dB")
    }

    @Test func rtpRoundTripAndBounds() throws {
        let p = RTPPacket(sequence: 65_535, timestamp: 160, ssrc: 0xDEAD_BEEF, payload: Data(repeating: 0xFF, count: 160))
        #expect(try RTPPacket.parse(p.encoded()) == p)
        #expect(throws: RTPPacket.ParseError.tooShort) { try RTPPacket.parse(Data([0x80, 0])) }
        #expect(throws: RTPPacket.ParseError.badVersion) { try RTPPacket.parse(Data([0x40] + Array(repeating: 0, count: 11))) }
        var padded = [UInt8](p.encoded()); padded[0] |= 0x20; padded += [0, 0, 3]
        #expect(try RTPPacket.parse(Data(padded)).payload.count == 160)
        var badPad = [UInt8](p.encoded()); badPad[0] |= 0x20; badPad[badPad.count - 1] = 250
        #expect(throws: RTPPacket.ParseError.badPadding) { try RTPPacket.parse(Data(badPad)) }
    }

    @Test func sdpOfferAnswer() throws {
        let s = try #require(SDPSession.parse(SDPSession(address: "198.51.100.7", port: 31_000).encoded(sessionID: 9)))
        #expect(s.address == "198.51.100.7" && s.port == 31_000 && s.acceptsPCMU && !s.secure)
        let g729 = "v=0\r\nc=IN IP4 1.2.3.4\r\nm=audio 4000 RTP/AVP 18\r\n"
        #expect(SDPSession.parse(Data(g729.utf8))?.acceptsPCMU == false)
        #expect(SDPSession.parse(Data("v=0\r\n".utf8)) == nil)
        #expect(SDPSession.parse(Data("v=0\r\nc=IN IP4 1.2.3.4\r\nm=audio 4000 RTP/SAVP 0\r\n".utf8))?.secure == true)
    }
}

@Suite("Telephone policy")
struct TelephonePolicyTests {
    @Test func numbersNormalizeAndMask() {
        #expect(PhoneNumber("416-555-0142")?.e164 == "+14165550142")
        #expect(PhoneNumber("1 (416) 555 0142") == owner)
        #expect(owner.masked == "+1 •••-•••-0142" && "\(owner)" == owner.masked && owner.areaCode == "416")
        for bad in ["911", "+44 20 7946 0958", "011 416 555 0142", "(116) 555-0142", "(416) 155-0142", "(411) 555-0142", "416-555-014", "4165550142x"] {
            #expect(PhoneNumber(bad) == nil, "\(bad)")
        }
    }

    @Test func onlyTheApprovedNumberCanBeDialled() {
        #expect(OutboundDialPolicy.check("416 555 0142", approved: owner) == .success(owner))
        #expect(OutboundDialPolicy.check("905 555 0100", approved: owner) == .failure(.notApproved))
        #expect(OutboundDialPolicy.check("416 555 0142", approved: nil) == .failure(.noApprovedNumber))
        for code in ["911", "112", "988", "411", "*67 416 555 0142", "#31#"] {
            #expect(OutboundDialPolicy.check(code, approved: owner) == .failure(.emergencyOrServiceCode), "\(code)")
        }
    }

    @Test func callerIDIsOnlyAClaim() {
        #expect(TelephoneTrust.initial(callerID: "14165550142", approved: owner) == .claimedOwner)
        #expect(TelephoneTrust.initial(callerID: "19055550100", approved: owner) == .stranger)
        #expect(TelephoneTrust.initial(callerID: nil, approved: owner) == .stranger)
        #expect(!TelephoneTrust.claimedOwner.allowsPersonalData && TelephoneTrust.verifiedOwner.allowsPersonalData)
        #expect(!TelephoneTrust.stranger.allowsConversation)
    }

    @Test func passphraseMatchesSpokenVariantsOnly() throws {
        let v = try #require(PassphraseVerifier.make(phrase: "Purple elephant, seven rivers!", salt: Data(repeating: 7, count: 16)))
        #expect(v.matches("purple elephant seven rivers"))
        #expect(v.matches("  PURPLE  Elephant.  Seven rivers "))
        #expect(!v.matches("purple elephant eight rivers"))
        #expect(PassphraseVerifier.make(phrase: "too short", salt: Data(repeating: 7, count: 16)) == nil)
        #expect(PassphraseVerifier.make(phrase: "three good words", salt: Data(count: 4)) == nil)
    }

    @Test func scriptsSayItIsAnAIAndRevealNothing() {
        let o = TelephoneScript.outboundOpening(name: "Sam", reason: .jobNews)
        #expect(o.contains("AI assistant") && o.contains("passphrase") && o.hasPrefix("Hi Sam"))
        #expect(TelephoneScript.strangerReply.contains("AI assistant"))
    }

    @Test func configurationIsValidatedAndSafeToLog() throws {
        #expect(throws: TelephonyConfiguration.Problem.badRegistrar) {
            try TelephonyConfiguration(registrar: "203.0.113.5", username: "u", lyraNumber: lyra, approvedNumber: owner, ownerName: "").validated()
        }
        #expect(throws: TelephonyConfiguration.Problem.sameNumbers) {
            try TelephonyConfiguration(registrar: "a.test", username: "u", lyraNumber: owner, approvedNumber: owner, ownerName: "").validated()
        }
        _ = try config.validated()
        #expect(!"\(config)".contains("100001") && !"\(config)".contains("5550142"))
    }
}

@Suite("Telephone line with a simulated carrier")
struct SimulatedCarrierTests {
    let carrier = SimulatedCarrier()
    let creds = DigestCredentials(username: config.username, password: password)

    @Test func registersWithDigestAuthentication() throws {
        var reg = SIPRegistration(config: config, credentials: creds, local: local, random: counter())
        let first = try wire(reg.start())
        #expect(first.header("Authorization") == nil && first.header("Expires") == "600")
        guard case .send(let second) = reg.handle(try wire(carrier.challenge(first))) else { Issue.record("no retry"); return }
        let retry = try wire(second)
        #expect(carrier.accepts(retry) && retry.cseq?.number == 2)
        var ok = SIPHeaders.response(to: retry, code: 200, reason: "OK", toTag: "carrier")
        ok.set("Expires", "300")
        #expect(reg.handle(try wire(ok)) == .registered(refreshAfterSeconds: 240))
        #expect(try wire(reg.stop()).header("Expires") == "0")
    }

    @Test func aWrongPasswordFailsWithoutLooping() throws {
        var reg = SIPRegistration(config: config, credentials: DigestCredentials(username: config.username, password: "wrong"), local: local, random: counter())
        let first = try wire(reg.start())
        guard case .send(let second) = reg.handle(carrier.challenge(first)) else { Issue.record("no retry"); return }
        #expect(!carrier.accepts(try wire(second)))
        guard case .failed = reg.handle(carrier.challenge(try wire(second))) else { Issue.record("looped"); return }
    }

    @Test func theOwnerCallsLYRA() throws {
        let (maybeCall, replies) = SIPCall.incoming(try wire(carrier.invite(from: "14165550142")), config: config, local: local, busy: false, random: counter())
        var call = try #require(maybeCall)
        #expect(replies.map(\.statusCode) == [100, 180] && call.trust == .claimedOwner)
        let events = call.answer()
        guard case .send(let ok) = events.first, case .mediaReady(let media) = events.last else { Issue.record("no answer"); return }
        let wired = try wire(ok)
        #expect(wired.statusCode == 200 && SIPMessage.tag(in: wired.header("To")!) != nil)
        #expect(SDPSession.parse(wired.body)?.port == local.mediaPort && media.port == 30_000)
        #expect(call.state == .active && !call.trust.allowsPersonalData)

        let verifier = try #require(PassphraseVerifier.make(phrase: "purple elephant seven rivers", salt: Data(repeating: 1, count: 16)))
        #expect(call.verify(spoken: "purple elephant six rivers", with: verifier) == .tryAgain)
        #expect(call.verify(spoken: "Purple elephant, seven rivers.", with: verifier) == .verified)
        #expect(call.trust.allowsPersonalData)

        var bye = SIPMessage(.request(method: "BYE", uri: "sip:100001_lyra@192.168.1.20"), headers: [
            .init("Via", "SIP/2.0/TLS 203.0.113.5:5061;branch=z9hG4bKbye"), .init("From", "<sip:14165550142@x>;tag=pstn1"),
            .init("To", wired.header("To")!), .init("Call-ID", "pstn-call-1"), .init("CSeq", "2 BYE"),
        ])
        bye = try wire(bye)
        let end = call.handle(bye)
        guard case .send(let byeOK) = end.first else { Issue.record("no 200 to BYE"); return }
        #expect(byeOK.statusCode == 200 && end.last == .ended(.remoteHangUp))
    }

    @Test func threeWrongPassphrasesLockTheCall() throws {
        var call = try #require(SIPCall.incoming(carrier.invite(from: "14165550142"), config: config, local: local, busy: false).call)
        _ = call.answer()
        let v = try #require(PassphraseVerifier.make(phrase: "purple elephant seven rivers", salt: Data(repeating: 1, count: 16)))
        #expect(call.verify(spoken: "a", with: v) == .tryAgain)
        #expect(call.verify(spoken: "b", with: v) == .tryAgain)
        #expect(call.verify(spoken: "c", with: v) == .lockedOut)
        #expect(call.verify(spoken: "purple elephant seven rivers", with: v) == .lockedOut)   // no fourth try
        #expect(!call.trust.allowsPersonalData)
    }

    @Test func strangersBusyAndUnusableCallsAreDeclined() throws {
        let stranger = SIPCall.incoming(carrier.invite(from: "19055550100"), config: config, local: local, busy: false)
        #expect(stranger.call == nil && stranger.replies.map(\.statusCode) == [603])
        let spoofFree = SIPCall.incoming(carrier.invite(from: "anonymous"), config: config, local: local, busy: false)
        #expect(spoofFree.replies.map(\.statusCode) == [603])
        #expect(SIPCall.incoming(carrier.invite(from: "14165550142"), config: config, local: local, busy: true).replies.map(\.statusCode) == [486])
        let srtpOnly = carrier.invite(from: "14165550142", sdp: SDPSession(address: "203.0.113.9", port: 30_000, secure: true))
        #expect(SIPCall.incoming(srtpOnly, config: config, local: local, busy: false).replies.map(\.statusCode) == [488])
        var garbage = carrier.invite(from: "14165550142"); garbage.headers.removeAll { $0.name == "Call-ID" }
        #expect(SIPCall.incoming(garbage, config: config, local: local, busy: false).replies.isEmpty)
    }

    @Test func callerCancelsWhileRinging() throws {
        let invite = carrier.invite(from: "14165550142")
        var call = try #require(SIPCall.incoming(invite, config: config, local: local, busy: false).call)
        var cancel = invite; cancel.start = .request(method: "CANCEL", uri: "sip:x@y"); cancel.set("CSeq", "1 CANCEL"); cancel.body = Data()
        let events = call.handle(try wire(cancel))
        let codes = events.compactMap { if case .send(let m) = $0 { m.statusCode } else { nil } }
        #expect(codes == [200, 487] && events.last == .ended(.unanswered))
    }

    @Test func lyraCallsTheOwner() throws {
        let result = SIPCall.outgoing(to: "+1 416 555 0142", config: config, credentials: creds, local: local, random: counter())
        guard case .success(var (call, invite)) = result else { Issue.record("refused"); return }
        let first = try wire(invite)
        #expect(first.method == "INVITE" && first.header("From")!.contains("LYRA") && SDPSession.parse(first.body)?.acceptsPCMU == true)
        if case .request(_, let uri) = first.start { #expect(uri.hasPrefix("sip:14165550142@")) }

        let challenged = call.handle(try wire(carrier.challenge(first, code: 407)))
        guard challenged.count == 2, case .send(let ack) = challenged[0], case .send(let second) = challenged[1] else { Issue.record("no auth retry"); return }
        #expect(ack.method == "ACK" && ack.header("Via") == first.header("Via"))
        let retry = try wire(second)
        #expect(carrier.accepts(retry, header: "Proxy-Authorization") && retry.cseq?.number == 2)

        _ = call.handle(try wire(SIPHeaders.response(to: retry, code: 180, reason: "Ringing", toTag: "owner")))
        #expect(call.state == .ringing)
        var ok = SIPHeaders.response(to: retry, code: 200, reason: "OK", toTag: "owner")
        ok.set("Contact", "<sip:14165550142@203.0.113.5:5061;transport=tls>")
        ok.body = SDPSession(address: "203.0.113.9", port: 31_234).encoded(sessionID: 5)
        let answered = call.handle(try wire(ok))
        guard case .send(let ack2) = answered.first, case .mediaReady(let media) = answered.last else { Issue.record("not answered"); return }
        #expect(ack2.method == "ACK" && ack2.cseq?.method == "ACK" && media.port == 31_234 && call.state == .active)
        #expect(call.trust == .claimedOwner)                    // answering the phone doesn't prove who answered

        let ended = call.hangUp()
        guard case .send(let bye) = ended.first else { Issue.record("no BYE"); return }
        let wiredBye = try wire(bye)
        #expect(wiredBye.method == "BYE" && SIPMessage.tag(in: wiredBye.header("To")!) == "owner" && ended.last == .ended(.localHangUp))
    }

    @Test func lyraCanOnlyCallTheApprovedNumber() {
        for number in ["905 555 0100", "911", "988", "+44 20 7946 0958"] {
            guard case .failure = SIPCall.outgoing(to: number, config: config, credentials: creds, local: local) else {
                Issue.record("LYRA would have called \(number)"); continue
            }
        }
    }

    @Test func unansweredAndDeclinedOutcomes() throws {
        for (code, reason) in [(480, CallEndReason.unanswered), (486, .busy), (603, .declined), (404, .unreachable)] {
            guard case .success(var (call, invite)) = SIPCall.outgoing(to: "4165550142", config: config, credentials: creds, local: local) else { continue }
            let events = call.handle(SIPHeaders.response(to: invite, code: code, reason: "x", toTag: "o"))
            #expect(events.last == .ended(reason) && events.contains { if case .send(let m) = $0 { m.method == "ACK" } else { false } })
        }
    }

    @Test func ringingOutboundCallIsCancelled() throws {
        guard case .success(var (call, invite)) = SIPCall.outgoing(to: "4165550142", config: config, credentials: creds, local: local) else { return }
        _ = call.handle(SIPHeaders.response(to: invite, code: 180, reason: "Ringing", toTag: "o"))
        let events = call.hangUp()
        guard case .send(let cancel) = events.first else { Issue.record("no CANCEL"); return }
        #expect(cancel.method == "CANCEL" && cancel.header("Via") == invite.header("Via") && events.last == .ended(.unanswered))
    }

    @Test func audioCrossesTheTelephoneLink() throws {
        // LYRA's 16 kHz voice → 8 kHz μ-law RTP → the carrier → back, packet by packet, in order.
        let voice: [Int16] = (0..<3_200).map { Int16(6_000 * sin(Double($0) * 0.19)) }
        let narrow = TelephoneResampler.downsample(voice)
        var packets: [Data] = []
        for (i, start) in stride(from: 0, to: narrow.count, by: 160).enumerated() {
            let chunk = Array(narrow[start..<min(start + 160, narrow.count)])
            packets.append(RTPPacket(sequence: UInt16(i), timestamp: UInt32(i) * RTPPacket.samplesPerPacket, ssrc: 7,
                                     payload: MuLaw.encode(chunk)).encoded())
        }
        let received = try packets.map(RTPPacket.parse)
        #expect(received.map(\.sequence) == Array(0..<10) && received.allSatisfy { $0.payload.count == 160 })
        let decoded = received.flatMap { MuLaw.decode($0.payload) }
        let maxError = zip(decoded, narrow).map { abs(Int($0) - Int($1)) }.max() ?? 0
        #expect(maxError < 400)                               // μ-law step size at this level
    }
}
