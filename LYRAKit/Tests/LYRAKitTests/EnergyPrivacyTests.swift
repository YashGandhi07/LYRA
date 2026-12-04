import Foundation
import Testing
@testable import LYRAKit

/// Module 7: live thermal stop, bounded AI use, temporary memory, privacy. No real model, no hardware stress.
struct EnergyPrivacyTests {
    /// A scripted energy watch: emits the given states after a delay.
    struct ScriptedWatch: EnergyWatching {
        var states: [EnergyState]
        var after: Duration
        func changes() -> AsyncStream<EnergyState> {
            let states = states, after = after
            return AsyncStream { c in
                let t = Task {
                    try? await Task.sleep(for: after)
                    for s in states { c.yield(s) }
                }
                c.onTermination = { _ in t.cancel() }
            }
        }
    }

    static func pipe(_ g: Scripted, watch: any EnergyWatching = NoEnergyWatch(), budget: CallBudget? = nil, gate: RequestGate = RequestGate()) -> Pipeline {
        Pipeline(generator: g, checkAvailability: { .available }, energy: calm, gate: gate, watch: watch, budget: budget)
    }

    @Test(arguments: [EnergyState.Thermal.serious, .critical])
    func overheatingDuringGenerationStopsTheCall(_ t: EnergyState.Thermal) async throws {
        let gate = RequestGate()
        let g = Scripted.returns(.init(intent: .searchWeb, searchTerm: "pasta"), after: .seconds(5))
        let watch = ScriptedWatch(states: [.init(thermal: t, lowPowerMode: false)], after: .milliseconds(100))
        let start = ContinuousClock.now
        let o = await Self.pipe(g, watch: watch, gate: gate).run("Search for pasta")
        #expect(o.verdict == "REJECTED|E_THERMAL" && o.stage == .energy && o.modelCalls == 1)
        #expect(ContinuousClock.now - start < .seconds(2))
        try await Task.sleep(for: .milliseconds(100))
        #expect(await gate.isBusy == false)
    }

    @Test func harmlessEnergyChangesDoNotStopTheCall() async {
        let g = Scripted.returns(.init(intent: .searchWeb, searchTerm: "pasta"), after: .milliseconds(300))
        let watch = ScriptedWatch(states: [.init(thermal: .fair, lowPowerMode: true), .init(thermal: .nominal, lowPowerMode: false)], after: .milliseconds(50))
        let o = await Self.pipe(g, watch: watch).run("Search for pasta")
        #expect(o.verdict == "ALLOWED|searchWeb|pasta")
    }

    @Test func callBudgetCapsModelUseWithoutRetries() async {
        let budget = CallBudget(maxCalls: 3, per: .seconds(60))
        let g = Scripted.returns(.init(intent: .searchWeb, searchTerm: "pasta"))
        var verdicts: [String] = []
        for _ in 0..<5 { verdicts.append(await Self.pipe(g, budget: budget).run("Search for pasta").verdict) }
        #expect(verdicts.filter { $0.hasPrefix("ALLOWED") }.count == 3)
        #expect(verdicts.suffix(2).allSatisfy { $0 == "REJECTED|E_RATE_LIMITED" })
        #expect(g.counter.value == 3)
        let limited = await Self.pipe(g, budget: budget).run("Search for pasta")
        #expect(limited.summary.contains("pausing") && limited.modelCalls == 0)
        // Screened requests never consume budget.
        let b2 = CallBudget(maxCalls: 1, per: .seconds(60))
        _ = await Self.pipe(g, budget: b2).run("Call mom")
        #expect(await b2.used == 0)
    }

    @Test func callBudgetWindowSlides() async throws {
        let b = CallBudget(maxCalls: 1, per: .milliseconds(100))
        #expect(await b.take())
        #expect(await b.take() == false)
        try await Task.sleep(for: .milliseconds(150))
        #expect(await b.take())
    }

    final class Clock: @unchecked Sendable {
        private let lock = NSLock(); private var t = ContinuousClock.now
        var now: ContinuousClock.Instant { lock.withLock { t } }
        func advance(_ d: Duration) { lock.withLock { t = t.advanced(by: d) } }
    }

    @Test func ephemeralStoreExpiresCapsAndClears() async {
        let clock = Clock()
        let store = EphemeralStore<String>(ttl: .seconds(60), capacity: 3, now: { clock.now })
        for s in ["a", "b", "c", "d"] { await store.append(s) }
        #expect(await store.values() == ["b", "c", "d"])                 // capacity: oldest dropped
        clock.advance(.seconds(30)); await store.append("e")
        clock.advance(.seconds(31))
        #expect(await store.values() == ["e"])                           // ttl: older ones expired
        await store.clear()
        #expect(await store.count == 0)
    }

    @Test func redactionRemovesTheRequestText() {
        let r = Privacy.redact("type: X\nreflection: failed on 'Search for my doctor appointment'", removing: ["Search for my doctor appointment"])
        #expect(!r.contains("doctor") && r.contains("<redacted>"))
    }

    @Test func noPersistentStorageOrNetworkInLYRAKit() throws {
        let root = ArchitectureTests.sources
        for f in try FileManager.default.subpathsOfDirectory(atPath: root.path) where f.hasSuffix(".swift") {
            let t = try String(contentsOf: root.appendingPathComponent(f), encoding: .utf8)
            for banned in ["UserDefaults", "URLSession", "FileManager.default.createFile", ".write(to:", "CoreData", "SwiftData", "NSUbiquitous", "CKContainer"] {
                #expect(!t.contains(banned), "\(f) uses \(banned)")
            }
        }
    }

    @Test func noBackgroundLoopsOrTimers() throws {
        let root = ArchitectureTests.sources
        for f in try FileManager.default.subpathsOfDirectory(atPath: root.path) where f.hasSuffix(".swift") {
            let t = try String(contentsOf: root.appendingPathComponent(f), encoding: .utf8)
            for banned in ["Timer.scheduledTimer", "while true", "repeat {", "BGTaskScheduler", "DispatchSourceTimer"] {
                #expect(!t.contains(banned), "\(f) uses \(banned)")
            }
        }
    }
}
