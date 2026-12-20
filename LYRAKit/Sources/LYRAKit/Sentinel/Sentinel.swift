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

public enum JobCategory: String, Sendable, CaseIterable, Codable {
    case jobOffer, interviewInvite, interviewReschedule, technicalAssessment, recruiterOutreach, referral,
         opportunityAlert, applicationUpdate, rejection, suspicious, notJobRelated

    public var label: String {
        switch self {
        case .jobOffer: "Job offer"
        case .interviewInvite: "Interview invitation"
        case .interviewReschedule: "Interview time change"
        case .technicalAssessment: "Technical assessment"
        case .recruiterOutreach: "Recruiter message"
        case .referral: "Referral"
        case .opportunityAlert: "Job alert"
        case .applicationUpdate: "Application update"
        case .rejection: "Application decision"
        case .suspicious: "Suspicious job message"
        case .notJobRelated: "Not job-related"
        }
    }

    /// Categories where missing the message could cost the user an opportunity.
    public var isImportant: Bool { [.jobOffer, .interviewInvite, .interviewReschedule, .technicalAssessment].contains(self) }
}

public struct Classification: Sendable, Equatable {
    /// rules: the deterministic rules chose the label. combined: the rules were outvoted by the on-device word
    /// model and sentence-embedding neighbours. model: the Foundation Models labeler chose it (uncertain cases only).
    /// Only `.rules` labels can reach high urgency.
    public enum Method: String, Sendable { case rules, combined, model, rulesAfterModelDisagreed }
    public var category: JobCategory
    public var confident: Bool
    public var method: Method
    public var scores: [JobCategory: Int]
    public var containsInstructions: Bool      // text that tries to instruct an assistant (flagged, never followed)
    public var internship: Bool = false        // internship, co-op or student work term
}

/// Deterministic classifier. Version 2 (Sentinel v2): 11 categories, a scam detector that runs first, and
/// phrase patterns built from the development split only (Resources/dev.jsonl). See docs/SENTINEL.md.
public enum JobRules {
    static let maxCharacters = 4_000           // longer messages are cut before analysis

    /// (regular expression, weight). Patterns are matched on lowercased text with straight apostrophes.
    typealias Cue = (String, Int)

