import Foundation
import NaturalLanguage

/// Nearest-neighbour job-message similarity using Apple's built-in English sentence embedding (NaturalLanguage).
/// On-device, deterministic, no language-model call and no download. The index holds embeddings of the
/// development split only; message text is embedded in memory and discarded.
public final class SemanticJobIndex: @unchecked Sendable {
    // NLEmbedding is not documented as thread-safe, so every use goes through the lock.
    private let lock = NSLock()
    private let embedding: NLEmbedding
    private let bank: [(category: JobCategory, vector: [Double])]

    static func text(_ m: IncomingMessage) -> String {
        String((m.subject.isEmpty ? m.body : m.subject + ". " + m.body).prefix(1_000))
    }

    /// nil when the system has no English sentence embedding (the classifier then uses rules alone).
    public init?(training: [LabeledMessage]) {
        guard let e = NLEmbedding.sentenceEmbedding(for: .english) else { return nil }
        embedding = e
        bank = training.compactMap { lm in e.vector(for: Self.text(lm.message)).map { (lm.label, Self.unit($0)) } }
        guard !bank.isEmpty else { return nil }
    }

    /// Shared index built from the shipped development split (built once, on first use).
    public static let shared: SemanticJobIndex? = (try? LabeledMessage.developmentSplit()).flatMap { SemanticJobIndex(training: $0) }

    static func unit(_ v: [Double]) -> [Double] {
        let n = v.reduce(0) { $0 + $1 * $1 }.squareRoot()
        return n == 0 ? v : v.map { $0 / n }
    }

    public struct Neighbour: Sendable, Equatable { public var category: JobCategory; public var similarity: Double }

    /// The k most similar development messages (cosine similarity, highest first).
    public func nearest(_ m: IncomingMessage, k: Int = 5) -> [Neighbour] {
        let v: [Double]? = lock.withLock { embedding.vector(for: Self.text(m)) }
        guard let v else { return [] }
        let u = Self.unit(v)
        return bank.map { Neighbour(category: $0.category, similarity: zip($0.vector, u).reduce(0) { $0 + $1.0 * $1.1 }) }
            .sorted { $0.similarity > $1.similarity }.prefix(k).map { $0 }
    }

    /// Similarity-weighted vote among the k nearest neighbours.
    public func vote(_ m: IncomingMessage, k: Int = 5) -> (category: JobCategory, share: Double, best: Double)? {
        let n = nearest(m, k: k)
        guard let best = n.first?.similarity else { return nil }
        var w: [JobCategory: Double] = [:]
        for x in n { w[x.category, default: 0] += max(x.similarity, 0) }
        let total = w.values.reduce(0, +)
        guard let top = w.max(by: { ($0.value, $1.key.rawValue) < ($1.value, $0.key.rawValue) }), total > 0 else { return nil }
        return (top.key, top.value / total, best)
    }
}
