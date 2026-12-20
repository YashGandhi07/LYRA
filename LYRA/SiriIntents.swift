import AppIntents
import EventKit
import LYRAKit

// Hands-free Siri: each intent runs in the background (the app doesn't open) and Siri speaks the answer.
// Anything that reads personal data (calendar, reminders, briefing, food and activity, open questions) needs the
// iPhone unlocked: Siri asks for Face ID when it's locked. Adding a reminder is allowed from the Lock Screen,
// after Siri's own confirmation. Everything is answered on the device.

enum PlanDay: String, AppEnum {
    case today, tomorrow
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Day"
    static let caseDisplayRepresentations: [PlanDay: DisplayRepresentation] = [.today: "today", .tomorrow: "tomorrow"]
}

/// "Ask LYRA what I have planned tomorrow."
struct PlannedIntent: AppIntent {
    static let title: LocalizedStringResource = "What I Have Planned"
    static let description = IntentDescription("Reads your calendar and reminders for today or tomorrow.")
    static let openAppWhenRun = false
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    @Parameter(title: "Day", default: .today) var day: PlanDay

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let cal = Calendar.current
        let start = cal.date(byAdding: .day, value: day == .tomorrow ? 1 : 0, to: cal.startOfDay(for: Date()))!
        let range = DateInterval(start: start, duration: 86_400)
        let source = await PersonalSources.choose(using: SystemPermissions(), now: Date())
        if source.isSimulated {
            return .result(dialog: "I can't see your calendar yet. Allow Calendar and Reminders for LYRA in Settings, then ask again.")
        }
        let events = try await source.events(in: range).sorted { $0.start < $1.start }
        let due = try await source.reminders().filter { !$0.isCompleted && $0.due.map(range.contains) == true }
        return .result(dialog: "\(SiriSpeech.plan(day: day == .tomorrow ? "tomorrow" : "today", events: events, reminders: due))")
    }
}

/// "Get my LYRA briefing" — spoken, without opening the app.
struct SpokenBriefingIntent: AppIntent {
    static let title: LocalizedStringResource = "LYRA Briefing"
    static let description = IntentDescription("Speaks your briefing: schedule, priorities and focus time.")
    static let openAppWhenRun = false
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let source = await PersonalSources.choose(using: SystemPermissions(), now: Date())
        if source.isSimulated {
            return .result(dialog: "Your briefing needs Calendar and Reminders. Allow them for LYRA in Settings, then ask again.")
        }
        let kind: Briefing.Kind = AppClock.hour() >= 17 ? .evening : .morning
        let b = try await BriefingBuilder.build(kind, source: source, now: Date(), calendar: .current)
        return .result(dialog: "\(b.lines.joined(separator: " "))")
    }
}

/// "How am I doing on food in LYRA" — what's been logged today, and steps from Apple Health. Only real values.
struct NutritionTodayIntent: AppIntent {
    static let title: LocalizedStringResource = "Today's Food and Activity"
    static let description = IntentDescription("Calories and protein you've logged today, and steps from Apple Health.")
    static let openAppWhenRun = false
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let day = await NutritionStore.shared.today()
        await HealthKitService.shared.refreshIfStale()
        let steps = await HealthKitService.shared.today.steps
        return .result(dialog: "\(SiriSpeech.nutrition(day: day, steps: steps))")
    }
}

/// "Remind me with LYRA" — Siri asks what, confirms, then saves it to Reminders.
struct AddReminderIntent: AppIntent {
    static let title: LocalizedStringResource = "Add a Reminder with LYRA"
    static let description = IntentDescription("Adds a reminder to your default list in Reminders, after you confirm.")
    static let openAppWhenRun = false
    static let authenticationPolicy: IntentAuthenticationPolicy = .alwaysAllowed

    @Parameter(title: "Reminder", requestValueDialog: "What should I remind you about?") var title: String

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let text = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, text.count <= 200 else { return .result(dialog: "I didn't catch that reminder.") }
        guard EKEventStore.authorizationStatus(for: .reminder) == .fullAccess else {
            return .result(dialog: "LYRA needs Reminders access first. Open LYRA, then You, then Security and privacy.")
        }
        try await requestConfirmation(actionName: .add, dialog: "Add “\(text)” to your reminders?")
        let store = EKEventStore()
        let r = EKReminder(eventStore: store)
        r.title = text
        r.calendar = store.defaultCalendarForNewReminders()
        do { try store.save(r, commit: true) } catch { return .result(dialog: "The reminder couldn't be saved. Nothing was changed.") }
        return .result(dialog: "Added “\(text)” to your reminders.")
    }
}

/// Spoken wording, kept short for Siri.
enum SiriSpeech {
    static func plan(day: String, events: [CalendarEvent], reminders: [ReminderItem]) -> String {
        let time = Date.FormatStyle(date: .omitted, time: .shortened)
        var parts: [String] = []
        if events.isEmpty { parts.append("Nothing is on your calendar \(day).") }
        else {
            let list = events.prefix(5).map { $0.isAllDay ? "\($0.title), all day" : "\($0.title) at \($0.start.formatted(time))" }
            parts.append("You have \(events.count) event\(events.count == 1 ? "" : "s") \(day): " + list.joined(separator: "; ") + (events.count > 5 ? ", and more." : "."))
        }
        if !reminders.isEmpty {
            parts.append("\(reminders.count) reminder\(reminders.count == 1 ? " is" : "s are") due: " + reminders.prefix(3).map(\.title).joined(separator: ", ") + ".")
        }
        return parts.joined(separator: " ")
    }

    static func nutrition(day: NutritionDay?, steps: Double?) -> String {
        var parts: [String] = []
        if let d = day, d.mealCount > 0, let kcal = d.totals.amounts[.energy] {
            let protein = d.totals.amounts[.protein].map { ", \(Int($0.rounded())) grams of protein" } ?? ""
            parts.append("You've logged \(Int(kcal.rounded())) calories\(protein) across \(d.mealCount) meal\(d.mealCount == 1 ? "" : "s") today" + (d.hasEstimates ? ", some of it estimated." : "."))
        } else {
            parts.append("You haven't logged any food today.")
        }
        if let s = steps { parts.append("Apple Health shows \(Int(s).formatted()) steps.") }
        else { parts.append("I don't have steps from Apple Health.") }
        return parts.joined(separator: " ")
    }
}
