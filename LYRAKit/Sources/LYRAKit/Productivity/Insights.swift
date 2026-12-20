import Foundation

// Productivity metrics. Every number here has a written definition (docs/PRODUCTIVITY.md) and returns nil when
// there isn't enough data to calculate it honestly, so the UI shows an empty state instead of an invented value.

public enum InsightRange: String, CaseIterable, Identifiable, Sendable {
    case today = "Today", week = "7D", month = "30D", quarter = "90D", year = "1Y"
    public var id: String { rawValue }
    public var days: Int { switch self { case .today: 1; case .week: 7; case .month: 30; case .quarter: 90; case .year: 365 } }
    /// The reference's segment titles. Rolling periods ending today, not calendar weeks or months.
    public var title: String { switch self { case .today: "Today"; case .week: "Week"; case .month: "Month"; case .quarter: "Quarter"; case .year: "Year" } }

    /// From the start of the first day up to `now`. 7D is today plus the six days before it.
    public func interval(now: Date, calendar: Calendar) -> DateInterval {
        let today = calendar.startOfDay(for: now)
        let start = calendar.date(byAdding: .day, value: -(days - 1), to: today)!
        return DateInterval(start: start, end: max(now, start))
    }

    /// The same number of days immediately before, for "vs. previous 7 days".
    public func previousInterval(now: Date, calendar: Calendar) -> DateInterval {
        let current = interval(now: now, calendar: calendar)
        let start = calendar.date(byAdding: .day, value: -days, to: current.start)!
        return DateInterval(start: start, end: current.start)
    }

    public var comparisonLabel: String {
        switch self { case .today: "vs. yesterday"; case .week: "vs. previous 7 days"; case .month: "vs. previous 30 days"; case .quarter: "vs. previous 90 days"; case .year: "vs. previous 365 days" }
    }
}

/// Planned and completed tasks in a period, from Reminders.
public struct TaskTally: Sendable, Equatable {
    public var completed: Int
    public var planned: Int
    public var outstanding: Int { planned - completed }
    /// completed ÷ planned, or nil when nothing was planned.
    public var rate: Double? { planned > 0 ? Double(completed) / Double(planned) : nil }

    public init(completed: Int, planned: Int) { self.completed = completed; self.planned = max(planned, completed) }

    /// A reminder counts as planned for the period if it was due in it or completed in it.
    /// It counts as completed if its completion date falls in the period.
    public static func from(_ reminders: [ReminderItem], in interval: DateInterval) -> TaskTally {
        var planned = 0, completed = 0
        for r in reminders {
            let dueIn = r.due.map { interval.contains($0) } ?? false
            let doneIn = r.isCompleted && (r.completedAt.map { interval.contains($0) } ?? false)
            if dueIn || doneIn { planned += 1 }
            if doneIn { completed += 1 }
        }
        return TaskTally(completed: completed, planned: planned)
    }
}

public struct ProductivityTargets: Codable, Sendable, Equatable {
    /// Daily minutes of focus, study and deep work combined that count as 100% focus achievement.
    public var dailyWorkMinutes: Int
    public init(dailyWorkMinutes: Int = 120) { self.dailyWorkMinutes = min(max(dailyWorkMinutes, 15), 720) }
}

public struct ProductivityReport: Sendable, Equatable {
    public struct Bucket: Sendable, Equatable, Identifiable {
        public var start: Date
        public var workMinutes: Double
        public var id: Date { start }
    }
    public struct Slice: Sendable, Equatable, Identifiable {
        public var kind: ActivityKind
        public var minutes: Double
        public var evidence: Evidence
        public var id: String { kind.rawValue }
    }

    public let range: InsightRange
    public let tasks: TaskTally
    public let focusMinutes: Double
    public let studyMinutes: Double
    public let deepWorkMinutes: Double
    /// Meetings on the calendar that have already ended. Scheduled, not proof of attendance.
    public let scheduledMeetingMinutes: Double
    public let sessions: Int
    public let buckets: [Bucket]
    public let breakdown: [Slice]
    /// Work time ÷ (daily target × days), capped at 1. Nil until something has been tracked at least once.
    public let focusAchievement: Double?
    /// See `score(tasks:focus:)`. Nil when neither component has data.
    public let score: Double?

    public var workMinutes: Double { focusMinutes + studyMinutes + deepWorkMinutes }
    public var hasData: Bool { score != nil || workMinutes > 0 || scheduledMeetingMinutes > 0 }

