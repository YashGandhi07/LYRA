import AppIntents
import LYRAKit

/// "Ask LYRA": request → checks → On-Device model → plan builder → validator → confirmation (state-changing
/// actions only, through the system's confirmation prompt) → dialog.
/// Approved actions run for real (see `AppExecution`); searches open in Safari only after the system prompt.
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
                                                     dialog: "\(action.prompt)")
                return .confirmed
            } catch {
                return .declined          // the user cancelled, or the prompt could not be shown
            }
        }
        return await intentResult(await Pipeline.forApp(confirmer: confirmer).run(request))
    }
}

struct LYRAShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: StartLYRAConversationIntent(),
                    phrases: ["Connect me to \(.applicationName)", "Talk to \(.applicationName)", "Start \(.applicationName)",
                              "Start a conversation with \(.applicationName)"],
                    shortTitle: "Talk to LYRA",
                    systemImageName: "waveform")
        AppShortcut(intent: OpenLYRABriefingIntent(),
                    phrases: ["Get my \(.applicationName) briefing", "Open my \(.applicationName) briefing"],
                    shortTitle: "My Briefing",
                    systemImageName: "sun.horizon")
        AppShortcut(intent: OpenLYRAUpdatesIntent(),
                    phrases: ["Check my \(.applicationName) updates", "Show my \(.applicationName) career updates"],
                    shortTitle: "Career Updates",
                    systemImageName: "briefcase")
        AppShortcut(intent: AskLYRAIntent(),
                    phrases: ["Ask \(.applicationName)"],
                    shortTitle: "Ask LYRA",
                    systemImageName: "sparkles")
        AppShortcut(intent: CheckScheduleIntent(),
                    phrases: ["Check my schedule with \(.applicationName)", "What's on my \(.applicationName) schedule"],
                    shortTitle: "My Schedule",
                    systemImageName: "calendar")
        AppShortcut(intent: SearchWebIntent(),
                    phrases: ["Search with \(.applicationName)"],
                    shortTitle: "Search",
                    systemImageName: "magnifyingglass")
        AppShortcut(intent: OpenSafariIntent(),
                    phrases: ["Open Safari with \(.applicationName)"],
                    shortTitle: "Open Safari",
                    systemImageName: "safari")
    }
}
