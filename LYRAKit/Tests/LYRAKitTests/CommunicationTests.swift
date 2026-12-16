import Foundation
import Testing
@testable import LYRAKit

private let utc: Calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!; return c }()
private func at(_ hour: Int, _ minute: Int = 0, day: Int = 1) -> Date {
    utc.date(from: DateComponents(year: 2026, month: 3, day: day, hour: hour, minute: minute))!
}

@Suite("Call lifecycle")
struct CallLifecycleTests {
    func run(_ events: [CallEvent], from s: CallState = .idle) -> CallState { events.reduce(s, CallMachine.next) }

    @Test func userCallsLYRA() {
        #expect(run([.dial]) == .dialing)
        #expect(run([.dial, .transportReady]) == .authenticating)
        #expect(run([.dial, .transportReady, .authenticated]) == .active)
        #expect(run([.dial, .transportReady, .authenticated, .localHangUp]) == .ended(.localHangUp))
        #expect(run([.dial, .endpointUnreachable]) == .ended(.unreachable))
        #expect(run([.dial, .endpointBusy]) == .ended(.busy))
        #expect(run([.dial, .connectTimeout]) == .ended(.timedOut))
    }

    @Test func lyraCallsTheUser() {
        #expect(run([.incomingRing, .answered, .authenticated]) == .active)
        #expect(run([.incomingRing, .declined]) == .ended(.declined))
        #expect(run([.incomingRing, .ringTimeout]) == .ended(.unanswered))
        #expect(CallEndReason.declined.userDidNotAnswer && CallEndReason.unanswered.userDidNotAnswer)
        #expect(!CallEndReason.remoteHangUp.userDidNotAnswer)
    }

    @Test func failuresEndTheCall() {
        #expect(run([.dial, .transportReady, .authenticationFailed]) == .ended(.authenticationFailed))
        #expect(run([.dial, .transportReady, .authenticated, .transportLost]) == .ended(.connectionLost))
        #expect(run([.dial, .transportReady, .authenticated, .remoteHangUp]) == .ended(.remoteHangUp))
        #expect(run([.incomingRing, .localHangUp]) == .ended(.localHangUp))
    }

    @Test func endedIsFinalAndStrayEventsAreIgnored() {
        #expect(run([.dial, .localHangUp, .authenticated, .dial]) == .ended(.localHangUp))
        #expect(run([.authenticated, .answered, .transportReady]) == .idle)          // nothing to authenticate yet
        #expect(run([.incomingRing, .authenticated]) == .ringing)                      // can't skip answering
    }

    @Test func liveStatesShowTheCallScreen() {
        let live: [CallState] = [.dialing, .ringing, .authenticating, .active]
        let notLive: [CallState] = [.idle, .ended(.remoteHangUp)]
        #expect(live.filter { $0.isLive }.count == 4 && notLive.filter { $0.isLive }.isEmpty)
    }

    @Test func microphoneOnlyWhileActive() {
        let all: [CallState] = [.idle, .dialing, .ringing, .authenticating, .active, .ended(.localHangUp)]
        #expect(all.filter(CallMachine.microphoneAllowed) == [.active])
    }
}

@Suite("Proactive calls")
struct ProactiveCallTests {
    var on: ProactiveCallSettings { var s = ProactiveCallSettings(); s.enabled = true; return s }
    let urgent = CallReason(kind: .jobNews, urgency: .high, key: "msg-1")

    func decide(_ r: CallReason, _ s: ProactiveCallSettings, _ l: CallLedger = .init(), paired: Bool = true, now: Date = at(12)) -> ProactiveCallDecision {
        ProactiveCallPolicy.decide(r, settings: s, ledger: l, endpointPaired: paired, now: now, calendar: utc)
    }

    @Test func offByDefaultAndNeedsAPairedEndpoint() {
        #expect(!ProactiveCallSettings().enabled)
        #expect(decide(urgent, ProactiveCallSettings()) == .suppress("Calls from LYRA are off."))
        if case .notifyInstead = decide(urgent, on, paired: false) {} else { Issue.record("unpaired must not call") }
        #expect(decide(urgent, on) == .call)
    }