    /// The combined score: the average of task completion and focus achievement, each weighted 50%. If only one is
    /// available it is used alone. It ignores meetings (scheduled, not measured) and anything LYRA can't see.
    public static func score(tasks: Double?, focus: Double?) -> Double? {
        switch (tasks, focus) {
        case let (t?, f?): 0.5 * t + 0.5 * f
        case let (t?, nil): t
        case let (nil, f?): f
        default: nil
        }
    }

    /// - Parameters:
    ///   - records: stored activity (measured or recorded).
    ///   - reminders: all reminders, including completed ones.
    ///   - events: calendar events overlapping the period.
    ///   - isTracking: true once the user has recorded or measured any activity at all (otherwise focus achievement
    ///     would show a meaningless 0% to someone who has never used the feature).
    public init(range: InsightRange, records: [ActivityRecord], reminders: [ReminderItem], events: [CalendarEvent],
                isTracking: Bool, targets: ProductivityTargets = .init(), now: Date, calendar: Calendar) {
        self.init(range: range, interval: range.interval(now: now, calendar: calendar), records: records, reminders: reminders,
                  events: events, isTracking: isTracking, targets: targets, now: now, calendar: calendar)
    }

    /// The same period immediately before, for "vs. previous 7 days". Nil if either period has no score.
    public static func previous(range: InsightRange, records: [ActivityRecord], reminders: [ReminderItem], events: [CalendarEvent],
                                isTracking: Bool, targets: ProductivityTargets = .init(), now: Date, calendar: Calendar) -> ProductivityReport {
        let prev = range.previousInterval(now: now, calendar: calendar)
        return ProductivityReport(range: range, interval: prev, records: records, reminders: reminders, events: events,
                                  isTracking: isTracking, targets: targets, now: prev.end, calendar: calendar)
    }

    init(range: InsightRange, interval: DateInterval, records: [ActivityRecord], reminders: [ReminderItem], events: [CalendarEvent],
         isTracking: Bool, targets: ProductivityTargets, now: Date, calendar: Calendar) {
        self.range = range
        let inRange = records.filter { $0.evidence != .scheduled && $0.start < interval.end && $0.end > interval.start }
        func minutes(_ k: ActivityKind) -> Double {
            inRange.filter { $0.kind == k }.reduce(0) { $0 + Self.overlap($1.start, $1.end, interval) / 60 }
        }
        focusMinutes = minutes(.focus); studyMinutes = minutes(.study); deepWorkMinutes = minutes(.deepWork)
        sessions = inRange.filter(\.kind.isWorkTime).count
        scheduledMeetingMinutes = events.filter { !$0.isAllDay && $0.end <= now }
            .reduce(0) { $0 + Self.overlap($1.start, $1.end, interval) / 60 }
        tasks = TaskTally.from(reminders, in: interval)

        let work = focusMinutes + studyMinutes + deepWorkMinutes
        let target = Double(targets.dailyWorkMinutes * range.days)
        focusAchievement = isTracking ? min(work / target, 1) : nil
        score = Self.score(tasks: tasks.rate, focus: focusAchievement)

        breakdown = [Slice(kind: .deepWork, minutes: deepWorkMinutes, evidence: .measured),
                     Slice(kind: .focus, minutes: focusMinutes, evidence: .measured),
                     Slice(kind: .study, minutes: studyMinutes, evidence: .measured),
                     Slice(kind: .meeting, minutes: scheduledMeetingMinutes, evidence: .scheduled)].filter { $0.minutes > 0 }
        buckets = Self.buckets(for: range, records: inRange, interval: interval, calendar: calendar)
    }

    /// Today: 3-hour blocks. 7D and 30D: days. 90D: weeks. 1Y: months (the first and last may be partial).
    static func buckets(for range: InsightRange, records: [ActivityRecord], interval: DateInterval, calendar: Calendar) -> [Bucket] {
        let (component, step): (Calendar.Component, Int) = switch range {
        case .today: (.hour, 3)
        case .week, .month: (.day, 1)
        case .quarter: (.day, 7)
        case .year: (.month, 1)
        }
        var result: [Bucket] = []
        var start = interval.start
        while start < interval.end {
            let end = min(calendar.date(byAdding: component, value: step, to: start)!, interval.end)
            let slot = DateInterval(start: start, end: end)
            let m = records.filter(\.kind.isWorkTime).reduce(0) { $0 + overlap($1.start, $1.end, slot) / 60 }
            result.append(Bucket(start: start, workMinutes: m))
            start = calendar.date(byAdding: component, value: step, to: start)!
        }
        return result
    }

    static func overlap(_ a: Date, _ b: Date, _ i: DateInterval) -> TimeInterval {
        max(0, min(b, i.end).timeIntervalSince(max(a, i.start)))
    }
}