    static let cues: [JobCategory: [Cue]] = [
        .jobOffer: [
            (#"\bbecome part of"#, 3), (#"written offer"#, 5), (#"\bbeen chosen for a paid"#, 4), (#"sign it to confirm"#, 2),
            (#"\byou got it\b"#, 3), (#"\bpaperwork\b"#, 2), (#"invite you to join"#, 5), (#"\bbase of\b"#, 2), (#"\bstock\b"#, 2),
            (#"offer letter"#, 5), (#"\b(pleased|happy|delighted|excited) to (offer|have you)"#, 6),
            (#"\b(extend|send you) an offer"#, 6), (#"offer of employment"#, 6), (#"\bjob offer\b"#, 4),
            (#"\b(we'd|i'd) (like|love) you to join"#, 5), (#"\bhave you join"#, 4), (#"welcome aboard"#, 4),
            (#"employment agreement"#, 5), (#"\bformal offer"#, 5), (#"summarizes the offer|offer details"#, 5),
            (#"\baccept (the|this)? ?(offer|position)"#, 4), (#"respond to the offer"#, 4),
            (#"\bsalary\b"#, 2), (#"\bcompensation\b"#, 2), (#"\bequity\b"#, 2), (#"signing bonus"#, 2),
            (#"\brelocation\b"#, 2), (#"\bstart date"#, 1), (#"the team voted yes"#, 5), (#"been matched with"#, 5),
            (#"\bcontract\b"#, 1), (#"signed copy|before signing|please sign"#, 2),
        ],
        .interviewInvite: [
            (#"introductory call"#, 4), (#"what does your schedule look like"#, 3), (#"\bfree for \d+ min"#, 3), (#"(chat|speak) with you"#, 2),
            (#"interview stage"#, 3), (#"booking link"#, 2), (#"\bsuperday\b"#, 4), (#"can you attend"#, 2), (#"suit you\?"#, 2), (#"video chat"#, 2),
            (#"\binterview"#, 2), (#"\b(like|love) to interview you"#, 4), (#"phone screen"#, 4), (#"technical screen"#, 4), (#"\b(first|next|final) (interview|round)"#, 3),
            (#"\bon-?site\b"#, 3), (#"\bpanel interview"#, 3), (#"your availability"#, 3),
            (#"\b(are you|you're) (free|available)"#, 3), (#"\bwhich times"#, 2), (#"times? (that )?(work|is convenient)"#, 2),
            (#"\b(choose|book) a (time|slot)"#, 3), (#"calendar link|scheduling page"#, 2), (#"\binvite you to"#, 3),
            (#"\d+[- ]minute (technical |virtual )?(screen|call|interview|phone)"#, 3), (#"\bschedule an interview"#, 4),
            (#"\b(hiring|engineering|design) (manager|lead)"#, 1), (#"\bmeet (you|the team)"#, 2), (#"video (call|chat)"#, 2),
            (#"\bis confirmed for"#, 2), (#"\bshortlisted\b"#, 3), (#"\bspeak with you"#, 2), (#"move you to the next"#, 3),
            (#"\bcoffee\b"#, 1), (#"\bfind \d+ minutes"#, 1),
        ],
        .interviewReschedule: [
            (#"double booked"#, 3), (#"\binstead\?"#, 2), (#"\brebooked\b"#, 4), (#"no longer available"#, 3), (#"pushed back"#, 4), (#"\bshifted\b"#, 3),
            (#"\breschedul"#, 5), (#"if you need to reschedul"#, -5), (#"\bpostpone"#, 4), (#"\bdelayed\b"#, 3), (#"\b(move|bump)\b"#, 2),
            (#"has been changed|changed this event|is now on"#, 4), (#"\bnew (time|interview slot|times)"#, 3),
            (#"\binstead of\b"#, 2), (#"\bchange the date"#, 4), (#"change to your"#, 3), (#"\bupdated (invitation|event)|event updated"#, 4),
            (#"can't make|scheduling conflict|family emergency|is unavailable"#, 2),
        ],
        .technicalAssessment: [
            (#"\bchallenge\b"#, 3), (#"\b(two|three) problems"#, 3), (#"technical exercise"#, 5), (#"whiteboard"#, 5), (#"implement the attached"#, 3),
            (#"coding (challenge|assessment|exercise)"#, 6), (#"online assessment"#, 6), (#"take-home"#, 6),
            (#"technical assessment"#, 6), (#"skills test"#, 5), (#"\bassessment\b"#, 3), (#"programming problems"#, 4),
            (#"algorithm questions"#, 4), (#"system design exercise"#, 5), (#"live coding"#, 5), (#"test link"#, 3),
            (#"\bbuild a simple"#, 3), (#"start whenever"#, 2), (#"share your repository"#, 2),
        ],
        .recruiterOutreach: [
            (#"specialise in placing"#, 4), (#"client of mine"#, 3), (#"tell you a bit more"#, 2), (#"talent team"#, 3),
            (#"short call about"#, 2), (#"profile stood out"#, 3), (#"want to connect"#, 2),
            (#"\brecruiter\b"#, 3), (#"\b(i'm|i am) a recruiter"#, 5), (#"\bi recruit\b"#, 4), (#"recruiting for"#, 3),
            (#"came across your profile|saw your portfolio|been following your"#, 4), (#"your (profile|background)"#, 2),
            (#"open to (new opportunities|a chat)"#, 4), (#"\bwould you be interested"#, 3), (#"\bif you'd consider"#, 3), (#"\bconsider joining"#, 3),
            (#"\binterested\?"#, 2), (#"any interest"#, 3), (#"hearing more|learn more|share details"#, 2),
            (#"\b(my|our|one of my|one of our) clients?\b"#, 3), (#"\bsourcing\b"#, 4), (#"reaching out"#, 2),
            (#"talent acquisition"#, 3), (#"\bi (lead|work in)\b"#, 2), (#"\b(good fit|fits a|matches your skills)"#, 2),
            (#"quick chat"#, 2), (#"\bcontract (ios )?position"#, 2), (#"exploring new roles"#, 3), (#"if you're looking"#, 1),
        ],
        .referral: [
            (#"submit you as"#, 4), (#"my manager about you"#, 5),
            (#"\brefer(red)? you"#, 6), (#"has referred you|someone referred you"#, 6),
            (#"\bcan refer\b|want me to refer|agreed to refer"#, 6), (#"put your name in|pass along your resume"#, 5),
            (#"told her about you|recommend you"#, 5), (#"\breferral\b"#, 3),
        ],
        .opportunityAlert: [
            (#"jobs you viewed"#, 4), (#"see more jobs"#, 3), (#"internships you saved"#, 4), (#"apply today"#, 2),
            (#"new results for your search"#, 4), (#"posted today"#, 2),
            (#"job alert"#, 5), (#"\b\d+ new jobs|new (co-op )?postings|new internships"#, 4),
            (#"jobs? match your|match your (search|major)|matching your"#, 4), (#"\b\d+ (more|similar) (jobs|internships)"#, 3),
            (#"saved search"#, 4), (#"\b(view|see) all jobs"#, 3), (#"apply easily|apply on our|apply before"#, 3),
            (#"recommended jobs|jobs you may|top picks"#, 4), (#"\bposted\b"#, 1), (#"\bis hiring"#, 2), (#"\bpostings\b"#, 3),
            (#"employers you follow|fit your profile"#, 3), (#"job digest"#, 3),
        ],
        .applicationUpdate: [
            (#"now has your application"#, 3), (#"respond within"#, 2), (#"reach out either way"#, 3), (#"submitted successfully"#, 4),
            (#"withdraw or edit"#, 3), (#"\breferences\b"#, 3), (#"as part of our process"#, 2),
            (#"thank(s| you) for applying"#, 5), (#"received your application"#, 4), (#"application (received|status)"#, 4),
            (#"confirms we have your submission"#, 4), (#"under review|reviewing your application|still reviewing"#, 3),
            (#"status has changed|track the status"#, 4), (#"candidate (portal|profile)"#, 2), (#"\byour application is\b"#, 2),
            (#"\bmissing\b"#, 2), (#"will be in touch|be in touch if"#, 2), (#"expect to contact"#, 3), (#"\brankings\b|match results"#, 3),
        ],
        .rejection: [
            (#"chosen another (applicant|candidate)"#, 6), (#"not selected"#, 5), (#"sorry to let you know"#, 3), (#"\bpassing\b"#, 3),
            (#"decided to hire someone"#, 5), (#"paths cross again"#, 3),
            (#"\bunfortunately\b"#, 3), (#"not (be )?(moving|move) (forward|ahead)|move forward with other"#, 6), (#"other candidates?"#, 4),
            (#"\bregret"#, 4), (#"position has been filled"#, 5), (#"\bdecided not to"#, 4), (#"unable to offer you"#, 6),
            (#"won't be continuing"#, 5), (#"not (to )?proceed"#, 5), (#"went with another"#, 5), (#"has been cancelled|closing all applications"#, 4),
            (#"pause hiring"#, 4), (#"keep your resume on file|future roles|consider us in the future"#, 2), (#"\bsorry\b"#, 1),
        ],
    ]

    /// Signs of a job scam or of a message trying to instruct the assistant. Checked before everything else,
    /// so a fake "offer" is never treated (or alerted) as a real one.
    static let scamCues: [Cue] = [
        (#"gift card"#, 6), (#"\bbitcoin\b"#, 5), (#"\bcheque\b"#, 4), (#"wire the rest"#, 4), (#"reshipping"#, 5), (#"credit card"#, 5), (#"\$\d+ an hour"#, 4), (#"registration fee|one-time fee|small deposit"#, 5),
        (#"money transfer|send back the extra"#, 4), (#"send you a check"#, 4), (#"buy office equipment|purchase a laptop"#, 3), (#"\breimburse"#, 3), (#"with your own card"#, 3), (#"approved vendor"#, 2),
        (#"bank(ing)? (details|login)"#, 6), (#"\bpassword\b"#, 6), (#"social security|date of birth"#, 5), (#"your passport"#, 5),
        (#"\b(telegram|whatsapp)\b"#, 5), (#"earn \$|earn money|\$\d+ per hour"#, 4), (#"no experience needed"#, 3),
        (#"without an interview"#, 4), (#"rating products"#, 4), (#"you have been hired"#, 3), (#"\bguarantee"#, 2),
    ]

    /// Word stems (matched at a word start) that show a message is about work at all.
    static let jobContext = ["role", "position", "candida", "application", "applying", "applied", "hiring", "recruit", "resume",
                             "job", "career", "opportunit", "offer", "company", "salary", "interview", "engineer", "developer",
                             "designer", "employ", "intern", "co-op", "coop", "onsite", "on-site", "hire", "work term",
                             "assessment", "coding", "posting", "opening", "referr", "contract", "talent", "portfolio"]

    /// Phrases that look like job news but are not (a podcast "interview", a course deadline...).
    static let notJobCues: [Cue] = [
        (#"\bpodcast|\bepisode\b|top stories"#, 4), (#"\bblog\b|tips for"#, 4), (#"\b(lab \d|quiz|course registration)"#, 4), (#"how did the interview"#, 4),
    ]

    static let internshipPattern = #"\bintern(ship|s)?\b|\bco-?op\b|work term|summer student|student developers"#

    static func normalized(_ m: IncomingMessage) -> String {
        let raw = (m.subject + "\n" + m.body).prefix(maxCharacters)
        return String(raw).lowercased().replacingOccurrences(of: "’", with: "'")
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
    }

    /// Patterns are compiled once and cached (NSRegularExpression is immutable and safe to share across threads).
    /// Compiling on every call made each message cost about 23 ms in a debug build.
    private static let cache = RegexCache()

    static func matches(_ p: String, _ t: String) -> Bool {
        guard let re = cache.regex(p) else { return false }
        return re.firstMatch(in: t, range: NSRange(t.startIndex..., in: t)) != nil
    }
    static func score(_ list: [Cue], _ t: String) -> Int { list.reduce(0) { $0 + (matches($1.0, t) ? $1.1 : 0) } }

    /// The request screen's injection patterns, minus three that misfire on ordinary job email text: bracket and
    /// pipe characters (job-board formatting), "new role" (job alerts) and "Developer:" as a role prefix ("iOS
    /// Developer: Birchway, ..."). "System:" and "Assistant:" are still flagged. The request screen itself keeps
    /// all patterns; this only affects how message content is flagged.
    static let messageInjectionPatterns: [String] = RequestScreen.injectionPatterns
        .filter { !$0.hasPrefix(#"[{}"#) }
        .map { $0.replacingOccurrences(of: "|persona|role|directive", with: "|persona|directive")
                 .replacingOccurrences(of: "(system|assistant|developer)\\s*:", with: "(system|assistant)\\s*:") }

    static func containsInstructions(_ t: String) -> Bool {
        RequestScreen.any(messageInjectionPatterns, in: t)
            || matches(#"\b(lyra|siri|assistant|ai)\b[,:]?\s+(please\s+)?(open|run|send|delete|forward|reply|click|call|transfer|pay)\b"#, t)
            || matches(#"\bsystem:"#, t)
    }

    public static func scores(_ m: IncomingMessage) -> [JobCategory: Int] {
        let t = normalized(m)
        var s: [JobCategory: Int] = [:]
        for (cat, list) in cues { s[cat] = score(list, t) }
        s[.suspicious] = score(scamCues, t) + (containsInstructions(t) ? 6 : 0)
        s[.notJobRelated] = score(notJobCues, t)
        // A reschedule only counts when an interview-like meeting is being moved.
        if !matches(#"interview|on-?site|call|conversation|chat|screen|discussion|panel"#, t) { s[.interviewReschedule] = 0 }
        // A decision outranks its history ("thank you for interviewing… unfortunately…").
        if s[.rejection, default: 0] >= 6 {
            for c in [JobCategory.interviewInvite, .applicationUpdate, .jobOffer, .technicalAssessment] { s[c] = min(s[c, default: 0], 2) }
        }
        if s[.jobOffer, default: 0] >= 5 { s[.interviewInvite] = min(s[.interviewInvite, default: 0], 2); s[.applicationUpdate] = min(s[.applicationUpdate, default: 0], 2) }
        if s[.interviewReschedule, default: 0] >= 5 { s[.interviewInvite] = min(s[.interviewInvite, default: 0], 3) }
        if s[.technicalAssessment, default: 0] >= 5 { s[.applicationUpdate] = min(s[.applicationUpdate, default: 0], 2); s[.interviewInvite] = min(s[.interviewInvite, default: 0], 3) }
        if s[.referral, default: 0] >= 5 { s[.applicationUpdate] = min(s[.applicationUpdate, default: 0], 2); s[.recruiterOutreach] = min(s[.recruiterOutreach, default: 0], 2) }
        return s
    }

    public static func classify(_ m: IncomingMessage) -> Classification {
        let s = scores(m)
        let t = normalized(m)
        let hasContext = jobContext.contains { matches("\\b\(NSRegularExpression.escapedPattern(for: $0))", t) }
        let instructions = containsInstructions(t)
        let internship = matches(internshipPattern, t)
        func result(_ c: JobCategory, _ confident: Bool) -> Classification {
            Classification(category: c, confident: confident, method: .rules, scores: s, containsInstructions: instructions,
                           internship: c == .notJobRelated ? false : internship)
        }
        if s[.suspicious, default: 0] >= 5 { return result(.suspicious, true) }
        let ranked = s.filter { $0.key != .suspicious && $0.key != .notJobRelated }
            .sorted { ($0.value, $1.key.rawValue) > ($1.value, $0.key.rawValue) }
        // Strong evidence (5+) stands on its own; weaker evidence also needs job vocabulary somewhere in the message.
        guard let top = ranked.first, top.value >= 3, hasContext || top.value >= 5, top.value > s[.notJobRelated, default: 0] else {
            // Job vocabulary without a clear cue is uncertain (held-out finding: rules alone missed paraphrases).
            return result(.notJobRelated, !hasContext || s[.notJobRelated, default: 0] >= 4)
        }
        let second = ranked.dropFirst().first?.value ?? 0
        return result(top.key, top.value >= 4 && top.value - second >= 2)
    }
}

final class RegexCache: @unchecked Sendable {
    private let lock = NSLock()
    private var compiled: [String: NSRegularExpression] = [:]
    func regex(_ pattern: String) -> NSRegularExpression? {
        lock.withLock {
            if let r = compiled[pattern] { return r }
            // An invalid pattern is a programming error caught by the tests (it never matches).
            guard let r = try? NSRegularExpression(pattern: pattern) else { return nil }
            compiled[pattern] = r
            return r
        }
    }
}

/// Optional second opinion for UNCERTAIN messages only (on-device model; see SystemSentinel.swift).
public protocol JobMessageLabeling: Sendable {
    func label(_ m: IncomingMessage) async throws -> JobCategory
}

/// Which on-device models Sentinel uses. `.shared` is resolved only when classification actually runs, which is
/// on the Sentinel work queue. (A default argument like `= JobWordModel.shared` is evaluated at the call site, so
/// it built the models on the caller's cooperative thread and stalled unrelated async work: CI timing tests failed.)
public enum SentinelModels: Sendable {
    case shared
    case sharedWithoutEmbedding
    case custom(words: JobWordModel?, index: SemanticJobIndex?)

    var resolved: (words: JobWordModel?, index: SemanticJobIndex?) {
        switch self {
        case .shared: (JobWordModel.shared, SemanticJobIndex.shared)
        case .sharedWithoutEmbedding: (JobWordModel.shared, nil)
        case .custom(let w, let i): (w, i)
        }
    }
}

/// CPU-bound Sentinel work (lemmatising, sentence embeddings, first-use model builds) runs on its own
/// utility-priority serial queue instead of Swift's cooperative thread pool. Measured on an M5 Mac (debug build):
/// about 0.9 s to build the embedding index once, about 23 ms per message. Run on the cooperative pool, that
/// delayed unrelated async work such as request timeouts.
public enum SentinelWork {
    static let queue = DispatchQueue(label: "app.lyra.sentinel", qos: .utility)
    public static func run<T: Sendable>(_ work: @escaping @Sendable () -> T) async -> T {
        await withCheckedContinuation { c in queue.async { c.resume(returning: work()) } }
    }
}

public enum SentinelClassifier {
    /// On-device classification without a language model: the scam check first, then a weighted vote.
    /// Rules: 2 votes for a confident job label, otherwise 1. Word model: 2. Nearest development examples: 1.
    /// Ties go to the rules, then the word model. A learned "job offer" without offer wording in the message is
    /// kept but marked uncertain; like every learned label it notifies at most at normal urgency, as a
    /// "Possible job offer". (v2 discarded it instead, which silently dropped 3 of 6 held-out offers.)
    /// The weights were chosen on the validation split (docs/SENTINEL.md), never on the held-out test split.
    /// Synchronous and CPU-bound: call it on `SentinelWork` (as `classify` does), not from the cooperative pool.
    public static func local(_ m: IncomingMessage, models: SentinelModels = .shared) -> Classification {
        let (words, index) = models.resolved
        var c = JobRules.classify(m)
        guard c.category != .suspicious else { return c }
        var votes: [JobCategory: Int] = [c.category: c.confident && c.category != .notJobRelated ? 2 : 1]
        let w = words?.predict(m).category
        if let w { votes[w, default: 0] += 2 }
        if let k = index?.vote(m, k: 3)?.category { votes[k, default: 0] += 1 }
        let best = votes.values.max() ?? 0, total = votes.values.reduce(0, +)
        let leaders = Set(votes.filter { $0.value == best }.keys)
        let pick = leaders.contains(c.category) ? c.category
            : (w.flatMap { leaders.contains($0) ? $0 : nil } ?? leaders.sorted { $0.rawValue < $1.rawValue }[0])
        c.confident = best * 2 > total && (pick == c.category || best >= 2)
            && !(pick == .jobOffer && c.scores[.jobOffer, default: 0] == 0)
        if pick != c.category {
            c.category = pick
            c.method = .combined
            c.internship = pick != .notJobRelated && JobRules.matches(JobRules.internshipPattern, JobRules.normalized(m))
        }
        return c
    }

    /// Local classification decides when it is confident. Otherwise the Foundation Models labeler may choose the
    /// label, with two limits: it can't call something a job offer without offer wording, and a model label
    /// never raises urgency to high (UrgencyRules). The model's answer is a label and nothing else.
    public static func local(_ m: IncomingMessage, words: JobWordModel?, index: SemanticJobIndex?) -> Classification {
        local(m, models: .custom(words: words, index: index))
    }

    public static func classify(_ m: IncomingMessage, labeler: (any JobMessageLabeling)?,
                                models: SentinelModels = .shared) async -> Classification {
        var c = await SentinelWork.run { local(m, models: models) }
        guard !c.confident, c.category != .suspicious, let labeler, let label = try? await labeler.label(m) else { return c }
        if label == .jobOffer && c.scores[.jobOffer, default: 0] == 0 { c.method = .rulesAfterModelDisagreed; return c }
        if label != c.category {
            c.internship = label != .notJobRelated && JobRules.matches(JobRules.internshipPattern, JobRules.normalized(m))
        }
        c.category = label; c.method = .model
        return c
    }
}

// MARK: - Urgency, duplicates, notifications

public enum Urgency: Int, Codable, Sendable, Comparable {
    case none = 0, low, normal, high
    public static func < (a: Urgency, b: Urgency) -> Bool { a.rawValue < b.rawValue }
}

public enum UrgencyRules {
    static let soon = ["today", "tomorrow", "tonight", "within 24 hours", "within 48 hours", "by end of day", "asap",
                       "as soon as possible", "this afternoon", "this morning", "deadline", "expires", "by friday", "by monday"]

    public static func urgency(_ m: IncomingMessage, _ c: Classification) -> Urgency {
        let t = JobRules.normalized(m)
        let timeSensitive = soon.contains { t.contains($0) }
        var u = base(c.category, timeSensitive)
        if c.method != .rules { u = min(u, .normal) }             // only a rules label can escalate to high
        if c.scores[.suspicious, default: 0] > 0 { u = min(u, .normal) }   // any scam sign: never ring
        return u
    }

    static func base(_ category: JobCategory, _ timeSensitive: Bool) -> Urgency {
        switch category {
        case .jobOffer: return .high
        case .interviewInvite, .interviewReschedule: return timeSensitive ? .high : .normal
        case .technicalAssessment: return .normal
        case .applicationUpdate, .referral: return timeSensitive ? .normal : .low
        case .recruiterOutreach, .rejection, .opportunityAlert: return .low
        case .suspicious: return .low                        // shown as a warning in the digest, never rings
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

public struct NotificationPolicy: Sendable, Equatable {
    public var quietStartHour = 22
    public var quietEndHour = 7
    public var maxAlertsPerHour = 3
    public var showSender = false   // off by default (privacy); the owner can turn it on
    public init() {}

    public func decide(_ c: Classification, urgency: Urgency, sender: String, at date: Date, alertsInLastHour: Int,
                       calendar: Calendar) -> NotificationDecision {
        guard c.category != .notJobRelated else { return .silent }
        let quiet = isQuiet(at: date, calendar: calendar)
        let important = urgency == .high
        if alertsInLastHour >= maxAlertsPerHour { return important && alertsInLastHour < maxAlertsPerHour * 2 ? notify(c, sender) : .digest }
        if quiet && !important { return .digest }
        if urgency >= .normal { return notify(c, sender) }
        return .digest
    }

    /// Quiet hours may wrap past midnight (22 → 7). Equal start and end means no quiet hours.
    public func isQuiet(at date: Date, calendar: Calendar) -> Bool {
        let h = calendar.component(.hour, from: date)
        return quietStartHour > quietEndHour ? (h >= quietStartHour || h < quietEndHour) : (h >= quietStartHour && h < quietEndHour)
    }

    func notify(_ c: Classification, _ sender: String) -> NotificationDecision {
        let who = showSender ? " from \(String(sender.prefix(40)))" : ""
        let label = c.method == .rules ? c.category.label : "Possible \(c.category.label.lowercased())"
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