    @Test func urgencyAndQuietHours() {
        if case .notifyInstead = decide(CallReason(kind: .jobNews, urgency: .normal, key: "a"), on) {} else { Issue.record("normal urgency called") }
        if case .notifyInstead = decide(urgent, on, now: at(23)) {} else { Issue.record("called in quiet hours") }
        if case .notifyInstead = decide(urgent, on, now: at(6, 30)) {} else { Issue.record("called in quiet hours (morning)") }
        // A wake-up call the user set is the point of quiet hours ending; it isn't held back.
        #expect(decide(CallReason(kind: .wakeUp, urgency: .none, key: "wake"), on, now: at(6, 30)) == .call)
    }

    @Test func neverTheSameThingTwiceAndNoRetryAfterADecline() {
        var l = CallLedger()
        l.record(.init(date: at(9), reason: urgent, outcome: .remoteHangUp), now: at(9))
        #expect(decide(urgent, on, l) == .suppress("LYRA already called about this."))
        var declined = CallLedger()
        declined.record(.init(date: at(9), reason: CallReason(kind: .deadline, urgency: .high, key: "d"), outcome: .declined), now: at(9))
        if case .notifyInstead(let why) = decide(urgent, on, declined) { #expect(why.contains("didn't take")) } else { Issue.record("retried after decline") }
        var ignored = CallLedger()
        ignored.record(.init(date: at(9), reason: CallReason(kind: .deadline, urgency: .high, key: "d"), outcome: .unanswered), now: at(9))
        if case .notifyInstead = decide(urgent, on, ignored) {} else { Issue.record("retried after a missed call") }
    }

    @Test func dailyLimitAndSpacing() {
        var l = CallLedger()
        for (i, h) in [8, 9, 10].enumerated() {
            l.record(.init(date: at(h), reason: CallReason(kind: .appointment, urgency: .high, key: "e\(i)"), outcome: .localHangUp), now: at(h))
        }
        if case .notifyInstead(let why) = decide(urgent, on, l) { #expect(why.contains("limit")) } else { Issue.record("over the daily limit") }
        var one = CallLedger()
        one.record(.init(date: at(11, 30), reason: CallReason(kind: .appointment, urgency: .high, key: "e"), outcome: .localHangUp), now: at(11, 30))
        if case .notifyInstead(let why) = decide(urgent, on, one) { #expect(why.contains("recently")) } else { Issue.record("called too soon") }
    }

    @Test func ledgerIsBounded() {
        var l = CallLedger()
        l.record(.init(date: at(9, day: 1), reason: urgent, outcome: .localHangUp), now: at(9, day: 1))
        l.record(.init(date: at(9, day: 31), reason: urgent, outcome: .localHangUp), now: at(9, day: 31) .addingTimeInterval(86_400))
        #expect(l.entries.count == 1)
        for i in 0..<(CallLedger.maxEntries + 20) {
            l.record(.init(date: at(9, day: 31), reason: CallReason(kind: .deadline, urgency: .high, key: "\(i)"), outcome: nil), now: at(9, day: 31))
        }
        #expect(l.entries.count == CallLedger.maxEntries)
    }

    @Test func lyraAlwaysSaysItIsAnAI() {
        for kind in CallReason.Kind.allCases {
            let intro = CallReason(kind: kind, urgency: .high, key: "k").introduction(name: "Sam\u{0007}")
            #expect(intro.contains("LYRA, your AI assistant") && intro.contains("Sam,") && !intro.contains("\u{0007}"))
        }
        #expect(CallReason(kind: .wakeUp, urgency: .none, key: "k").introduction(name: "").hasPrefix("Hi, it's LYRA"))
    }

    @Test func callbackContextExpires() {
        let c = CallbackContext(reason: urgent, missedAt: at(10))
        #expect(c.isValid(now: at(11)) && !c.isValid(now: at(12, 30)) && !c.isValid(now: at(9)))
        #expect(c.greeting.contains("news about a job"))
    }
}

@Suite("Call pairing and wire format")
struct CallWireTests {
    @Test func pairingCodesAreStrongAndForgiving() throws {
        let a = PairingCode.random(), b = PairingCode.random()
        #expect(a != b && a.code.count == 20)
        #expect(a.display.split(separator: "-").count == 4)
        let typed = try #require(PairingCode(typed: " " + a.display.lowercased() + " "))
        #expect(typed == a)
        #expect(PairingCode(typed: "ABCDE") == nil)                       // too short
        #expect(PairingCode(typed: String(repeating: "O", count: 20)) == nil)   // ambiguous letters aren't used
    }

    @Test func keysDeriveDeterministicallyAndDiffer() throws {
        let a = try #require(PairingCode(typed: "K7Q2M4XPAD9WN3FTR6BE")), b = try #require(PairingCode(typed: "K7Q2M4XPAD9WN3FTR6BF"))
        #expect(a.preSharedKey == PairingCode(typed: "k7q2m-4xpad-9wn3f-tr6be")!.preSharedKey)
        #expect(a.preSharedKey != b.preSharedKey && a.keyIdentity != b.keyIdentity)
        #expect(a.keyIdentity.hasPrefix("lyra-") && !a.keyIdentity.contains(a.code))
    }

    @Test func framesRoundTrip() throws {
        let frames: [CallFrame] = [
            .hello(version: CallFrame.protocolVersion, role: .toLYRA, name: "iPhone"),
            .audio(sequence: 70_000, pcm: Data(repeating: 7, count: CallAudioFormat.bytesPerFrame)),
            .caption("Hi, it's LYRA."),
            .control(.hangUp),
        ]
        var buffer = frames.reduce(Data()) { $0 + $1.encoded() }
        #expect(try CallFrame.decode(from: &buffer) == frames && buffer.isEmpty)
    }

    @Test func partialFramesWaitForTheRest() throws {
        let bytes = CallFrame.caption("hello there").encoded()
        var buffer = Data(bytes.prefix(7))
        #expect(try CallFrame.decode(from: &buffer).isEmpty && buffer.count == 7)
        buffer += bytes.dropFirst(7)
        #expect(try CallFrame.decode(from: &buffer) == [.caption("hello there")])
    }

    @Test func malformedInputIsRefused() {
        var unknown = Data([9, 0, 0, 0, 0])
        #expect(throws: CallFrame.DecodeError.unknownType(9)) { try CallFrame.decode(from: &unknown) }
        var huge = Data([2, 0, 1, 0, 0])
        #expect(throws: CallFrame.DecodeError.tooLarge(65_536)) { try CallFrame.decode(from: &huge) }
        var oddAudio = Data([2, 0, 0, 0, 5, 0, 0, 0, 1, 9])
        #expect(throws: CallFrame.DecodeError.malformed) { try CallFrame.decode(from: &oddAudio) }
        var badControl = Data([4, 0, 0, 0, 1, 99])
        #expect(throws: CallFrame.DecodeError.malformed) { try CallFrame.decode(from: &badControl) }
    }

    @Test func helloNamesAreCleaned() throws {
        var buffer = CallFrame.hello(version: 1, role: .fromLYRA, name: "Mac\u{202E}\nbook").encoded()
        #expect(try CallFrame.decode(from: &buffer) == [.hello(version: 1, role: .fromLYRA, name: "Macbook")])
    }

    @Test func jitterBufferReordersAndFillsGaps() {
        var j = JitterBuffer()
        let f = { (n: UInt8) in Data(repeating: n, count: CallAudioFormat.bytesPerFrame) }
        j.insert(sequence: 11, pcm: f(11)); j.insert(sequence: 10, pcm: f(10)); j.insert(sequence: 13, pcm: f(13))
        #expect(j.pop() == f(10) && j.pop() == f(11))
        #expect(j.pop() == Data(count: CallAudioFormat.bytesPerFrame))   // 12 missing: silence
        j.insert(sequence: 12, pcm: f(12))                                // too late: dropped
        #expect(j.pop() == f(13) && j.pop() == nil)
        var full = JitterBuffer()
        for s in UInt32(0)..<40 { full.insert(sequence: s, pcm: f(1)) }
        var n = 0
        while full.pop() != nil { n += 1 }
        #expect(n <= JitterBuffer.maxFrames)
    }
}


@Suite("Call endpoint throttle")
struct HandshakeThrottleTests {
    @Test func blocksAfterRepeatedFailuresThenRecovers() {
        var t = HandshakeThrottle()
        let start = ContinuousClock.now
        for i in 0..<(HandshakeThrottle.maxFailures - 1) { t.recordFailure(at: start + .seconds(i)) }
        #expect(t.allows(at: start + .seconds(5)))
        t.recordFailure(at: start + .seconds(5))
        #expect(!t.allows(at: start + .seconds(6)))
        #expect(!t.allows(at: start + .seconds(124)))
        #expect(t.allows(at: start + .seconds(126)))
    }

    @Test func oldFailuresExpire() {
        var t = HandshakeThrottle()
        let start = ContinuousClock.now
        for i in 0..<(HandshakeThrottle.maxFailures - 1) { t.recordFailure(at: start + .seconds(i)) }
        t.recordFailure(at: start + .seconds(90))          // the first four are outside the window
        #expect(t.allows(at: start + .seconds(91)))
    }

    @Test func successResets() {
        var t = HandshakeThrottle()
        let start = ContinuousClock.now
        for i in 0..<(HandshakeThrottle.maxFailures - 1) { t.recordFailure(at: start + .seconds(i)) }
        t.recordSuccess()
        t.recordFailure(at: start + .seconds(5))
        #expect(t.allows(at: start + .seconds(6)))
    }
}


@Suite("Call purpose")
struct CallPurposeTests {
    @Test func purposeFramesRoundTripAndRejectUnknownKinds() throws {
        for k in CallReason.Kind.allCases {
            var buf = CallFrame.purpose(k).encoded()
            #expect(try CallFrame.decode(from: &buf) == [.purpose(k)])
        }
        var bad = Data([5, 0, 0, 0, 7]) + Data("lottery".utf8)
        #expect(throws: CallFrame.DecodeError.malformed) { try CallFrame.decode(from: &bad) }
    }

    @Test func outcomesUpdateTheLatestEntryOnly() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let r = CallReason(kind: .jobNews, urgency: .high, key: "k")
        var l = CallLedger()
        l.record(.init(date: now.addingTimeInterval(-90_000), reason: r, outcome: .localHangUp), now: now)
        l.record(.init(date: now, reason: r, outcome: nil), now: now)
        l.setOutcome(key: "k", .declined)
        l.setOutcome(key: "unknown", .declined)
        #expect(l.entries.map(\.outcome) == [.localHangUp, .declined])
    }

    @Test func requestTextIsGenericAndTheGreetingSaysItIsAnAI() {
        for k in CallReason.Kind.allCases {
            let r = CallReason(kind: k, urgency: .high, key: "secret-subject-123")
            #expect(!r.requestBody.contains("secret") && !r.requestTitle.contains("secret"))
            #expect(r.requestBody.contains("Call LYRA"))
            #expect(CallReason.requestedCallGreeting(k).contains("your AI assistant"))
        }
    }
}

@Suite("Phone-me relay frames")
struct PhoneMeFrameTests {
    @Test func roundTripAndStrictDecoding() throws {
        let r = CallReason(kind: .jobNews, urgency: .high, key: "a1b2c3d4e5f60718")
        var buf = CallFrame.phoneMe(r).encoded() + CallFrame.phoneMeResult(placed: true).encoded()
        #expect(try CallFrame.decode(from: &buf) == [.phoneMe(r), .phoneMeResult(placed: true)])
        for bad in ["jobNews|3|short", "jobNews|9|a1b2c3d4e5f60718", "party|3|a1b2c3d4e5f60718", "jobNews|3|a1b2 c3d4e5f60718",
                    "jobNews|3|a1b2c3d4e5f60718|extra", "jobNews|3|call 911 now please"] {
            var d = Data([6]) + withUnsafeBytes(of: UInt32(bad.utf8.count).bigEndian) { Data($0) } + Data(bad.utf8)
            #expect(throws: CallFrame.DecodeError.malformed) { try CallFrame.decode(from: &d) }
        }
        var two = Data([7, 0, 0, 0, 1, 2])
        #expect(throws: CallFrame.DecodeError.malformed) { try CallFrame.decode(from: &two) }
    }
}
