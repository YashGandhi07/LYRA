import Foundation

/// Home's "Today" list: the rest of today's timed events and today's open reminders, in time order. Built only from
/// what Calendar and Reminders returned; nothing is added.
public struct TimelineEntry: Sendable, Equatable {
    public enum Kind: Sendable, Equatable { case event, task }
    /// What the trailing symbol shows. Decided from the event's own location text only.
    public enum Place: Sendable, Equatable { case video, location, none }

    public var kind: Kind
    public var time: Date?
    public var title: String
    public var location: String?
    public var minutes: Int?
    public var place: Place
    public var reminderIndex: Int?          // into the ranked reminders, for ticking one off

    public static func place(for location: String?) -> Place {
        guard let l = location?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(), !l.isEmpty else { return .none }
        let video = ["zoom", "meet.google", "google meet", "teams", "webex", "facetime", "http://", "https://"]
        return video.contains(where: l.contains) ? .video : .location
    }

    /// Events that haven't ended (all-day events are left out, as in Today's Plan), then reminders due today or
    /// overdue, each in time order; undated reminders are left for the Reminders page.
    public static func build(events: [CalendarEvent], reminders: [ReminderItem], now: Date, calendar: Calendar, limit: Int = 6) -> [TimelineEntry] {
        let e = events.filter { !$0.isAllDay && $0.end > now }.sorted { $0.start < $1.start }.map {
            TimelineEntry(kind: .event, time: $0.start, title: $0.title, location: $0.location,
                          minutes: max(0, Int($0.end.timeIntervalSince($0.start) / 60)), place: place(for: $0.location), reminderIndex: nil)
        }
        let endOfDay = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now))!
        let t = reminders.enumerated().filter { !$0.element.isCompleted && ($0.element.due.map { $0 < endOfDay } ?? false) }
            .sorted { $0.element.due! < $1.element.due! }
            .map { TimelineEntry(kind: .task, time: $0.element.due, title: $0.element.title, location: nil, minutes: nil, place: .none, reminderIndex: $0.offset) }
        return Array((e + t).prefix(limit))
    }

    /// "Zoom · 30 min", "1 h", "Studio A · 1 h 30 min".
    public var detail: String? {
        var parts: [String] = []
        if let location, !location.trimmingCharacters(in: .whitespaces).isEmpty { parts.append(location) }
        if let minutes, minutes > 0 { parts.append(Self.duration(minutes)) }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    public static func duration(_ m: Int) -> String {
        switch (m / 60, m % 60) {
        case (0, let r): "\(r) min"
        case (let h, 0): "\(h) h"
        case (let h, let r): "\(h) h \(r) min"
        }
    }
}

/// How long a spoken text will take, from its word count. An estimate, and labelled as one where it is shown.
public enum SpokenLength {
    /// Words per minute at speed 1.0. A conventional figure for conversational speech, not a measurement of
    /// LYRA's voices.
    public static let wordsPerMinute = 150.0

    public static func seconds(_ text: String, speed: Double = 1) -> Int {
        let words = text.split(whereSeparator: { $0.isWhitespace }).count
        guard words > 0 else { return 0 }
        return Int((Double(words) / (wordsPerMinute * max(speed, 0.1)) * 60).rounded())
    }

    /// "about 45 s", "about 2 min", rounded to what an estimate can honestly claim.
    public static func label(seconds s: Int) -> String {
        if s < 60 { return "about \(max(5, (s + 2) / 5 * 5)) s" }
        let m = (Double(s) / 60).rounded()
        return "about \(Int(m)) min"
    }
}
