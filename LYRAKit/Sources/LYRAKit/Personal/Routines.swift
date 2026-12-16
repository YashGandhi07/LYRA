import Foundation

// Pure rules behind the redesigned Home and Automations screens: what time of day it is, and what each automation
// does. No system calls here; the app schedules the notifications these describe.

/// The part of the day. It picks the Home sky (sunrise, daylight, sunset, night) and the greeting.
public enum DayPhase: String, Sendable, CaseIterable {
    case dawn, day, dusk, night

    /// 05:00–09:59 dawn, 10:00–16:59 day, 17:00–20:59 dusk, otherwise night.
    public static func at(hour: Int) -> DayPhase {
        switch hour {
        case 5..<10: .dawn
        case 10..<17: .day
        case 17..<21: .dusk
        default: .night
        }
    }

    public static func current(_ date: Date = Date(), calendar: Calendar = .current) -> DayPhase {
        at(hour: calendar.component(.hour, from: date))
    }

    /// "Good morning" before noon (from 04:00), "Good afternoon" until 17:00, then "Good evening".
    public static func greeting(hour: Int, name: String = "") -> String {
        let part = switch hour {
        case 4..<12: "Good morning"
        case 12..<17: "Good afternoon"
        default: "Good evening"
        }
        let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return n.isEmpty ? part : "\(part), \(n)"
    }

    public var subtitle: String {
        switch self {
        case .dawn: "A fresh day. Here’s what’s ahead."
        case .day: "Here’s where your day stands."
        case .dusk: "Here’s how your day is wrapping up."
        case .night: "A quiet look at what’s next."
        }
    }
}

/// One of the routines on the Automations screen. Each is something LYRA can really do with Apple's public APIs:
/// a repeating local notification, Sentinel's alerts, or a timed focus session. None of them runs in the
/// background, listens, or uses the model on its own.
public enum Automation: String, Sendable, CaseIterable, Identifiable {
    case morningBriefing, smartReminders, focusSession, jobAlerts, followUps, studyRoutine, planTomorrow
    case mealLogging, hydration, activitySummary

    /// How the automation works, so the screen offers the right control.
    public enum Mechanism: Sendable, Equatable {
        case dailyReminder(defaultHour: Int, defaultMinute: Int)
        case sentinelSetting
        case timedSession(defaultMinutes: Int)
    }

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .morningBriefing: "Morning Briefing"
        case .smartReminders: "Smart Reminders"
        case .focusSession: "Focus Mode"
        case .jobAlerts: "Job Alerts"
        case .followUps: "Follow-ups"
        case .studyRoutine: "Study Routine"
        case .planTomorrow: "Plan Tomorrow"
        case .mealLogging: "Meal Logging"
        case .hydration: "Hydration"
        case .activitySummary: "Activity Summary"
        }
    }

    public var subtitle: String {
        switch self {
        case .morningBriefing: "Daily summary, schedule and plan"
        case .smartReminders: "A daily look at what's due"
        case .focusSession: "A timed session, recorded in Insights"
        case .jobAlerts: "Important career messages from Sentinel"
        case .followUps: "Nudge on overdue tasks"
        case .studyRoutine: "A daily nudge to start studying"
        case .planTomorrow: "An evening prompt to plan the next day"
        case .mealLogging: "A gentle daily prompt to log your meals"
        case .hydration: "A daily nudge to drink water"
        case .activitySummary: "An evening look at your day's activity"
        }
    }

    public var mechanism: Mechanism {
        switch self {
        case .morningBriefing: .dailyReminder(defaultHour: 7, defaultMinute: 30)
        case .smartReminders: .dailyReminder(defaultHour: 9, defaultMinute: 0)
        case .followUps: .dailyReminder(defaultHour: 16, defaultMinute: 0)
        case .studyRoutine: .dailyReminder(defaultHour: 19, defaultMinute: 30)
        case .planTomorrow: .dailyReminder(defaultHour: 21, defaultMinute: 0)
        case .mealLogging: .dailyReminder(defaultHour: 20, defaultMinute: 0)
        case .hydration: .dailyReminder(defaultHour: 11, defaultMinute: 0)
        case .activitySummary: .dailyReminder(defaultHour: 20, defaultMinute: 30)
        case .jobAlerts: .sentinelSetting
        case .focusSession: .timedSession(defaultMinutes: 25)
        }
    }

    /// Job alerts are on by default (they were before automations existed); every reminder starts off.
    public var enabledByDefault: Bool { self == .jobAlerts }

    /// The pending-notification identifier; one per automation, so turning it on twice never duplicates it.
    public var notificationID: String { "automation.\(rawValue)" }

    /// Identifiers of automations that no longer exist, so their pending notifications can be removed.
    public static let retiredNotificationIDs = ["automation.interviewPrep"]

    /// Notification wording. Plain reminders: never phrased as a call, an alarm or an emergency.
    public var notificationTitle: String {
        switch self {
        case .morningBriefing: "Your LYRA briefing is ready"
        case .smartReminders: "Today's reminders"
        case .followUps: "Anything to follow up on?"
        case .studyRoutine: "Time to study"
        case .planTomorrow: "Plan tomorrow"
        case .mealLogging: "Log today's meals"
        case .hydration: "Water break"
        case .activitySummary: "Your day in review"
        case .focusSession: "Focus session finished"
        case .jobAlerts: "Career update"
        }
    }

    public var notificationBody: String {
        switch self {
        case .morningBriefing: "Open LYRA to hear today's schedule and top priorities."
        case .smartReminders: "Open LYRA to see what's due today and what's overdue."
        case .followUps: "Open LYRA to review overdue tasks and decide what to do next."
        case .studyRoutine: "Your study time is starting. Open LYRA to start a study session."
        case .planTomorrow: "Take two minutes to look at tomorrow's schedule in LYRA."
        case .focusSession: "Nice work. Open LYRA to see it in Insights."
        case .jobAlerts: "Sentinel found something that may matter."
        // Health reminders never show numbers: notifications appear on the lock screen.
        case .mealLogging: "If you'd like to keep track, open LYRA to add what you ate today."
        case .hydration: "A reminder to have some water."
        case .activitySummary: "Open LYRA to see today's meals and activity."
        }
    }

    /// Daily trigger components (hour and minute only, so it repeats every day). Out-of-range values are clamped.
    public static func dailyComponents(hour: Int, minute: Int) -> DateComponents {
        DateComponents(hour: min(max(hour, 0), 23), minute: min(max(minute, 0), 59))
    }

    /// Focus sessions last 5 to 120 minutes.
    public static func focusMinutes(_ m: Int) -> Int { min(max(m, 5), 120) }
}

/// A daily reminder the user creates ("Water the plants", 08:00). Stored by the app; scheduled as a local notification.
public struct CustomRoutine: Codable, Sendable, Equatable, Identifiable {
    public static let maxCount = 10
    public var id: UUID
    public var title: String
    public var hour: Int
    public var minute: Int
    public var isOn: Bool

    public init(id: UUID = UUID(), title: String, hour: Int, minute: Int, isOn: Bool = true) {
        self.id = id
        self.title = UserName.normalized(title, limit: 60)
        self.hour = min(max(hour, 0), 23); self.minute = min(max(minute, 0), 59); self.isOn = isOn
    }

    public var isValid: Bool { !title.isEmpty }
    public var notificationID: String { "routine.custom.\(id.uuidString)" }
}
