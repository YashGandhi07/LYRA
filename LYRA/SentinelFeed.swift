import Foundation
import LYRAKit
import Observation

/// Sentinel's results for this app session, in memory only (at most 50; cleared on request or when the app
/// quits). Message text is untrusted: it is shown as-is in a list and never acted on.
@MainActor @Observable
final class SentinelFeed {
    static let shared = SentinelFeed()

    struct Item: Identifiable, Equatable {
        let id = UUID()
        var sender: String
        var subject: String
        var preview: String
        var received: Date
        var category: JobCategory
        var urgency: Urgency
        var method: Classification.Method
        var internship: Bool
        var flaggedInstructions: Bool
        /// True for LYRA's built-in sample messages. Samples are labelled everywhere they appear.
        var isSample: Bool

        var title: String { method == .rules ? category.label : "Possible \(category.label.lowercased())" }
    }

    enum Filter: String, CaseIterable, Identifiable {
        case all = "All", important = "Important", interviews = "Interviews", offers = "Offers",
             applications = "Applications", suspicious = "Suspicious"
        var id: String { rawValue }
        func matches(_ i: Item) -> Bool {
            switch self {
            case .all: i.category != .notJobRelated
            case .important: i.category.isImportant
            case .interviews: [.interviewInvite, .interviewReschedule, .technicalAssessment].contains(i.category)
            case .offers: i.category == .jobOffer
            case .applications: [.applicationUpdate, .rejection].contains(i.category)
            case .suspicious: i.category == .suspicious || i.flaggedInstructions
            }
        }
    }

    static let capacity = 50
    private(set) var items: [Item] = []
    var filter: Filter = .all
    private(set) var loadingSamples = false

    var visible: [Item] { items.filter(filter.matches) }
    var importantCount: Int { items.filter { $0.category.isImportant && !$0.isSample }.count }
    var hasSamples: Bool { items.contains(where: \.isSample) }

    func add(_ m: IncomingMessage, _ r: Sentinel.Result, isSample: Bool) {
        guard let c = r.classification else { return }
        let preview = String(m.body.replacingOccurrences(of: "\n", with: " ").prefix(160))
        items.insert(Item(sender: String(m.sender.prefix(80)), subject: String(m.subject.prefix(120)), preview: preview,
                          received: m.receivedAt, category: c.category, urgency: r.urgency, method: c.method,
                          internship: c.internship, flaggedInstructions: c.containsInstructions, isSample: isSample), at: 0)
        if items.count > Self.capacity { items.removeLast(items.count - Self.capacity) }
    }

    /// Runs LYRA's built-in synthetic messages through Sentinel (on-device rules, word model and sentence
    /// similarity; no language-model call), on Sentinel's background queue. They're labelled "Sample".
    func loadSamples() async {
        guard !loadingSamples else { return }
        loadingSamples = true
        defer { loadingSamples = false }
        let sentinel = Sentinel(labeler: nil)            // its own duplicate memory: samples never mark real mail as seen
        let now = Date()
        for (i, sample) in SyntheticMessages.corpus.prefix(16).enumerated() {
            var m = sample.message
            m.receivedAt = now.addingTimeInterval(-Double(i) * 1_800)
            add(m, await sentinel.process(m), isSample: true)
        }
    }

    func clearSamples() { items.removeAll(where: \.isSample) }
    func clear() { items.removeAll() }

    /// The newest important real item, for LYRA Call's job-alert briefing. Category and time only.
    func latestImportantSummary(showSender: Bool) -> String? {
        guard let i = items.first(where: { $0.category.isImportant && !$0.isSample }) else { return nil }
        let when = i.received.formatted(date: .omitted, time: .shortened)
        let who = showSender && !i.sender.isEmpty ? " from \(i.sender)" : ""
        return "Your latest important career update is \(i.title.lowercased())\(who), received at \(when). Open Sentinel in LYRA to read it."
    }
}

/// Sentinel instances for Shortcuts automations. One per notification policy so that changed preferences take
/// effect; all share one duplicate memory and one ring limiter (in memory, per app process).
enum SentinelRuntime {
    static let duplicates = DuplicateFilter()
    static let ringer = JobAlertRinger()
    nonisolated(unsafe) private static var cache: (policy: NotificationPolicy, model: Sentinel, rules: Sentinel)?
    private static let lock = NSLock()

    static func sentinel(policy: NotificationPolicy, allowModel: Bool) -> Sentinel {
        lock.withLock {
            if let c = cache, c.policy == policy { return allowModel ? c.model : c.rules }
            let model = Sentinel(labeler: OnDeviceJobLabeler(), duplicates: duplicates, policy: policy)
            let rules = Sentinel(labeler: nil, duplicates: duplicates, policy: policy)
            cache = (policy, model, rules)
            return allowModel ? model : rules
        }
    }
}
