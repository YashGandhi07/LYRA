import AppIntents

/// Opens the LYRA app. Defined identically in the app target, as Apple requires for controls that open the app.
struct OpenLYRAIntent: AppIntent {
    static let title: LocalizedStringResource = "Open LYRA"
    static let description = IntentDescription("Opens LYRA. Does nothing else.")
    static let openAppWhenRun = true
    func perform() async throws -> some IntentResult { .result() }
}

/// Same type as in the app target. The system runs the app's version, which opens the voice conversation.
struct StartLYRAConversationIntent: AppIntent {
    static let title: LocalizedStringResource = "Talk to LYRA"
    static let description = IntentDescription("Opens a voice conversation with LYRA.")
    static let openAppWhenRun = true
    func perform() async throws -> some IntentResult { .result() }
}
