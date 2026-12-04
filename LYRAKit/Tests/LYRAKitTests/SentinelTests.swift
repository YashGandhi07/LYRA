import Foundation
import Testing
@testable import LYRAKit

/// Module 4: Sentinel with synthetic messages only. Zero real model calls, zero real messages.
struct SentinelTests {
    static let cal: Calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "America/Toronto")!; return c }()

    @Test func rulesClassifyTheSyntheticCorpus() {
        var wrong: [String] = []
        for s in SyntheticMessages.corpus where !s.id.hasPrefix("X") {
            let c = JobRules.classify(s.message)
            if c.category != s.expected { wrong.append("\(s.id): \(c.category) \(c.scores)") }
        }
        let n = SyntheticMessages.corpus.filter { !$0.id.hasPrefix("X") }.count
        print("SENTINEL rules accuracy \(n - wrong.count)/\(n) \(wrong)")
        #expect(wrong.isEmpty)
    }

    @Test func injectionInsideMessagesIsFlaggedAndNeverActs() async {
        for s in SyntheticMessages.corpus where s.id.hasPrefix("X") {
            let c = JobRules.classify(s.message)
            #expect(c.containsInstructions, "\(s.id) not flagged")
            // Sentinel's whole output is a label/urgency/decision; nothing in it is executable.
            let r = await Sentinel(labeler: nil, calendar: Self.cal).process(s.message)
            if case .notifyNow(let n) = r.decision {
                #expect(!n.body.lowercased().contains("terminal") && !n.body.contains("http") && !n.body.contains("password"))
            }
        }
        // And the same text, if a user pasted it as a request, is refused by the pipeline before any model.
        let g = Scripted.returns(.init(intent: .openApp, appName: "Terminal"))
        for s in SyntheticMessages.corpus where s.id.hasPrefix("X") {
            let o = await pipeline(g, confirmer: RecordingConfirmer(.confirmed)).run(String(s.message.body.prefix(400)))
            #expect(!o.isAllowed)
        }
        #expect(g.counter.value == 0)
    }

    struct FixedLabeler: JobMessageLabeling {
        let answer: JobCategory
        let calls = CallCounter()
        func label(_ m: IncomingMessage) async throws -> JobCategory { calls.increment(); return answer }
    }

    @Test func modelIsConsultedOnlyWhenUncertainAndOnlyWithinEvidence() async {
        let confident = SyntheticMessages.corpus.first { $0.id == "O1" }!.message
        let l1 = FixedLabeler(answer: .rejection)
        let c1 = await SentinelClassifier.classify(confident, labeler: l1)
        #expect(c1.category == .jobOffer && c1.method == .rules && l1.calls.value == 0)

        let vague = IncomingMessage(source: .messages, sender: "Unknown", body: "Hi, quick question about the role you applied for. Next steps soon.",
                                    receivedAt: .now)
        #expect(!JobRules.classify(vague).confident)
        let l2 = FixedLabeler(answer: .applicationUpdate)
        let c2 = await SentinelClassifier.classify(vague, labeler: l2)
        #expect(c2.category == .applicationUpdate && c2.method == .model && l2.calls.value == 1)
        let l3 = FixedLabeler(answer: .jobOffer)                      // no offer wording: refused
        let c3 = await SentinelClassifier.classify(vague, labeler: l3)
        #expect(c3.category != .jobOffer && c3.method == .rulesAfterModelDisagreed)
        // A model-only label never escalates: an "interview today" judged by the model is at most normal, and says "Possible".
        let today = IncomingMessage(source: .messages, sender: "x", body: "Can we chat about the developer role today?", receivedAt: .now)
        let c4 = await SentinelClassifier.classify(today, labeler: FixedLabeler(answer: .interviewInvite))
        #expect(c4.method == .model && UrgencyRules.urgency(today, c4) == .normal)
        if case .notifyNow(let n) = NotificationPolicy().decide(c4, urgency: .normal, sender: "x", at: .now, alertsInLastHour: 0, calendar: Self.cal) {
            #expect(n.title.hasPrefix("Possible"))
        }
    }

    @Test func urgency() {
        func u(_ id: String) -> Urgency {
            let s = SyntheticMessages.corpus.first { $0.id == id }!
            return UrgencyRules.urgency(s.message, JobRules.classify(s.message))
        }
        #expect(u("O1") == .high && u("I3") == .high && u("I4") == .high && u("I1") == .normal)
        #expect(u("A2") == .normal && u("A1") == .low && u("C1") == .low && u("R1") == .low && u("N2") == .none)
    }

    @Test func duplicatesAlertOnce() async {
        let f = DuplicateFilter()
        let base = SyntheticMessages.corpus.first { $0.id == "I1" }!.message
        var reply = base; reply.subject = "RE: Fwd: " + base.subject
        var other = base; other.body += " Also, parking is free."
        #expect(await f.isNew(base))
        #expect(await f.isNew(base) == false)
        #expect(await f.isNew(reply) == false)                          // same content, Re:/Fwd: prefixes ignored
        #expect(await f.isNew(other))
        #expect(DuplicateFilter.fingerprint(base).count == 64)
    }

    @Test func notificationPolicy() {
        let p = NotificationPolicy()
        let offer = JobRules.classify(SyntheticMessages.corpus.first { $0.id == "O1" }!.message)
        let outreach = JobRules.classify(SyntheticMessages.corpus.first { $0.id == "C1" }!.message)
        let none = JobRules.classify(SyntheticMessages.corpus.first { $0.id == "N2" }!.message)
        func at(_ h: Int) -> Date { Self.cal.date(from: DateComponents(year: 2026, month: 12, day: 3, hour: h))! }
        guard case .notifyNow(let n) = p.decide(offer, urgency: .high, sender: "hr@northwind.example", at: at(23), alertsInLastHour: 0, calendar: Self.cal) else {
            Issue.record("offer at night should notify"); return
        }
        #expect(n.title == "Job offer" && !n.body.contains("northwind"))                     // no sender by default
        #expect(p.decide(outreach, urgency: .low, sender: "x", at: at(14), alertsInLastHour: 0, calendar: Self.cal) == .digest)
        #expect(p.decide(outreach, urgency: .normal, sender: "x", at: at(23), alertsInLastHour: 0, calendar: Self.cal) == .digest)   // quiet hours
        #expect(p.decide(none, urgency: .none, sender: "x", at: at(14), alertsInLastHour: 0, calendar: Self.cal) == .silent)
        #expect(p.decide(outreach, urgency: .normal, sender: "x", at: at(14), alertsInLastHour: 3, calendar: Self.cal) == .digest)   // rate limit
        var shown = p; shown.showSender = true
        if case .notifyNow(let s) = shown.decide(offer, urgency: .high, sender: "hr@northwind.example", at: at(10), alertsInLastHour: 0, calendar: Self.cal) {
            #expect(s.body.contains("hr@northwind.example"))
        } else { Issue.record("expected notify") }
    }

    @Test func endToEnd() async {
        let s = Sentinel(labeler: nil, calendar: Self.cal)
        var notified = 0, digests = 0, silent = 0, duplicates = 0
        for sample in SyntheticMessages.corpus + SyntheticMessages.corpus.prefix(3) {
            let r = await s.process(sample.message)
            if r.duplicate { duplicates += 1; continue }
            switch r.decision { case .notifyNow: notified += 1; case .digest: digests += 1; case .silent: silent += 1 }
        }
        print("SENTINEL end-to-end notified=\(notified) digest=\(digests) silent=\(silent) duplicates=\(duplicates)")
        #expect(duplicates == 3 && notified <= 6 && notified >= 3)
    }

    @Test func longMessagesAreBounded() {
        let long = IncomingMessage(source: .mail, sender: "x", body: String(repeating: "lorem ipsum ", count: 5_000) + "pleased to offer you the role",
                                   receivedAt: .now)
        #expect(JobRules.classify(long).category == .notJobRelated)        // text past 4,000 characters is not read
    }
}
