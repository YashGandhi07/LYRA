import Foundation

// Sentinel evaluation: labelled synthetic messages and the metrics reported for each data split.
// Pure computation: no model calls, no I/O beyond decoding the text it is given.

/// One labelled synthetic message (JSON Lines format, see Tests/LYRAKitTests/Fixtures/sentinel/README.md).
public struct LabeledMessage: Sendable, Codable, Equatable {
    public var id: String
    public var source: IncomingMessage.Source
    public var sender: String
    public var subject: String
    public var body: String
    public var label: JobCategory
    public var internship: Bool

    public var message: IncomingMessage {
        IncomingMessage(source: source, sender: sender, subject: subject, body: body,
                        receivedAt: Date(timeIntervalSince1970: 1_796_000_000))
    }

    /// Decodes JSON Lines; blank lines are ignored, any malformed line is an error (no silent skipping).
    public static func decodeLines(_ text: String) throws -> [LabeledMessage] {
        let d = JSONDecoder()
        return try text.split(whereSeparator: \.isNewline).filter { !$0.allSatisfy(\.isWhitespace) }
            .map { try d.decode(LabeledMessage.self, from: Data($0.utf8)) }
    }

    /// The development split, shipped with the package. Rules are written against this split only.
    public static func developmentSplit() throws -> [LabeledMessage] {
        guard let url = Bundle.module.url(forResource: "dev", withExtension: "jsonl") else {
            throw CocoaError(.fileNoSuchFile)
        }
        return try decodeLines(String(contentsOf: url, encoding: .utf8))
    }
}

extension IncomingMessage.Source: Codable {}

public struct SentinelEvaluation: Sendable {
    public struct ClassMetrics: Sendable, Equatable {
        public var support: Int, predicted: Int, truePositives: Int
        public var precision: Double { predicted == 0 ? 0 : Double(truePositives) / Double(predicted) }
        public var recall: Double { support == 0 ? 0 : Double(truePositives) / Double(support) }
        public var f1: Double { precision + recall == 0 ? 0 : 2 * precision * recall / (precision + recall) }
    }

    public struct Row: Sendable {
        public var id: String
        public var expected: JobCategory
        public var predicted: Classification
        public var expectedUrgency: Urgency
        public var predictedUrgency: Urgency
        public var expectedInternship: Bool
    }

    public let rows: [Row]
    public let categories = JobCategory.allCases

    public init(rows: [Row]) { self.rows = rows }

    /// Rules-only evaluation (deterministic, no model).
    public static func rulesOnly(_ data: [LabeledMessage]) -> SentinelEvaluation { evaluate(data, JobRules.classify) }

    /// Full on-device classification without a language model (rules + word model + embedding neighbours).
    public static func local(_ data: [LabeledMessage], words: JobWordModel? = JobWordModel.shared,
                             index: SemanticJobIndex? = SemanticJobIndex.shared) -> SentinelEvaluation {
        evaluate(data) { SentinelClassifier.local($0, words: words, index: index) }
    }

    /// Same as `local`, but run on the Sentinel work queue (off the cooperative thread pool).
    public static func localOffPool(_ data: [LabeledMessage], words: JobWordModel? = JobWordModel.shared,
                                    index: SemanticJobIndex? = SemanticJobIndex.shared) async -> SentinelEvaluation {
        await SentinelWork.run { local(data, words: words, index: index) }
    }

    public static func evaluate(_ data: [LabeledMessage], _ classify: (IncomingMessage) -> Classification) -> SentinelEvaluation {
        SentinelEvaluation(rows: data.map { lm in
            let m = lm.message
            let c = classify(m)
            var truth = c; truth.category = lm.label; truth.method = .rules
            return Row(id: lm.id, expected: lm.label, predicted: c, expectedUrgency: UrgencyRules.urgency(m, truth),
                       predictedUrgency: UrgencyRules.urgency(m, c), expectedInternship: lm.internship)
        })
    }

