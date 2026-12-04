import AppIntents
import LYRAKit

/// "Ask LYRA": request → checks → On-Device model → plan builder → validator → confirmation (state-changing
/// actions only, through the system's confirmation prompt) → dialog.
/// Nothing is executed: the dialog only says what would happen.
struct AskLYRAIntent: AppIntent {
    static let title: LocalizedStringResource = "Ask LYRA"
    static let description = IntentDescription("Ask LYRA to search the web, check your schedule, or open Safari. Runs on device.")
    static let openAppWhenRun = false

    @Parameter(title: "Request", requestValueDialog: "What would you like LYRA to do?")
    var request: String

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let intent = self
        let confirmer = ClosureConfirmation { action in
            do {
                try await intent.requestConfirmation(actionName: action.kind == .clarification ? .search : .open,
                                                     dialog: "\(action.prompt) (Simulated: nothing will actually happen.)")
                return .confirmed
            } catch {
                return .declined          // the user cancelled, or the prompt could not be shown
            }
        }
        let outcome = await Pipeline(confirmer: confirmer, gate: Pipeline.sharedGate).run(request)
        return .result(dialog: "\(outcome.summary)")
    }
}

struct LYRAShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: AskLYRAIntent(),
                    phrases: ["Ask \(.applicationName)"],
                    shortTitle: "Ask LYRA",
                    systemImageName: "sparkles")
    }
}
