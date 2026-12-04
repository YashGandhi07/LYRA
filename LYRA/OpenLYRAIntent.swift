import AppIntents

/// Opens the LYRA app. Defined identically in the app target, as Apple requires for controls that open the app.
struct OpenLYRAIntent: AppIntent {
    static let title: LocalizedStringResource = "Open LYRA"
    static let description = IntentDescription("Opens LYRA. Does nothing else.")
    static let openAppWhenRun = true
    func perform() async throws -> some IntentResult { .result() }
}
