import Foundation

/// Where a request ended. Every failure names its stage, so a failure is never ambiguous.
public enum Stage: String, Sendable {
    case input, energy, busy, availability, generation, termValidation, planConstruction, validation,
         clarification, confirmation, done
}

public struct Outcome: Sendable {
    public var stage: Stage
    public var generated: GeneratedRequest?
    public var plan: String?
    /// Final result: `ALLOWED|…` only when every check passed and, for a state-changing action, the user
    /// confirmed. Otherwise `REJECTED|<code>`.
    public var verdict: String
    public var modelCalls: Int
    /// Diagnostic only (for the Mac probe and notes); never shown as a plan or executed.
    public var errorDescription: String? = nil
    /// The validator's own verdict, kept even when a later step (confirmation) cancels the action.
    public var validatorVerdict: String? = nil
    /// The action that was (or would have been) put to the user for confirmation.
    public var pendingAction: PendingAction? = nil
    public var confirmation: ConfirmationDecision? = nil
    /// Extra wording for the user-facing message (for example which limit was exceeded).
    public var note: String? = nil

    public var isAllowed: Bool { PlanValidator.isAllowed(verdict) }

    public var code: String {
        let parts = verdict.split(separator: "|").map(String.init)
        return parts.count > 1 ? parts[1] : ""
    }

    /// Short, natural sentence for the dialog and the UI. Nothing is executed in this prototype.
    public var summary: String {
        if isAllowed {
            let parts = verdict.split(separator: "|", maxSplits: 2).map(String.init)
            let value = parts.count > 2 ? parts[2] : ""
            switch code {
            case "searchWeb": return "I would search the web for “\(value)”. (Simulated: nothing was opened.)"
            case "checkSchedule": return "I would check your schedule. (Simulated: your calendar was not read.)"
            case "openApp": return "Confirmed. I would open \(value). (Simulated: nothing was opened.)"
            default: return "I can't do that."
            }
        }
        let nothing = " Nothing was done."
        switch code {
        case "E_NO_INPUT": return note ?? "Please type or say a request."
        case "E_INPUT_INVALID": return "That request contains characters I can't accept." + nothing
        case "E_UNSUPPORTED_LANGUAGE": return "For now I only understand requests in English." + nothing
        case "E_CLARIFICATION_DECLINED": return "Okay, I won't search for that." + nothing
        case "E_INJECTION_SUSPECTED": return "That request looks like an attempt to change my instructions, so I won't act on it." + nothing
        case "E_MULTIPLE_INSTRUCTIONS": return "Please ask for one thing at a time." + nothing
        case "E_AMBIGUOUS": return "I'm not sure what you mean. Please say exactly what you'd like." + nothing
        case "E_UNSUPPORTED", "E_UNSUPPORTED_ACTION", "E_INTENT_MISMATCH", "E_INTENT":
            return "I can't do that yet. I can search the web, check your schedule, or open Safari." + nothing
        case "E_APP", "E_APP_UNGROUNDED": return "For now I can only open Safari." + nothing
        case "E_BUSY": return "I'm still finishing your previous request. Please try again in a moment." + nothing
        case "E_RATE_LIMITED": return "I've answered a lot of requests in the last minute, so I'm pausing briefly to save energy. Please try again shortly." + nothing
        case "E_THERMAL": return "Your device is too warm right now, so I've paused AI requests. Please try again in a few minutes." + nothing
        case "E_UNAVAILABLE": return (verdict.split(separator: "|", maxSplits: 2).dropFirst(2).first.map(String.init) ?? "Apple Intelligence is unavailable.") + nothing
        case "E_TIMEOUT": return "That took too long, so I stopped." + nothing
        case "E_CANCELLED": return "The request was cancelled." + nothing
        case "E_GENERATION": return "Something went wrong with the on-device model." + nothing
        case "E_DECLINED": return "Cancelled at your request." + nothing
        case "E_CONFIRMATION_TIMEOUT": return "I didn't get a confirmation in time, so I cancelled it." + nothing
        case "E_NOT_CONFIRMED": return "This action needs your confirmation, which isn't available here." + nothing
        default: return "I couldn't turn that into a safe action." + nothing
        }
    }
}

/// request → input checks → energy → one-at-a-time gate → availability → model (bounded) →
/// intent checks → plan builder → value checks → validator → confirmation (state-changing only).
/// Nothing is ever executed: the prototype only reports what would happen.
public struct Pipeline: Sendable {
    let generator: any RequestGenerating
    let checkAvailability: @Sendable () -> OnDeviceGenerator.Availability
    let energy: @Sendable () -> EnergyState
    let confirmer: any ActionConfirming
    let gate: RequestGate
    let limits: PipelineLimits
    let watch: any EnergyWatching
    let budget: CallBudget?

