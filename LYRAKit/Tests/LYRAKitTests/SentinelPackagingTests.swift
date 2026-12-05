import Foundation
import Testing
@testable import LYRAKit

/// The sentence vectors shipped with the app must be exactly what this device would compute, and any mismatch
/// (another embedding revision, an edited dev.jsonl, a damaged file) must fall back to computing them.
/// The heavy work runs on Sentinel's own queue, like the product code, so it never blocks the cooperative pool.
struct SentinelPackagingTests {
    static let training = (try? LabeledMessage.developmentSplit()) ?? []

    static func packagedFile() throws -> Data {
        let url = try #require(Bundle.module.url(forResource: "dev-embeddings", withExtension: "bin"))
        return try Data(contentsOf: url)
    }

    @Test func packagedVectorsMatchLiveOnesOrAreRejected() async throws {
        let data = try Self.packagedFile()
        let hash = try #require(SemanticJobIndex.developmentHash())
        let r = await SentinelWork.run { () -> (live: [[Double]]?, packaged: [[Double]]?, sharedSource: SemanticJobIndex.Source?) in
            let live = SemanticJobIndex(training: Self.training)?.vectors
            let packaged = SemanticJobIndex(packaged: data, training: Self.training, devHash: hash)
            return (live, packaged?.vectors, packaged == nil ? SemanticJobIndex.shared?.source : .packaged)
        }
        guard let live = r.live else { return }                                     // no embedding on this system
        if let packaged = r.packaged {
            #expect(packaged == live)                                                // bit-for-bit
        } else {
            #expect(r.sharedSource == .computed)    // another embedding revision (e.g. another OS on CI): compute
        }
    }

    @Test func anyMismatchIsRejected() async throws {
        let data = try Self.packagedFile()
        let hash = try #require(SemanticJobIndex.developmentHash())
        var wrongHash = hash; wrongHash[0] ^= 0xFF
        var wrongRevision = data; wrongRevision[8] &+= 1
        let attempts: [(Data, [LabeledMessage], Data)] = [
            (data, Self.training, wrongHash),
            (data.dropLast(8), Self.training, hash),
            (Data("LYEX".utf8) + data.dropFirst(4), Self.training, hash),
            (data, Array(Self.training.dropLast()), hash),
            (wrongRevision, Self.training, hash),
        ]
        let accepted = await SentinelWork.run {
            attempts.map { SemanticJobIndex(packaged: $0.0, training: $0.1, devHash: $0.2) != nil }
        }
        #expect(accepted == [false, false, false, false, false])
    }

    /// Reports (does not assert) the load time, for docs/SENTINEL.md.
    @Test func reportLoadTime() async throws {
        let data = try Self.packagedFile()
        let hash = try #require(SemanticJobIndex.developmentHash())
        let line = await SentinelWork.run {
            let t0 = ContinuousClock.now
            let p = SemanticJobIndex(packaged: data, training: Self.training, devHash: hash)
            let t1 = ContinuousClock.now
            _ = SemanticJobIndex(training: Self.training)
            let t2 = ContinuousClock.now
            return "SENTINEL_INDEX packaged=\(p != nil) load=\(t1 - t0) compute=\(t2 - t1)"
        }
        print(line)
    }
}
