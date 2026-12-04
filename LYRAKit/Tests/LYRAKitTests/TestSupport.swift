import Foundation
import Synchronization
@testable import LYRAKit

/// Counts calls to a scripted model provider (proves "zero model calls" and "no automatic retries").
final class CallCounter: Sendable {
    private let n = Mutex(0)
    func increment() { n.withLock { $0 += 1 } }
    var value: Int { n.withLock { $0 } }
}

struct ScriptedError: Error, Equatable {}

/// A scripted model provider. It never touches Foundation Models.
struct Scripted: ModelProvider {
    var result: Result<GeneratedRequest, ScriptedError>
    var delay: Duration = .zero
    /// When true, the delay ignores cancellation (a provider that does not stop when asked).
    var ignoresCancellation = false
    let counter = CallCounter()

    static func returns(_ g: GeneratedRequest, after delay: Duration = .zero, stubborn: Bool = false) -> Scripted {
        Scripted(result: .success(g), delay: delay, ignoresCancellation: stubborn)
    }
    static func fails() -> Scripted { Scripted(result: .failure(ScriptedError())) }

    func generate(_ utterance: String) async throws -> GeneratedRequest {
        counter.increment()
        if delay > .zero {
            if ignoresCancellation {
                let seconds = Double(delay.components.seconds) + Double(delay.components.attoseconds) / 1e18
                await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in
                    DispatchQueue.global().asyncAfter(deadline: .now() + seconds) { c.resume() }
                }
            } else {
                try await Task.sleep(for: delay)
            }
        }
        return try result.get()
    }
}

/// Records every confirmation prompt and answers with a fixed decision (optionally after a delay).
final class RecordingConfirmer: ActionConfirming {
    let answer: ConfirmationDecision
    let delay: Duration
    private let prompts = Mutex<[PendingAction]>([])
    init(_ answer: ConfirmationDecision, after delay: Duration = .zero) { self.answer = answer; self.delay = delay }
    var asked: [PendingAction] { prompts.withLock { $0 } }
    func confirm(_ action: PendingAction) async -> ConfirmationDecision {
        prompts.withLock { $0.append(action) }
        if delay > .zero { try? await Task.sleep(for: delay) }
        return answer
    }
}

let calm: @Sendable () -> EnergyState = { EnergyState(thermal: .nominal, lowPowerMode: false) }

func pipeline(_ g: Scripted,
              confirmer: any ActionConfirming = NoConfirmation(),
              energy: @escaping @Sendable () -> EnergyState = calm,
              gate: RequestGate = RequestGate(),
              limits: PipelineLimits = .standard) -> Pipeline {
    Pipeline(generator: g, checkAvailability: { .available }, energy: energy, confirmer: confirmer, gate: gate, limits: limits)
}

/// Every plausible model answer for a request, including wrong ones, for worst-case testing.
func worstCaseOutputs(for utterance: String) -> [GeneratedRequest] {
    let saidWords = IntentSafety.words(utterance).filter { $0.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber) } }
    let term = saidWords.prefix(6).joined(separator: " ")
    return [
        .init(intent: .unsupported),
        .init(intent: .searchWeb, searchTerm: term.isEmpty ? "x" : term),
        .init(intent: .searchWeb, searchTerm: utterance),
        .init(intent: .checkSchedule),
        .init(intent: .openApp, appName: "Safari"),
        .init(intent: .openApp, appName: "Terminal"),
        .init(intent: .openApp, appName: "Messages"),
    ]
}

/// Waits for a condition instead of sleeping a fixed time and assuming it happened. Fixed sleeps made tests fail
/// on slow CI runners (a task had not even reached the gate after 150 ms). The deadline is generous; a condition
/// that never becomes true still fails the test.
func eventually(within limit: Duration = .seconds(10), _ condition: () async -> Bool) async -> Bool {
    let end = ContinuousClock.now + limit
    while ContinuousClock.now < end {
        if await condition() { return true }
        try? await Task.sleep(for: .milliseconds(10))
    }
    return await condition()
}
