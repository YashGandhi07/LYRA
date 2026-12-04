import Foundation

// Module 6: entry points with typed parameters (Shortcuts actions, Siri, Action Button, Control Center).
// They skip the language model (the request is already structured) but NOT the checks: the typed
// request is turned back into plain words and runs through the same screen, plan builder, grounding,
// validator and confirmation as anything typed or spoken.

/// Returns a request that is already structured. Never calls a model.
struct FixedRequest: RequestGenerating {
    let request: GeneratedRequest
    func generate(_ utterance: String) async throws -> GeneratedRequest { request }
}

public enum TypedRequest: Sendable, Equatable {
    case searchWeb(String)
    case checkSchedule
    case openApp(String)

    /// The plain-words form the checks see (and ground against).
    public var utterance: String {
        switch self {
        case .searchWeb(let t): "Search for \(t)"
        case .checkSchedule: "Check my schedule"
        case .openApp(let a): "Open \(a)"
        }
    }

    var generated: GeneratedRequest {
        switch self {
        case .searchWeb(let t): GeneratedRequest(intent: .searchWeb, searchTerm: t)
        case .checkSchedule: GeneratedRequest(intent: .checkSchedule)
        case .openApp(let a): GeneratedRequest(intent: .openApp, appName: a)
        }
    }
}

extension Pipeline {
    /// Runs a typed request through every check, with no model call. Uses this pipeline's gate, energy,
    /// limits and confirmer; the call budget is not used because the model is not used.
    public func run(_ typed: TypedRequest) async -> Outcome {
        let p = Pipeline(generator: FixedRequest(request: typed.generated), checkAvailability: { .available },
                         energy: energy, confirmer: confirmer, gate: gate, limits: limits, watch: NoEnergyWatch(), budget: nil)
        var o = await p.run(typed.utterance)
        o.modelCalls = 0
        return o
    }
}
