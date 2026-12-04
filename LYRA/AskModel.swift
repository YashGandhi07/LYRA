import Foundation
import LYRAKit
import Observation

/// State for the screen. Holds no view code, so the look can be replaced without touching this file,
/// LYRAKit (AI, checks, plan builder, validator) or the App Intent.
@MainActor @Observable
final class AskModel {
    var request = ""
    private(set) var result = ""
    private(set) var isWorking = false
    /// A state-changing action waiting for the user's Confirm or Cancel. Nil otherwise.
    private(set) var pendingConfirmation: PendingAction?
    private var confirmationContinuation: CheckedContinuation<ConfirmationDecision, Never>?
    private let executor: any ActionExecutor = SimulatedExecutor()

    var availabilityMessage: String? {
        if case .unavailable(let why) = OnDeviceGenerator.availability() { return why }
        return nil
    }

    func ask() async {
        guard !isWorking else {
            result = "I'm still finishing your previous request. Please try again in a moment."
            return
        }
        isWorking = true
        defer { isWorking = false }
        let pipeline = Pipeline(confirmer: ClosureConfirmation { [weak self] action in
            guard let self else { return .declined }
            return await self.presentConfirmation(action)
        }, gate: Pipeline.sharedGate)
        let outcome = await pipeline.run(request)
        // Execution layer: only an approved (ALLOWED, re-validated) action can be executed, and only simulated.
        if let approved = outcome.approvedAction {
            result = await executor.execute(approved).message
        } else {
            result = outcome.summary
        }
        request = ""                       // no request text is kept after the request ends
        resolveConfirmation(.declined)     // never leave a prompt open
    }

    func confirm() { resolveConfirmation(.confirmed) }
    func cancel() { resolveConfirmation(.declined) }

    private func presentConfirmation(_ action: PendingAction) async -> ConfirmationDecision {
        await withTaskCancellationHandler {
            await withCheckedContinuation { c in
                if Task.isCancelled { c.resume(returning: .timedOut); return }
                confirmationContinuation = c
                pendingConfirmation = action
            }
        } onCancel: {
            // The pipeline's confirmation timeout cancels this wait: close the prompt.
            Task { @MainActor [weak self] in self?.resolveConfirmation(.timedOut) }
        }
    }

    private func resolveConfirmation(_ d: ConfirmationDecision) {
        pendingConfirmation = nil
        confirmationContinuation?.resume(returning: d)
        confirmationContinuation = nil
    }
}
