import Foundation

// Execution layer. The ONLY way to obtain something executable is an ALLOWED pipeline outcome:
// `ApprovedAction` has no public initializer, so no other layer (conversation, Sentinel, briefing, UI)
// can construct one. In this prototype every executor is simulated; real execution is not enabled.

/// An action that passed every check (screen, model checks, plan builder, validator, and confirmation or
/// clarification where required). Created only by `Outcome.approvedAction`.
public struct ApprovedAction: Sendable, Equatable {
    public let intent: LYRAIntent
    public let value: String          // search terms, or app name; "" for checkSchedule
    public let plan: String           // the exact plan the validator accepted
    public let validatorVerdict: String

    fileprivate init(intent: LYRAIntent, value: String, plan: String, validatorVerdict: String) {
        self.intent = intent; self.value = value; self.plan = plan; self.validatorVerdict = validatorVerdict
    }
}

extension Outcome {
    /// Non-nil only for an ALLOWED outcome with a plan whose validator verdict was also ALLOWED and matches.
    public var approvedAction: ApprovedAction? {
        guard isAllowed, let plan, let v = validatorVerdict, v == verdict, PlanValidator.isAllowed(v),
              PlanValidator.verdict(for: plan) == v,                         // re-validated, never trusted
              let intent = pendingAction?.intent else { return nil }
        let parts = v.split(separator: "|", maxSplits: 2).map(String.init)
        let value = intent == .checkSchedule ? "" : (parts.count > 2 ? parts[2] : "")
        return ApprovedAction(intent: intent, value: value, plan: plan, validatorVerdict: v)
    }
}

public struct ExecutionResult: Sendable, Equatable {
    public var simulated: Bool
    public var message: String
}

/// Carries out an approved action. Implementations must not accept anything but `ApprovedAction`.
public protocol ActionExecutor: Sendable {
    func execute(_ action: ApprovedAction) async -> ExecutionResult
}

/// The only executor in this prototype: describes what would happen, touches nothing.
public struct SimulatedExecutor: ActionExecutor {
    public init() {}
    public func execute(_ action: ApprovedAction) async -> ExecutionResult {
        let text = switch action.intent {
        case .searchWeb: "Simulated: would search the web for “\(action.value)”."
        case .checkSchedule: "Simulated: would read today's schedule."
        case .openApp: "Simulated: would open \(action.value)."
        case .unsupported: "Nothing to do."
        }
        return ExecutionResult(simulated: true, message: text)
    }
}
