import AppIntents

/// Opens LYRA. Does nothing else.
struct OpenLYRAIntent: AppIntent {
    static let title: LocalizedStringResource = "Open LYRA"
    static let description = IntentDescription("Opens LYRA. Does nothing else.")
    static let openAppWhenRun = true
    func perform() async throws -> some IntentResult { .result() }
}

/// "Hey Siri, connect me to LYRA." Opens LYRA straight into the voice conversation and starts listening if the
/// microphone and speech recognition are already allowed (otherwise the screen asks). Also used by the Action
/// Button and the Control Center control. The extension has an identical declaration that only opens the app;
/// this one, in the app, runs in the app.
struct StartLYRAConversationIntent: AppIntent {
    static let title: LocalizedStringResource = "Talk to LYRA"
    static let description = IntentDescription("Opens a voice conversation with LYRA.")
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        AppRouter.shared.openVoice(listen: true)
        return .result()
    }
}

/// "Get my LYRA briefing": opens the Briefing tab.
struct OpenLYRABriefingIntent: AppIntent {
    static let title: LocalizedStringResource = "Get My LYRA Briefing"
    static let description = IntentDescription("Opens today's briefing in LYRA.")
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        AppRouter.shared.voiceOpen = false
        AppRouter.shared.tab = .briefing
        return .result()
    }
}

/// "Check my LYRA updates": opens Sentinel.
struct OpenLYRAUpdatesIntent: AppIntent {
    static let title: LocalizedStringResource = "Check My LYRA Updates"
    static let description = IntentDescription("Opens LYRA's career updates (Sentinel).")
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        AppRouter.shared.voiceOpen = false
        AppRouter.shared.tab = .sentinel
        return .result()
    }
}
