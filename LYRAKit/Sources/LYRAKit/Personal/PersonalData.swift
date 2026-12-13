import Foundation

// Module 3: personal data behind a protocol. Calendar and reminder text is UNTRUSTED data: it is shown or
// spoken, never interpreted as a request. Sample data is used until the owner grants access.

public struct CalendarEvent: Sendable, Equatable {
    public var title: String
    public var start: Date
    public var end: Date
    public var location: String?
    public var isAllDay: Bool
    public init(title: String, start: Date, end: Date, location: String? = nil, isAllDay: Bool = false) {
        self.title = title; self.start = start; self.end = end; self.location = location; self.isAllDay = isAllDay
    }
}

public struct ReminderItem: Sendable, Equatable {
    public enum Priority: Int, Sendable, Comparable {
        case none = 0, low = 1, medium = 2, high = 3
        public static func < (a: Priority, b: Priority) -> Bool { a.rawValue < b.rawValue }
    }
    public var title: String
    public var due: Date?
    public var priority: Priority
    public var isCompleted: Bool
    public var completedAt: Date?
    public var estimatedMinutes: Int
    /// The system's identifier for a real reminder (nil for sample data), so it can be marked as done.
    public var identifier: String?
    public init(title: String, due: Date? = nil, priority: Priority = .none, isCompleted: Bool = false,
                completedAt: Date? = nil, estimatedMinutes: Int = 30, identifier: String? = nil) {
        self.title = title; self.due = due; self.priority = priority; self.isCompleted = isCompleted
        self.completedAt = completedAt; self.estimatedMinutes = estimatedMinutes; self.identifier = identifier
    }
}

public protocol PersonalDataSource: Sendable {
    var isSimulated: Bool { get }
    func events(in interval: DateInterval) async throws -> [CalendarEvent]
    func reminders() async throws -> [ReminderItem]
}

/// Deterministic sample day, relative to `day` (used until calendar/reminders access is granted, and in tests).
public struct SampleData: PersonalDataSource {
    public let isSimulated = true
    let day: Date
    let calendar: Calendar
    public var extraEvents: [CalendarEvent] = []
    public var extraReminders: [ReminderItem] = []

    public init(day: Date, calendar: Calendar = .current) { self.day = calendar.startOfDay(for: day); self.calendar = calendar }

    func at(_ h: Int, _ m: Int = 0, dayOffset: Int = 0) -> Date {
        let d = calendar.date(byAdding: .day, value: dayOffset, to: day)!
        return calendar.date(bySettingHour: h, minute: m, second: 0, of: d)!
    }

    var all: [CalendarEvent] {
        [CalendarEvent(title: "Team stand-up", start: at(9, 30), end: at(9, 45), location: "Video call"),
         CalendarEvent(title: "Design review", start: at(11), end: at(12), location: "Room 4B"),
         CalendarEvent(title: "Lunch with Sam", start: at(12, 30), end: at(13, 30)),
         CalendarEvent(title: "Project work", start: at(15), end: at(16)),
         CalendarEvent(title: "Gym", start: at(18), end: at(19)),
         CalendarEvent(title: "Dentist", start: at(8, 30, dayOffset: 1), end: at(9, 15, dayOffset: 1), location: "Main St Clinic")]
        + extraEvents
    }

    public func events(in interval: DateInterval) async throws -> [CalendarEvent] {
        all.filter { $0.end > interval.start && $0.start < interval.end }.sorted { $0.start < $1.start }
    }

    public func reminders() async throws -> [ReminderItem] {
        [ReminderItem(title: "Submit expense report", due: at(17, dayOffset: -1), priority: .medium, estimatedMinutes: 20),
         ReminderItem(title: "Reply to Alex's email", due: at(14), priority: .high, estimatedMinutes: 15),
         ReminderItem(title: "Buy groceries", due: at(20), priority: .low, estimatedMinutes: 45),
         ReminderItem(title: "Read chapter 3", priority: .none, estimatedMinutes: 60),
         ReminderItem(title: "Book flights", due: at(12, dayOffset: 3), priority: .medium, estimatedMinutes: 30),
         ReminderItem(title: "Call the bank", due: at(10), priority: .high, isCompleted: true, completedAt: at(10, 5), estimatedMinutes: 10)]
        + extraReminders
    }
}
