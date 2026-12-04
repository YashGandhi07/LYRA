import AppIntents
import LYRAKit

// Module 6: typed Shortcuts/Siri actions. Each one runs through every LYRAKit check (screen, plan builder,
// grounding, validator, confirmation) with no model call. The Action Button and Spotlight can run any of
// these App Shortcuts; nothing is executed for real (simulated executor).

/// Shared confirmation through the system prompt.
private func systemConfirmer<I: AppIntent>(_ intent: I) -> ClosureConfirmation {
    ClosureConfirmation { action in
        do {
            try await intent.requestConfirmation(actionName: action.kind == .clarification ? .search : .open,
                                                 dialog: "\(action.prompt) (Simulated: nothing will actually happen.)")
            return .confirmed
        } catch {
            return .declined
        }
    }
}

private func answer(_ o: Outcome) async -> String {
    if let approved = o.approvedAction { return await SimulatedExecutor().execute(approved).message }
    return o.summary
}

struct SearchWebIntent: AppIntent {
    static let title: LocalizedStringResource = "Search the Web with LYRA"
    static let description = IntentDescription("Checks the search terms, then (simulated) searches the web.")
    static let openAppWhenRun = false

    @Parameter(title: "Search terms", requestValueDialog: "What should I search for?")
    var terms: String

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let o = await Pipeline.forApp(confirmer: systemConfirmer(self)).run(TypedRequest.searchWeb(terms))
        return .result(dialog: "\(await answer(o))")
    }
}

struct CheckScheduleIntent: AppIntent {
    static let title: LocalizedStringResource = "Check My Schedule with LYRA"
    static let description = IntentDescription("Reports today's schedule (sample data until calendar access is granted).")
    static let openAppWhenRun = false

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let o = await Pipeline.forApp(confirmer: NoConfirmation()).run(TypedRequest.checkSchedule)
        return .result(dialog: "\(await answer(o))")
    }
}

struct OpenSafariIntent: AppIntent {
    static let title: LocalizedStringResource = "Open Safari with LYRA"
    static let description = IntentDescription("Asks for confirmation, then (simulated) opens Safari.")
    static let openAppWhenRun = false

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let o = await Pipeline.forApp(confirmer: systemConfirmer(self)).run(TypedRequest.openApp("Safari"))
        return .result(dialog: "\(await answer(o))")
    }
}
