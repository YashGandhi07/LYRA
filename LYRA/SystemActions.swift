import EventKit
import Foundation
import LYRAKit

/// The executor the app uses everywhere: reads today's calendar for real (sample data until access is granted)
/// and prepares Safari links for approved searches. See `LiveExecutor`.
enum AppExecution {
    static func executor() -> LiveExecutor {
        LiveExecutor { await PersonalSources.choose(using: SystemPermissions(), now: Date()) }
    }
}

/// Adds reminders and marks them done through EventKit. Each call follows a tap in LYRA's interface; nothing here
/// is reachable from model output, messages or calendar text. Needs full Reminders access (asked in Settings).
final class EventKitReminderWriter: ReminderWriting, @unchecked Sendable {
    // EKEventStore is safe to use from multiple threads; LYRA calls it from one task at a time.
    private let store = EKEventStore()

    private func authorized() throws(ChangeError) {
        guard EKEventStore.authorizationStatus(for: .reminder) == .fullAccess else { throw .notAuthorized }
    }

    func add(_ draft: ReminderDraft) async throws(ChangeError) -> String {
        try authorized()
        guard let list = store.defaultCalendarForNewReminders() else { throw .failed }
        let r = EKReminder(eventStore: store)
        r.calendar = list
        r.title = draft.title
        r.priority = draft.eventKitPriority
        if let due = draft.due {
            r.dueDateComponents = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: due)
            r.addAlarm(EKAlarm(absoluteDate: due))
        }
        do { try store.save(r, commit: true) } catch { throw .failed }
        return r.calendarItemIdentifier
    }

    func setCompleted(_ identifier: String, _ done: Bool) async throws(ChangeError) {
        try authorized()
        guard let r = store.calendarItem(withIdentifier: identifier) as? EKReminder else { throw .notFound }
        r.isCompleted = done
        do { try store.save(r, commit: true) } catch { throw .failed }
    }
}