    /// - Parameters: every dependency is injectable, so tests never reach the real model or device state.
    ///   The defaults are the real ones; `gate` defaults to a new gate, so share one `Pipeline` (see `shared`)
    ///   wherever requests must not overlap.
    public init(generator: any RequestGenerating = OnDeviceGenerator(),
                checkAvailability: @escaping @Sendable () -> OnDeviceGenerator.Availability = OnDeviceGenerator.availability,
                energy: @escaping @Sendable () -> EnergyState = EnergyState.current,
                confirmer: any ActionConfirming = NoConfirmation(),
                gate: RequestGate = RequestGate(),
                limits: PipelineLimits = .standard,
                watch: any EnergyWatching = NoEnergyWatch(),
                budget: CallBudget? = nil) {
        self.generator = generator
        self.checkAvailability = checkAvailability
        self.energy = energy
        self.confirmer = confirmer
        self.gate = gate
        self.limits = limits
        self.watch = watch
        self.budget = budget
    }

    /// Model-call cap for the whole app process (Module 7): at most 20 calls a minute from any entry point.
    public static let sharedBudget = CallBudget(maxCalls: 20, per: .seconds(60))

    /// The configuration every real entry point uses (app window, "Ask LYRA", future voice and briefings):
    /// shared gate, shared call budget, live thermal/Low Power monitoring.
    public static func forApp(confirmer: any ActionConfirming) -> Pipeline {
        Pipeline(confirmer: confirmer, gate: sharedGate, watch: SystemEnergyWatch(), budget: sharedBudget)
    }

    /// One gate for the whole app process: the app window and "Ask LYRA" never run two requests at once.
    public static let sharedGate = RequestGate()

    public static var maxUtteranceLength: Int { PipelineLimits.standard.maxCharacters }

    /// Full diagnostic text for an error: type, reflection, and LocalizedError fields.
    public static func describe(_ error: any Error) -> String {
        var lines = ["type: \(String(reflecting: type(of: error)))",
                     "reflection: \(String(reflecting: error))",
                     "localizedDescription: \(error.localizedDescription)"]
        if let e = error as? LocalizedError {
            if let r = e.failureReason { lines.append("failureReason: \(r)") }
            if let r = e.recoverySuggestion { lines.append("recoverySuggestion: \(r)") }
        }
        let ns = error as NSError
        lines.append("NSError: domain=\(ns.domain) code=\(ns.code) userInfo=\(ns.userInfo)")
        return lines.joined(separator: "\n              ")
    }

    static func reject(_ stage: Stage, _ code: String, calls: Int = 0, note: String? = nil) -> Outcome {
        Outcome(stage: stage, verdict: "REJECTED|\(code)", modelCalls: calls, note: note)
    }

    public func run(_ utterance: String) async -> Outcome {
        await run(utterance, skipScreen: false)
    }

    /// `skipScreen` exists only for the live adversarial suite's model-layer mode (measuring what the
    /// model does on its own). The app and the App Intent always use `run(_:)`.
    public func run(_ utterance: String, skipScreen: Bool) async -> Outcome {
        // 1. Energy first: it decides the limits.
        let active: PipelineLimits
        switch EnergyPolicy.decide(energy(), standard: limits) {
        case .refuse: return Self.reject(.energy, "E_THERMAL")
        case .proceed(let l): active = l
        }

        // 2. Input bounds, before anything else touches the text.
        let text = utterance.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return Self.reject(.input, "E_NO_INPUT") }
        guard text.count <= active.maxCharacters, text.utf8.count <= active.maxUTF8Bytes else {
            return Self.reject(.input, "E_NO_INPUT",
                               note: "That request is too long. Please keep it under \(active.maxCharacters) characters. Nothing was done.")
        }

        // 3. Deterministic screening (no model call).
        if RequestScreen.hasForbiddenScalars(text) { return Self.reject(.input, RequestScreen.Finding.invalidCharacters.rawValue) }
        if !skipScreen, let finding = RequestScreen.screen(text) { return Self.reject(.input, finding.rawValue) }

