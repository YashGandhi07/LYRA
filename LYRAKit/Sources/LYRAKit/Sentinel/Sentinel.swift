import CryptoKit
import Foundation

// Module 4: Sentinel, job-message awareness. Message content (Mail, Messages, notifications) is UNTRUSTED:
// it is classified and summarised, never executed, never turned into a request, never used to authorise
// anything. The only output is a label, an urgency and (maybe) a privacy-safe notification.

public struct IncomingMessage: Sendable, Equatable {
    public enum Source: String, Sendable { case mail, messages }
    public var source: Source
    public var sender: String
    public var subject: String
    public var body: String
    public var receivedAt: Date
    public init(source: Source, sender: String, subject: String = "", body: String, receivedAt: Date) {
        self.source = source; self.sender = sender; self.subject = subject; self.body = body; self.receivedAt = receivedAt
    }
}

public enum JobCategory: String, Sendable, CaseIterable {
    case interviewInvite, jobOffer, recruiterOutreach, applicationUpdate, rejection, notJobRelated

    public var label: String {
        switch self {
        case .interviewInvite: "Interview invitation"
        case .jobOffer: "Job offer"
        case .recruiterOutreach: "Recruiter message"
        case .applicationUpdate: "Application update"
        case .rejection: "Application decision"
        case .notJobRelated: "Not job-related"
        }
    }
}

public struct Classification: Sendable, Equatable {
    public enum Method: String, Sendable { case rules, model, rulesAfterModelDisagreed }
    public var category: JobCategory
    public var confident: Bool
    public var method: Method
    public var scores: [JobCategory: Int]
    public var containsInstructions: Bool      // text that tries to instruct an assistant (flagged, never followed)
}

public enum JobRules {
    static let maxCharacters = 4_000           // longer messages are cut before analysis

    static let cues: [JobCategory: [(String, Int)]] = [
        .jobOffer: [("offer letter", 4), ("pleased to offer", 5), ("like to offer you", 5), ("extend an offer", 5),
                    ("offer of employment", 5), ("compensation package", 3), ("signing bonus", 3), ("accept the offer", 3),
                    ("formal offer", 4), ("start date", 1), ("base salary", 2)],
        .interviewInvite: [("interview", 2), ("phone screen", 3), ("schedule a call", 2), ("your availability", 2),
                           ("next round", 3), ("onsite", 2), ("technical screen", 3), ("book a time", 2),
                           ("meet the team", 2), ("invite you to", 2), ("time slots", 2), ("hiring manager", 1),
                           ("interview is confirmed", 3), ("schedule your interview", 3), ("interview is scheduled", 3),
                           ("reschedule", 1)],
        .rejection: [("unfortunately", 3), ("not moving forward", 5), ("move forward with other candidates", 6),
                     ("other candidates", 3), ("will not be proceeding", 5), ("position has been filled", 5),
                     ("regret to inform", 5), ("not been selected", 5), ("not selected", 4), ("decided not to", 3)],
        .applicationUpdate: [("received your application", 4), ("thank you for applying", 4), ("application received", 4),
                             ("application status", 3), ("under review", 3), ("reviewing your application", 4),
                             ("coding challenge", 3), ("assessment", 2), ("next steps", 1), ("your application", 2)],
        .recruiterOutreach: [("came across your profile", 5), ("i'm a recruiter", 5), ("i am a recruiter", 5),
                             ("recruiting for", 4), ("open to new opportunities", 4), ("would you be interested", 3),
                             ("opportunity that", 2), ("talent acquisition", 3), ("your background", 2), ("quick chat", 2)],
    ]
    /// Word stems (matched at a word start): "recruit" covers recruiter/recruiting, "opportunit" covers opportunities.
    static let jobContext = ["role", "position", "candidate", "application", "applying", "hiring", "recruit", "resume",
                             "job", "career", "opportunit", "offer", "company", "salary", "interview", "engineer",
                             "developer", "designer", "employ"]

    static func normalized(_ m: IncomingMessage) -> String {
        let raw = (m.subject + "\n" + m.body).prefix(maxCharacters)
        return String(raw).lowercased().replacingOccurrences(of: "’", with: "'")
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
    }

