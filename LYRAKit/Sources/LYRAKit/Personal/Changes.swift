import Foundation

// Changes LYRA can make to the user's own data. Each one starts from a tap in LYRA's interface (never from model
// output, a message or calendar text), is checked here first, and is carried out by the app through EventKit.

/// A reminder the user is about to add. Built only from what they typed in LYRA's "New reminder" sheet.
public struct ReminderDraft: Sendable, Equatable {
    public static let maxTitle = 120
    public static let maxDaysAhead = 5 * 366

    public var title: String
    public var due: Date?
    public var priority: ReminderItem.Priority

    public enum Problem: String, Error, Sendable, Equatable {
        case emptyTitle = "Give the reminder a title."
        case dueInPast = "That time has already passed."
        case dueTooFar = "Choose a date within the next five years."
    }

    public init(title: String, due: Date? = nil, priority: ReminderItem.Priority = .none) {
        self.title = title; self.due = due; self.priority = priority
    }

    /// The cleaned draft, or the first problem. A due time up to an hour ago is allowed (the sheet was open a while).
    public func validated(now: Date) throws(Problem) -> ReminderDraft {
        let clean = UserName.normalized(title, limit: Self.maxTitle)
        guard !clean.isEmpty else { throw .emptyTitle }
        if let due {
            guard due >= now.addingTimeInterval(-3_600) else { throw .dueInPast }
            guard due <= now.addingTimeInterval(Double(Self.maxDaysAhead) * 86_400) else { throw .dueTooFar }
        }
        return ReminderDraft(title: clean, due: due, priority: priority)
    }

    /// EventKit's priority scale: 1 high, 5 medium, 9 low, 0 none.
    public var eventKitPriority: Int {
        switch priority { case .high: 1; case .medium: 5; case .low: 9; case .none: 0 }
    }
}

public enum ChangeError: Error, Equatable, Sendable {
    case notAuthorized, notFound, sampleData, failed
    public var message: String {
        switch self {
        case .notAuthorized: "LYRA needs full access to Reminders for this. You can allow it in Settings."
        case .notFound: "I couldn't find that reminder. It may have been changed in the Reminders app."
        case .sampleData: "That's sample data, so there's nothing to change. Allow Reminders access to use your own."
        case .failed: "That didn't work, and nothing was changed. Please try again."
        }
    }
}

/// Writes to Reminders. The app's EventKit adapter implements it; tests use a fake.
public protocol ReminderWriting: Sendable {
    func add(_ draft: ReminderDraft) async throws(ChangeError) -> String
    func setCompleted(_ identifier: String, _ done: Bool) async throws(ChangeError)
}
