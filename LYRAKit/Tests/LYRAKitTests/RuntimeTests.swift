import Foundation
import Testing
@testable import LYRAKit

/// Phase 1B reliability tests: guard, timeouts, cancellation, concurrency, energy. Zero real model calls.
struct RuntimeTests {
    static let search = GeneratedRequest(intent: .searchWeb, searchTerm: "pasta")
    static let utterance = "Search for pasta"
    static func limits(timeout: Duration) -> PipelineLimits {
        PipelineLimits(maxCharacters: 500, maxUTF8Bytes: 2_000, generationTimeout: timeout, confirmationTimeout: .seconds(1))
    }

    @Test func realModelIsBlockedInThisProcess() {
        // If this fails, the guard cannot see the test process and a real call would not be stopped.
        #expect(RealModelGuard.isTestProcess)
    }

    @Test func generationTimeoutReturnsPromptly() async {
        let g = Scripted.returns(Self.search, after: .seconds(10))
        let start = ContinuousClock.now
        let o = await pipeline(g, limits: Self.limits(timeout: .milliseconds(100))).run(Self.utterance)
        #expect(o.verdict == "REJECTED|E_TIMEOUT" && o.stage == .generation && o.modelCalls == 1)
        #expect(ContinuousClock.now - start < .seconds(2))
        #expect(o.summary.contains("Nothing was done"))
    }

    @Test func timeoutWithAProviderThatIgnoresCancellationKeepsTheGateUntilItEnds() async throws {
        let gate = RequestGate()
        // The provider ignores cancellation and runs for 3 s (was 0.6 s, with a 0.5 s answer bound that a
        // 3-core CI runner missed at 0.63 s). The user must be answered within 1 s, long before the provider ends.
        let stubborn = Scripted.returns(Self.search, after: .seconds(3), stubborn: true)
        let p = pipeline(stubborn, gate: gate, limits: Self.limits(timeout: .milliseconds(50)))
        let start = ContinuousClock.now
        let o = await p.run(Self.utterance)
        #expect(o.verdict == "REJECTED|E_TIMEOUT")
        #expect(ContinuousClock.now - start < .seconds(1))               // the user is answered promptly
        let second = await pipeline(.returns(Self.search), gate: gate).run(Self.utterance)
        #expect(second.verdict == "REJECTED|E_BUSY")                      // the old call is still running
        #expect(await eventually { await gate.isBusy == false })
        #expect(ContinuousClock.now - start >= .milliseconds(2_900))     // released only when the provider ended
        let third = await pipeline(.returns(Self.search), gate: gate).run(Self.utterance)
        #expect(third.verdict == "ALLOWED|searchWeb|pasta")
    }

    @Test func cancellationStopsTheRequest() async throws {
        let gate = RequestGate()
        let p = pipeline(.returns(Self.search, after: .seconds(10)), gate: gate)
        let task = Task { await p.run(Self.utterance) }
        #expect(await eventually { await gate.isBusy })                   // the request is really running
        task.cancel()
        let o = await task.value
        #expect(o.verdict == "REJECTED|E_CANCELLED" && !o.isAllowed)
        #expect(await eventually { await gate.isBusy == false })
    }

    @Test func concurrentRequestsAreRejectedNotDropped() async {
        let gate = RequestGate()
        let g = Scripted.returns(Self.search, after: .seconds(2))        // long enough that all 10 overlap
        let p = pipeline(g, gate: gate)
        let outcomes = await withTaskGroup(of: Outcome.self) { group in
            for _ in 0..<10 { group.addTask { await p.run(Self.utterance) } }
            return await group.reduce(into: [Outcome]()) { $0.append($1) }
        }
        #expect(outcomes.count == 10)                                       // every request got an answer
        #expect(outcomes.filter(\.isAllowed).count == 1)
        #expect(outcomes.filter { $0.verdict == "REJECTED|E_BUSY" }.count == 9)
        #expect(outcomes.filter { $0.code == "E_BUSY" }.allSatisfy { $0.modelCalls == 0 && $0.summary.contains("previous request") })
        #expect(g.counter.value == 1)
        #expect(await gate.isBusy == false)
    }