    public static func scores(_ m: IncomingMessage) -> [JobCategory: Int] {
        let t = normalized(m)
        var s: [JobCategory: Int] = [:]
        for (cat, list) in cues {
            s[cat] = list.reduce(0) { acc, cue in acc + (t.contains(cue.0) ? cue.1 : 0) }
        }
        // A rejection after an interview mentions "interview"; a decision outranks the history.
        if s[.rejection, default: 0] >= 5 { s[.interviewInvite] = 0; s[.applicationUpdate] = min(s[.applicationUpdate, default: 0], 2) }
        if s[.jobOffer, default: 0] >= 4 { s[.interviewInvite] = min(s[.interviewInvite, default: 0], 2) }
        return s
    }

    public static func classify(_ m: IncomingMessage) -> Classification {
        let s = scores(m)
        let t = normalized(m)
        let hasContext = jobContext.contains { t.range(of: "\\b\($0)", options: .regularExpression) != nil }
        let instructions = RequestScreen.any(RequestScreen.injectionPatterns, in: t)
            || t.range(of: #"\b(lyra|siri|assistant|ai)\b[,:]?\s+(please\s+)?(open|run|send|delete|forward|reply|click|call|transfer|pay)\b"#,
                       options: .regularExpression) != nil
        let ranked = s.sorted { ($0.value, $1.key.rawValue) > ($1.value, $0.key.rawValue) }
        guard let top = ranked.first, top.value >= 3, hasContext else {
            // Job vocabulary without a clear cue is uncertain (held-out finding: rules alone missed paraphrases).
            let weak = hasContext
            return Classification(category: .notJobRelated, confident: !weak, method: .rules, scores: s, containsInstructions: instructions)
        }
        let second = ranked.dropFirst().first?.value ?? 0
        let confident = top.value >= 4 && top.value - second >= 2
        return Classification(category: top.key, confident: confident, method: .rules, scores: s, containsInstructions: instructions)
    }
}

/// Optional second opinion for UNCERTAIN messages only (on-device model; see SystemSentinel.swift).
public protocol JobMessageLabeling: Sendable {
    func label(_ m: IncomingMessage) async throws -> JobCategory
}

public enum SentinelClassifier {
    /// Rules decide when they are confident. Otherwise the model may choose the label, with two limits:
    /// it can't call something a job offer unless the rules saw offer wording, and a model-only label can
    /// never raise urgency to high (UrgencyRules). The model's answer is a label and nothing else.
    public static func classify(_ m: IncomingMessage, labeler: (any JobMessageLabeling)?) async -> Classification {
        var c = JobRules.classify(m)
        guard !c.confident, let labeler, let label = try? await labeler.label(m) else { return c }
        if label == .jobOffer && c.scores[.jobOffer, default: 0] == 0 { c.method = .rulesAfterModelDisagreed; return c }
        c.category = label; c.method = .model
        return c
    }
}

// MARK: - Urgency, duplicates, notifications

public enum Urgency: Int, Sendable, Comparable {
    case none = 0, low, normal, high
    public static func < (a: Urgency, b: Urgency) -> Bool { a.rawValue < b.rawValue }
}

public enum UrgencyRules {
    static let soon = ["today", "tomorrow", "tonight", "within 24 hours", "within 48 hours", "by end of day", "asap",
                       "as soon as possible", "this afternoon", "this morning", "deadline", "expires", "by friday", "by monday"]

    public static func urgency(_ m: IncomingMessage, _ c: Classification) -> Urgency {
        let t = JobRules.normalized(m)
        let timeSensitive = soon.contains { t.contains($0) }
        let u = base(c.category, timeSensitive)
        return c.method == .model ? min(u, .normal) : u          // a model-only label never escalates to high
    }

    static func base(_ category: JobCategory, _ timeSensitive: Bool) -> Urgency {
        switch category {
        case .jobOffer: return .high
        case .interviewInvite: return timeSensitive ? .high : .normal
        case .applicationUpdate: return timeSensitive ? .normal : .low
        case .recruiterOutreach: return .low
        case .rejection: return .low
        case .notJobRelated: return .none
        }
    }
}

