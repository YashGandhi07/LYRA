import AppIntents
import Foundation
import LYRAKit
#if os(iOS) && canImport(AlarmKit)
import AlarmKit
import SwiftUI
#endif

#if os(iOS)
/// The Answer button on a LYRA alarm opens the app at the Call screen. Nothing is prepared in the background.
struct AnswerLYRACallIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Answer LYRA Alarm"
    static let openAppWhenRun = true
    @Parameter(title: "Purpose") var purpose: String
    init() {}
    init(purpose: CallPurpose) { self.purpose = purpose.rawValue }
    @MainActor
    func perform() async throws -> some IntentResult {
        CallInbox.shared.pending = CallPurpose(rawValue: purpose) ?? .morningBriefing
        return .result()
    }
}
#endif

/// In-memory hand-off from the Answer intent to the Call screen.
@MainActor @Observable
final class CallInbox {
    static let shared = CallInbox()
    var pending: CallPurpose?
}

#if os(iOS) && canImport(AlarmKit)
struct LYRACallMetadata: AlarmMetadata { var purpose: String }

/// AlarmKit adapter (iPhone). Needs the user's alarm permission; LYRA requests it only from a button tap.
struct AlarmKitScheduler: AlarmScheduling {
    func authorization() async -> PermissionState {
        switch AlarmManager.shared.authorizationState {
        case .authorized: .granted
        case .denied: .denied
        case .notDetermined: .notDetermined
        @unknown default: .unavailable
        }
    }

    func requestAuthorization() async -> PermissionState {
        (try? await AlarmManager.shared.requestAuthorization()) == .authorized ? .granted : .denied
    }

    func schedule(_ request: CallAlarmRequest) async throws {
        let answer = AlarmButton(text: LocalizedStringResource(stringLiteral: CallPresentation.answerButton), textColor: .white,
                                 systemImageName: "waveform")
        let title = LocalizedStringResource(stringLiteral: request.title)
        let alert: AlarmPresentation.Alert
        if #available(iOS 26.1, *) {
            alert = AlarmPresentation.Alert(title: title, secondaryButton: answer, secondaryButtonBehavior: .custom)
        } else {
            alert = AlarmPresentation.Alert(title: title, stopButton: AlarmButton(text: "Stop", textColor: .white, systemImageName: "stop.fill"),
                                            secondaryButton: answer, secondaryButtonBehavior: .custom)
        }
        let attributes = AlarmAttributes<LYRACallMetadata>(presentation: AlarmPresentation(alert: alert),
                                                           metadata: LYRACallMetadata(purpose: request.purpose.rawValue),
                                                           tintColor: .indigo)
        let weekdays: [Locale.Weekday] = request.schedule.weekdays.sorted().compactMap {
            [.sunday, .monday, .tuesday, .wednesday, .thursday, .friday, .saturday][$0 - 1]
        }
        let time = Alarm.Schedule.Relative.Time(hour: request.schedule.hour, minute: request.schedule.minute)
        let schedule: Alarm.Schedule = if let at = request.fireAt { .fixed(at) } else {
            .relative(.init(time: time, repeats: weekdays.count == 7 || weekdays.isEmpty ? .never : .weekly(weekdays)))
        }
        _ = try await AlarmManager.shared.schedule(id: request.id, configuration: .alarm(
            schedule: schedule, attributes: attributes, secondaryIntent: AnswerLYRACallIntent(purpose: request.purpose)))
    }

    func cancel(id: UUID) async throws { try AlarmManager.shared.cancel(id: id) }
}
#endif

/// Mac (and any device without AlarmKit): alarms are unavailable; the practice call still works.
struct NoAlarms: AlarmScheduling {
    func authorization() async -> PermissionState { .unavailable }
    func schedule(_ request: CallAlarmRequest) async throws { throw AlarmSchedulingError.unavailable }
    func cancel(id: UUID) async throws {}
}
