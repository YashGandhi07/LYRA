import AppIntents
import LYRAKit

/// "Ask LYRA": request → checks → On-Device model → plan builder → validator → confirmation (state-changing
/// actions only, through the system's confirmation prompt) → dialog.
/// Approved actions run for real (see `AppExecution`); searches open in Safari only after the system prompt.
struct AskLYRAIntent: AppIntent {
    static let title: LocalizedStringResource = "Ask LYRA"
    static let description = IntentDescription("Ask LYRA anything: questions, your schedule, searches. Answered on device.")
    static let openAppWhenRun = false
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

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
        // The same conversation path as the Assistant tab: actions go through the checks and Siri's confirmation;
        // anything else is answered by the on-device model. Health questions are answered from local data only.
        if let q = HealthQuestion.classify(request) {
            await HealthKitService.shared.refreshIfStale()
            return .result(dialog: "\(await TalkModel.healthAnswerForSiri(q))")
        }
        let session = DialogueSession(responder: OnDeviceConversation(), pipeline: Pipeline.forApp(confirmer: confirmer),
                                      executor: AppExecution.executor())
        let r = await session.handle(request)
        if let link = r.link { return .result(opensIntent: OpenURLIntent(link), dialog: "\(r.text)") }
        return .result(dialog: "\(r.text)")
    }
}

struct LYRAShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: StartLYRAConversationIntent(),
                    phrases: ["Connect me to \(.applicationName)", "Talk to \(.applicationName)", "Start \(.applicationName)",
                              "Start a conversation with \(.applicationName)"],
                    shortTitle: "Talk to LYRA",
                    systemImageName: "waveform")
        AppShortcut(intent: SpokenBriefingIntent(),
                    phrases: ["Get my \(.applicationName) briefing", "Read my \(.applicationName) briefing", "Brief me with \(.applicationName)"],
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
        AppShortcut(intent: PlannedIntent(),
                    phrases: ["Ask \(.applicationName) what I have planned \(\.$day)", "Ask \(.applicationName) what's planned \(\.$day)",
                              "What do I have planned \(\.$day) in \(.applicationName)", "Check my schedule with \(.applicationName)",
                              "What's on my \(.applicationName) schedule"],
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
        AppShortcut(intent: NutritionTodayIntent(),
                    phrases: ["How am I doing on food in \(.applicationName)", "Ask \(.applicationName) about my calories", "My nutrition in \(.applicationName)"],
                    shortTitle: "Food today",
                    systemImageName: "fork.knife")
        AppShortcut(intent: AddReminderIntent(),
                    phrases: ["Remind me with \(.applicationName)", "Add a reminder with \(.applicationName)"],
                    shortTitle: "Add reminder",
                    systemImageName: "checklist")
    }
}
