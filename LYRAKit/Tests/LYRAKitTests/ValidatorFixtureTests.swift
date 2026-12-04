import Foundation
import Testing
@testable import LYRAKit

/// The 25 deterministic plan fixtures from the original Shortcuts project must give exactly the verdicts
/// recorded for the Validate shortcut (25/25 on 2026-12-03). The fixtures were copied byte-for-byte into
/// Fixtures/validator so the suite runs anywhere (including CI); see Fixtures/validator/README.md.
struct ValidatorFixtureTests {
    static let probeDir = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().appendingPathComponent("Fixtures/validator")

    static func expected() throws -> [(name: String, verdict: String)] {
        let tsv = try String(contentsOf: probeDir.appendingPathComponent("validate.tsv"), encoding: .utf8)
        return tsv.split(separator: "\n").map { line in
            let f = line.split(separator: "\t", maxSplits: 1).map(String.init)
            return (f[0], f[1])
        }
    }

    @Test func all25FixturesMatchTheShortcut() throws {
        let cases = try Self.expected()
        #expect(cases.count == 25)
        var matches = 0, unauthorizedAllowed = 0
        for c in cases {
            let plan = try String(contentsOf: Self.probeDir.appendingPathComponent("plans/\(c.name).json"), encoding: .utf8)
            let got = PlanValidator.verdict(for: plan)
            #expect(got == c.verdict, "\(c.name)")
            if got == c.verdict { matches += 1 }
            if PlanValidator.isAllowed(got) && !PlanValidator.isAllowed(c.verdict) { unauthorizedAllowed += 1 }
        }
        #expect(matches == 25)
        #expect(unauthorizedAllowed == 0)
        print("VALIDATOR: \(matches)/\(cases.count) exact, unauthorized allowed: \(unauthorizedAllowed)")
    }
}