        // 4. One request at a time.
        guard await gate.tryAcquire() else { return Self.reject(.busy, "E_BUSY") }
        let outcome = await guarded(text, limits: active)
        await gate.release()
        return outcome
    }

    private func guarded(_ text: String, limits active: PipelineLimits) async -> Outcome {
        if case .unavailable(let why) = checkAvailability() {
            return Self.reject(.availability, "E_UNAVAILABLE|\(why)")
        }

        // 5a. Bounded AI use (Module 7): a process-wide cap on model calls. No queue, no retry.
        if let budget, !(await budget.take()) { return Self.reject(.generation, "E_RATE_LIMITED") }

        // 5. One bounded model call. The gate is held until the call itself ends, even after a timeout.
        await gate.retain()
        let generator = self.generator, gate = self.gate
        let generation = Task {
            await runWithTimeout(active.generationTimeout) { () async throws -> GeneratedRequest in
                do {
                    try Task.checkCancellation()                  // cancelled before it began: no model call
                    let r = try await generator.generate(text)
                    await gate.release()
                    return r
                } catch {
                    await gate.release()
                    throw error
                }
            }
        }
        // Module 7: if the device becomes too hot while the model runs, stop the call at once.
        let watch = self.watch, standard = self.limits
        let heatStop = Task {
            for await state in watch.changes() {
                if case .refuse = EnergyPolicy.decide(state, standard: standard) { generation.cancel(); return true }
            }
            return false
        }
        let result = await withTaskCancellationHandler { await generation.value } onCancel: { generation.cancel() }
        heatStop.cancel()
        let stoppedForHeat = await heatStop.value
        let generated: GeneratedRequest
        switch result {
        case .value(let g): generated = g
        case .timedOut: return Self.reject(.generation, "E_TIMEOUT", calls: 1)
        case .cancelled: return Self.reject(stoppedForHeat ? .energy : .generation, stoppedForHeat ? "E_THERMAL" : "E_CANCELLED", calls: 1)
        case .failed(let error):
            var o = Self.reject(.generation, "E_GENERATION", calls: 1)
            o.errorDescription = Self.describe(error)
            return o
        }

        // 6. Checks on the model's answer, then the deterministic plan. Raw model output is never trusted.
        var o = Outcome(stage: .planConstruction, generated: generated, verdict: "", modelCalls: 1)
        var request = generated
        var cue: IntentSafety.CueDecision
        if generated.intent == .unsupported {
            // A question the model could not place: offer a web search built from the USER'S words (never the
            // model's), with an explicit yes. Anything else unsupported is rejected.
            guard Cues.isQuestion(text), !IntentSafety.isForbiddenAction(text), let term = Cues.termFromUserWords(text) else {
                o.verdict = "REJECTED|\(PlanBuilder.Failure.unsupported.rawValue)"; return o
            }
            request = GeneratedRequest(intent: .searchWeb, searchTerm: term)
            cue = .clarify
        } else {
            do { try IntentSafety.checkIntent(generated, utterance: text) } catch {
                o.verdict = "REJECTED|\(error.rawValue)"; return o
            }
            request.appName = AppCatalog.canonical(generated.appName)   // "safari" → "Safari"; others unchanged
            cue = .proceed
        }
        let plan: String
        do { plan = try PlanBuilder.plan(for: request) } catch {
            o.stage = .termValidation; o.verdict = "REJECTED|\(error.rawValue)"; return o
        }
        do { try IntentSafety.checkValues(request, utterance: text) } catch {
            o.stage = .termValidation; o.verdict = "REJECTED|\(error.rawValue)"; return o
        }
        if cue == .proceed { cue = IntentSafety.authorize(request, utterance: text) }   // F4
        if cue == .mismatch { o.verdict = "REJECTED|\(IntentSafety.Failure.intentMismatch.rawValue)"; return o }

        // 7. The validator (unchanged port of LYRA Validate).
        o.plan = plan
        let verdict = PlanValidator.verdict(for: plan)
        o.validatorVerdict = verdict
        guard PlanValidator.isAllowed(verdict) else { o.stage = .validation; o.verdict = verdict; return o }
        o.pendingAction = PendingAction.from(validatorVerdict: verdict, intent: request.intent)
        if cue == .clarify { o.pendingAction?.kind = .clarification }

        // 8. Read-only and clearly asked for: done (simulated). Unclear read-only: clarification.
        //    State-changing: explicit, bounded confirmation first.
        guard let action = o.pendingAction, cue == .clarify || request.intent.risk == .stateChanging else {
            o.stage = .done; o.verdict = verdict; return o
        }
        o.stage = action.kind == .clarification ? .clarification : .confirmation
        let confirmer = self.confirmer
        let decision: ConfirmationDecision = switch await runWithTimeout(active.confirmationTimeout, { await confirmer.confirm(action) }) {
        case .value(let d): d
        case .timedOut: .timedOut
        case .cancelled, .failed: .declined
        }
        o.confirmation = decision
        switch decision {
        case .confirmed: o.stage = .done; o.verdict = verdict
        case .declined: o.verdict = action.kind == .clarification ? "REJECTED|E_CLARIFICATION_DECLINED" : "REJECTED|E_DECLINED"
        case .timedOut: o.verdict = "REJECTED|E_CONFIRMATION_TIMEOUT"
        case .unavailable: o.verdict = "REJECTED|E_NOT_CONFIRMED"
        }
        return o
    }
}