    @Test func repeatedRequestsEachRunOnceWithoutRetries() async {
        let ok = Scripted.returns(Self.search)
        let p = pipeline(ok)
        for _ in 0..<5 { #expect(await p.run(Self.utterance).isAllowed) }
        #expect(ok.counter.value == 5)

        let failing = Scripted.fails()
        let o = await pipeline(failing).run(Self.utterance)
        #expect(o.verdict == "REJECTED|E_GENERATION" && o.errorDescription != nil)
        #expect(failing.counter.value == 1)                                 // no automatic retry
        #expect(o.summary.contains("Nothing was done"))
    }

    @Test func gateIsReleasedAfterEveryKindOfEnding() async {
        let gate = RequestGate()
        _ = await pipeline(.fails(), gate: gate).run(Self.utterance)
        _ = await pipeline(.returns(.init(intent: .unsupported)), gate: gate).run("Book a flight")
        _ = await pipeline(.returns(.init(intent: .openApp, appName: "Safari")), confirmer: RecordingConfirmer(.declined), gate: gate).run("Open Safari")
        _ = await Pipeline(generator: Scripted.returns(Self.search), checkAvailability: { .unavailable("off") }, energy: calm, gate: gate).run(Self.utterance)
        #expect(await gate.isBusy == false)
        #expect(await pipeline(.returns(Self.search), gate: gate).run(Self.utterance).isAllowed)
    }

    @Test func unavailableModelGivesAClearMessageAndNoCall() async {
        let g = Scripted.returns(Self.search)
        let o = await Pipeline(generator: g, checkAvailability: { .unavailable("Apple Intelligence is turned off.") }, energy: calm).run(Self.utterance)
        #expect(o.stage == .availability && g.counter.value == 0)
        #expect(o.summary == "Apple Intelligence is turned off. Nothing was done.")
    }

    @Test(arguments: [EnergyState.Thermal.serious, .critical])
    func hotDeviceRefusesAIWork(_ t: EnergyState.Thermal) async {
        let g = Scripted.returns(Self.search)
        let o = await pipeline(g, energy: { EnergyState(thermal: t, lowPowerMode: false) }).run(Self.utterance)
        #expect(o.verdict == "REJECTED|E_THERMAL" && o.stage == .energy && g.counter.value == 0)
        #expect(o.summary.contains("too warm"))
    }

    @Test func fairThermalStateProceeds() async {
        let o = await pipeline(.returns(Self.search), energy: { EnergyState(thermal: .fair, lowPowerMode: false) }).run(Self.utterance)
        #expect(o.isAllowed)
    }

    @Test func lowPowerModeReducesWork() async {
        let low: @Sendable () -> EnergyState = { EnergyState(thermal: .nominal, lowPowerMode: true) }
        #expect(EnergyPolicy.decide(low(), standard: .standard) == .proceed(.lowPower))
        #expect(PipelineLimits.lowPower.maxCharacters == 200 && PipelineLimits.lowPower.generationTimeout == .seconds(8))

        let g = Scripted.returns(Self.search)
        let long = "Search for pasta " + String(repeating: "x", count: 250)   // fine normally, too long in Low Power Mode
        let o = await pipeline(g, energy: low).run(long)
        #expect(o.code == "E_NO_INPUT" && g.counter.value == 0 && o.summary.contains("200 characters"))
        #expect(await pipeline(.returns(Self.search), energy: calm).run(long).code != "E_NO_INPUT")
        #expect(await pipeline(.returns(Self.search), energy: low).run(Self.utterance).isAllowed)
    }

    @Test func runWithTimeoutBasics() async {
        if case .value(let v) = await runWithTimeout(.seconds(1), { 42 }) { #expect(v == 42) } else { Issue.record("expected value") }
        if case .timedOut = await runWithTimeout(.milliseconds(20), { try await Task.sleep(for: .seconds(5)); return 1 }) {} else { Issue.record("expected timeout") }
        if case .failed = await runWithTimeout(.seconds(1), { () async throws -> Int in throw ScriptedError() }) {} else { Issue.record("expected failure") }
    }

    /// Regression (seen on CI): a request cancelled at any moment must free the one-at-a-time gate.
    /// Previously, cancelling before the model operation had started skipped the operation entirely,
    /// so the gate hold it was meant to release leaked and every later request was refused as busy.
    @Test func cancellationAtAnyMomentFreesTheGate() async {
        let stuck = Counter()
        await withTaskGroup(of: Void.self) { group in
            for i in 0..<400 {
                group.addTask {
                    let gate = RequestGate()
                    let p = pipeline(.returns(Self.search, after: .seconds(30)), gate: gate)
                    let t = Task { await p.run(Self.utterance) }
                    var x = 0; for k in 0..<((i % 40) * 300) { x &+= k }   // cancel at many different moments
                    if x == -1 { print(x) }
                    t.cancel()
                    _ = await t.value
                    if !(await eventually(within: .seconds(3)) { await gate.isBusy == false }) { stuck.add(1) }
                }
            }
        }
        #expect(stuck.value == 0, "gates left busy after cancellation: \(stuck.value) of 400")
    }

    final class Counter: @unchecked Sendable {
        private let lock = NSLock(); private var n = 0
        var value: Int { lock.withLock { n } }
        func add(_ d: Int) { lock.withLock { n += d } }
    }
}
