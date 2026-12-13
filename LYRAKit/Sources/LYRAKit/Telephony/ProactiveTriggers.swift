import CryptoKit
import Foundation

/// Which events may lead LYRA to phone the user. Each source is off until the user turns it on. Only these typed,
/// checked sources produce call reasons: model output never does, and event text (untrusted) is never read for
/// instructions; only times, priorities and completion matter.
public struct ProactiveTriggerOptions: Codable, Sendable, Equatable {
    public var appointments = false          // a timed calendar event is about to start
    public var appointmentLeadMinutes = 15
    public var urgentReminders = false       // a high-priority reminder (deadlines, university work) is due soon
    public var reminderLeadMinutes = 60
    public var scheduledCall = false         // a daily call at a time the user picked
    public var scheduledHour = 8, scheduledMinute = 0
    public init() {}
}

public enum ProactiveTriggerPlanner {
    /// How often the app may check. Between checks nothing runs.
    public static let checkInterval: TimeInterval = 300

    /// Call reasons that are due now. The proactive-call policy still decides whether any of them rings.
    /// Sample data never triggers a call.
    public static func reasons(events: [CalendarEvent], reminders: [ReminderItem], dataIsSample: Bool,
                               options: ProactiveTriggerOptions, now: Date, calendar: Calendar) -> [CallReason] {
        var out: [CallReason] = []
        if options.scheduledCall {
            var c = calendar.dateComponents([.year, .month, .day], from: now)
            c.hour = options.scheduledHour; c.minute = options.scheduledMinute
            if let at = calendar.date(from: c), now >= at, now.timeIntervalSince(at) < checkInterval * 2 {
                let day = calendar.dateComponents([.year, .month, .day], from: now)
                out.append(CallReason(kind: .scheduledConversation, urgency: .high,
                                      key: key("scheduled", "\(day.year!)-\(day.month!)-\(day.day!)")))
            }
        }
        guard !dataIsSample else { return out }
        if options.appointments {
            let lead = TimeInterval(options.appointmentLeadMinutes * 60)
            for e in events where !e.isAllDay && e.start > now && e.start.timeIntervalSince(now) <= lead {
                out.append(CallReason(kind: .appointment, urgency: .high,
                                      key: key("event", e.title, "\(e.start.timeIntervalSince1970)")))
            }
        }
        if options.urgentReminders {
            let lead = TimeInterval(options.reminderLeadMinutes * 60)
            for r in reminders where !r.isCompleted && r.priority == .high {
                guard let due = r.due, due > now, due.timeIntervalSince(now) <= lead else { continue }
                out.append(CallReason(kind: .deadline, urgency: .high,
                                      key: key("reminder", r.identifier ?? r.title, "\(due.timeIntervalSince1970)")))
            }
        }
        return out
    }

    /// An opaque key: the same item always gives the same key, and the key reveals nothing about it.
    public static func key(_ parts: String...) -> String {
        SHA256.hash(data: Data(parts.joined(separator: "|").utf8)).prefix(8).map { String(format: "%02x", $0) }.joined()
    }
}