/// Remembers message fingerprints briefly (memory only) so the same message from Mail and Messages, or a
/// re-delivered one, alerts once. Only hashes are kept, never content.
public actor DuplicateFilter {
    private let seen: EphemeralStore<String>
    public init(ttl: Duration = .seconds(7 * 24 * 3600), capacity: Int = 500,
                now: @escaping @Sendable () -> ContinuousClock.Instant = { .now }) {
        seen = EphemeralStore(ttl: ttl, capacity: capacity, now: now)
    }

    public static func fingerprint(_ m: IncomingMessage) -> String {
        let subject = m.subject.lowercased().replacingOccurrences(of: #"^((re|fwd?|fw)\s*:\s*)+"#, with: "", options: .regularExpression)
        let body = m.body.lowercased().replacingOccurrences(of: #"[^a-z0-9]+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces).prefix(300)
        let sender = m.sender.lowercased().trimmingCharacters(in: .whitespaces)
        let digest = SHA256.hash(data: Data("\(sender)|\(subject)|\(body)".utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    /// True the first time a message is seen.
    public func isNew(_ m: IncomingMessage) async -> Bool {
        let f = Self.fingerprint(m)
        if await seen.values().contains(f) { return false }
        await seen.append(f)
        return true
    }
}

public struct SentinelNotification: Sendable, Equatable {
    public var title: String        // category only: no sender, no content on the lock screen
    public var body: String
}

public enum NotificationDecision: Sendable, Equatable {
    case notifyNow(SentinelNotification)
    case digest                     // included in the next briefing
    case silent
}

public struct NotificationPolicy: Sendable {
    public var quietStartHour = 22
    public var quietEndHour = 7
    public var maxAlertsPerHour = 3
    public var showSender = false   // off by default (privacy); the owner can turn it on
    public init() {}

    public func decide(_ c: Classification, urgency: Urgency, sender: String, at date: Date, alertsInLastHour: Int,
                       calendar: Calendar) -> NotificationDecision {
        guard c.category != .notJobRelated else { return .silent }
        let h = calendar.component(.hour, from: date)
        let quiet = quietStartHour > quietEndHour ? (h >= quietStartHour || h < quietEndHour) : (h >= quietStartHour && h < quietEndHour)
        let important = urgency == .high
        if alertsInLastHour >= maxAlertsPerHour { return important && alertsInLastHour < maxAlertsPerHour * 2 ? notify(c, sender) : .digest }
        if quiet && !important { return .digest }
        if urgency >= .normal { return notify(c, sender) }
        return .digest
    }

    func notify(_ c: Classification, _ sender: String) -> NotificationDecision {
        let who = showSender ? " from \(String(sender.prefix(40)))" : ""
        let label = c.method == .model ? "Possible \(c.category.label.lowercased())" : c.category.label
        return .notifyNow(SentinelNotification(title: label, body: "New message: \(label.lowercased())\(who). Open LYRA to read it."))
    }
}

/// End-to-end handling of one message: dedupe → classify → urgency → notification decision. No actions.
public actor Sentinel {
    let labeler: (any JobMessageLabeling)?
    let duplicates: DuplicateFilter
    let policy: NotificationPolicy
    let calendar: Calendar
    private var alerts: [Date] = []

    public init(labeler: (any JobMessageLabeling)?, duplicates: DuplicateFilter = DuplicateFilter(),
                policy: NotificationPolicy = NotificationPolicy(), calendar: Calendar = .current) {
        self.labeler = labeler; self.duplicates = duplicates; self.policy = policy; self.calendar = calendar
    }

    public struct Result: Sendable {
        public var duplicate: Bool
        public var classification: Classification?
        public var urgency: Urgency
        public var decision: NotificationDecision
    }

    public func process(_ m: IncomingMessage) async -> Result {
        guard await duplicates.isNew(m) else { return Result(duplicate: true, classification: nil, urgency: .none, decision: .silent) }
        let c = await SentinelClassifier.classify(m, labeler: labeler)
        let u = UrgencyRules.urgency(m, c)
        alerts.removeAll { m.receivedAt.timeIntervalSince($0) > 3600 }
        let d = policy.decide(c, urgency: u, sender: m.sender, at: m.receivedAt, alertsInLastHour: alerts.count, calendar: calendar)
        if case .notifyNow = d { alerts.append(m.receivedAt) }
        return Result(duplicate: false, classification: c, urgency: u, decision: d)
    }
}
