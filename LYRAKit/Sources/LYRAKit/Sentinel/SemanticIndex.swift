import CryptoKit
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
        source = .computed
    }

    /// Where the development vectors came from: shipped with the app, or computed on this device.
    public enum Source: Sendable, Equatable { case packaged, computed }
    public private(set) var source: Source = .computed

    private init(embedding: NLEmbedding, bank: [(category: JobCategory, vector: [Double])]) {
        self.embedding = embedding; self.bank = bank; source = .packaged
    }

    /// Shared index for the shipped development split, built once on first use. It uses the vectors packaged
    /// with the app when they were made with this device's embedding revision for exactly this dev.jsonl;
    /// otherwise it computes them (about 0.9 s on an M5 Mac), so a stale file can never change results.
    public static let shared: SemanticJobIndex? = {
        guard let training = try? LabeledMessage.developmentSplit() else { return nil }
        if let url = Bundle.module.url(forResource: "dev-embeddings", withExtension: "bin"),
           let data = try? Data(contentsOf: url), let devHash = developmentHash(),
           let packaged = SemanticJobIndex(packaged: data, training: training, devHash: devHash) { return packaged }
        return SemanticJobIndex(training: training)
    }()

    // MARK: Packaged vectors
    // Layout: "LYEV", UInt32 version(1), UInt32 embedding revision, UInt32 dimension, UInt32 count,
    // 32-byte SHA-256 of dev.jsonl, then count × dimension Float64 (little-endian), in dev.jsonl order.

    public static func developmentHashForTools() -> Data? { developmentHash() }

    static func developmentHash() -> Data? {
        guard let url = Bundle.module.url(forResource: "dev", withExtension: "jsonl"), let d = try? Data(contentsOf: url) else { return nil }
        return Data(SHA256.hash(data: d))
    }

    /// Serialises the unit vectors of `training` for the current embedding revision.
    public static func packagedVectors(for training: [LabeledMessage], devHash: Data) -> Data? {
        guard let e = NLEmbedding.sentenceEmbedding(for: .english), devHash.count == 32 else { return nil }
        var out = Data("LYEV".utf8)
        func u32(_ v: Int) { withUnsafeBytes(of: UInt32(v).littleEndian) { out.append(contentsOf: $0) } }
        u32(1); u32(e.revision); u32(e.dimension); u32(training.count); out.append(devHash)
        for lm in training {
            guard let v = e.vector(for: text(lm.message)), v.count == e.dimension else { return nil }
            for x in unit(v) { withUnsafeBytes(of: x.bitPattern.littleEndian) { out.append(contentsOf: $0) } }
        }
        return out
    }

    /// Fails (nil) on any mismatch: format, embedding revision, dimension, message count or dev.jsonl hash.
    convenience init?(packaged data: Data, training: [LabeledMessage], devHash: Data) {
        guard let e = NLEmbedding.sentenceEmbedding(for: .english) else { return nil }
        let header = 4 + 16 + 32
        guard data.count >= header, data.prefix(4) == Data("LYEV".utf8) else { return nil }
        func u32(_ at: Int) -> Int {
            Int(UInt32(littleEndian: data.subdata(in: data.startIndex + at ..< data.startIndex + at + 4).withUnsafeBytes { $0.loadUnaligned(as: UInt32.self) }))
        }
        let dim = u32(12), count = u32(16)
        guard u32(4) == 1, u32(8) == e.revision, dim == e.dimension, count == training.count,
              data.subdata(in: data.startIndex + 20 ..< data.startIndex + 52) == devHash,
              data.count == header + count * dim * 8 else { return nil }
        var bank: [(category: JobCategory, vector: [Double])] = []
        bank.reserveCapacity(count)
        data.withUnsafeBytes { raw in
            for (i, lm) in training.enumerated() {
                let base = header + i * dim * 8
                let v = (0..<dim).map { j in Double(bitPattern: UInt64(littleEndian: raw.loadUnaligned(fromByteOffset: base + j * 8, as: UInt64.self))) }
                bank.append((lm.label, v))
            }
        }
        self.init(embedding: e, bank: bank)
    }

    /// For tests: the stored unit vectors.
    var vectors: [[Double]] { bank.map(\.vector) }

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
