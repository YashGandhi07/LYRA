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
/// a repeating local notification, Sentinel's job alerts, or a timed focus session. None of them runs in the
/// background, listens, or uses the model on its own.
public enum Automation: String, Sendable, CaseIterable, Identifiable {
    case morningBriefing, jobAlerts, interviewPrep, studyRoutine, focusSession

    public enum Group: String, Sendable, CaseIterable { case work = "Work", study = "Study", personal = "Personal" }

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
        case .jobAlerts: "Job Opportunity Alerts"
        case .interviewPrep: "Interview Preparation"
        case .studyRoutine: "Study Routine"
        case .focusSession: "Focus Session"
        }
    }

    public var subtitle: String {
        switch self {
        case .morningBriefing: "A daily reminder with your schedule and priorities"
        case .jobAlerts: "Notify me when Sentinel finds important career news"
        case .interviewPrep: "A daily reminder to practise an answer with LYRA"
        case .studyRoutine: "A daily reminder to start studying"
        case .focusSession: "A timed session with a gentle notice at the end"
        }
    }

    public var group: Group {
        switch self {
        case .jobAlerts, .interviewPrep: .work
        case .studyRoutine, .focusSession: .study
        case .morningBriefing: .personal
        }
    }

    public var mechanism: Mechanism {
        switch self {
        case .morningBriefing: .dailyReminder(defaultHour: 7, defaultMinute: 30)
        case .interviewPrep: .dailyReminder(defaultHour: 18, defaultMinute: 0)
        case .studyRoutine: .dailyReminder(defaultHour: 19, defaultMinute: 30)
        case .jobAlerts: .sentinelSetting
        case .focusSession: .timedSession(defaultMinutes: 25)
        }
    }

    /// Job alerts are on by default (they were before automations existed); every reminder starts off.
    public var enabledByDefault: Bool { self == .jobAlerts }

    /// The pending-notification identifier; one per automation, so turning it on twice never duplicates it.
    public var notificationID: String { "automation.\(rawValue)" }

    /// Notification wording. Plain reminders: never phrased as a call, an alarm or an emergency.
    public var notificationTitle: String {
        switch self {
        case .morningBriefing: "Your LYRA briefing is ready"
        case .interviewPrep: "Interview practice"
        case .studyRoutine: "Time to study"
        case .focusSession: "Focus session finished"
        case .jobAlerts: "Career update"
        }
    }

    public var notificationBody: String {
        switch self {
        case .morningBriefing: "Open LYRA to hear today’s schedule and top priorities."
        case .interviewPrep: "Open LYRA and practise one interview answer out loud."
        case .studyRoutine: "Your study time is starting. Open LYRA if you’d like a focus session."
        case .focusSession: "Nice work. Take a short break before the next one."
        case .jobAlerts: "Sentinel found something that may matter."
        }
    }

    public static func filtered(_ group: Group?) -> [Automation] {
        allCases.filter { group == nil || $0.group == group }
    }

    /// Daily trigger components (hour and minute only, so it repeats every day). Out-of-range values are clamped.
    public static func dailyComponents(hour: Int, minute: Int) -> DateComponents {
        DateComponents(hour: min(max(hour, 0), 23), minute: min(max(minute, 0), 59))
    }

    /// Focus sessions last 5 to 120 minutes.
    public static func focusMinutes(_ m: Int) -> Int { min(max(m, 5), 120) }
}