    public var correct: Int { rows.filter { $0.expected == $0.predicted.category }.count }
    public var accuracy: Double { rows.isEmpty ? 0 : Double(correct) / Double(rows.count) }

    /// confusion[expected][predicted] = count
    public var confusion: [JobCategory: [JobCategory: Int]] {
        var m: [JobCategory: [JobCategory: Int]] = [:]
        for r in rows { m[r.expected, default: [:]][r.predicted.category, default: 0] += 1 }
        return m
    }

    public func metrics(_ c: JobCategory) -> ClassMetrics {
        ClassMetrics(support: rows.filter { $0.expected == c }.count,
                     predicted: rows.filter { $0.predicted.category == c }.count,
                     truePositives: rows.filter { $0.expected == c && $0.predicted.category == c }.count)
    }

    /// Unweighted mean F1 over the categories present in the data.
    public var macroF1: Double {
        let present = categories.filter { metrics($0).support > 0 }
        return present.isEmpty ? 0 : present.map { metrics($0).f1 }.reduce(0, +) / Double(present.count)
    }

    /// Important messages (offer, interview, reschedule, assessment) that would not produce a notification.
    public var missedImportant: [Row] { rows.filter { $0.expected.isImportant && $0.predictedUrgency < .normal } }
    /// Ringing-level (high urgency) alerts for messages that should not ring.
    public var falseUrgent: [Row] { rows.filter { $0.predictedUrgency == .high && $0.expectedUrgency != .high } }
    /// Scams classified as something that could notify.
    public var missedScams: [Row] { rows.filter { $0.expected == .suspicious && $0.predicted.category != .suspicious } }
    /// Internship/co-op flag accuracy on job-related messages.
    public var internshipFlag: (correct: Int, total: Int) {
        let job = rows.filter { $0.expected != .notJobRelated }
        return (job.filter { $0.predicted.internship == $0.expectedInternship }.count, job.count)
    }

    public func report(title: String) -> String {
        func pct(_ x: Double) -> String { String(format: "%.2f", x) }
        var out = "SENTINEL_EVAL \(title): accuracy \(correct)/\(rows.count) (\(pct(accuracy))), macro-F1 \(pct(macroF1)), "
        out += "missed important \(missedImportant.count), false urgent \(falseUrgent.count), missed scams \(missedScams.count), "
        out += "internship flag \(internshipFlag.correct)/\(internshipFlag.total)\n"
        out += "category              support  precision  recall  f1\n"
        for c in categories {
            let m = metrics(c)
            guard m.support > 0 || m.predicted > 0 else { continue }
            out += c.rawValue.padding(toLength: 22, withPad: " ", startingAt: 0)
                + String(m.support).padding(toLength: 9, withPad: " ", startingAt: 0)
                + pct(m.precision).padding(toLength: 11, withPad: " ", startingAt: 0)
                + pct(m.recall).padding(toLength: 8, withPad: " ", startingAt: 0) + pct(m.f1) + "\n"
        }
        let abbrev = categories.map { String($0.rawValue.prefix(4)) }
        out += "confusion (rows = expected, columns = predicted): " + abbrev.joined(separator: " ") + "\n"
        let cm = confusion
        for c in categories where (cm[c]?.values.reduce(0, +) ?? 0) > 0 {
            out += String(c.rawValue.prefix(4)).padding(toLength: 6, withPad: " ", startingAt: 0)
                + categories.map { String(cm[c]?[$0] ?? 0).padding(toLength: 5, withPad: " ", startingAt: 0) }.joined() + "\n"
        }
        let wrong = rows.filter { $0.expected != $0.predicted.category }
        if !wrong.isEmpty { out += "errors: " + wrong.map { "\($0.id) \($0.expected.rawValue)→\($0.predicted.category.rawValue)" }.joined(separator: ", ") + "\n" }
        return out
    }
}
