import Foundation
import LYRAKit
import Observation
import UserNotifications

/// The Automations screen's state. Each automation uses only public Apple APIs: a repeating local notification,
/// Sentinel's alert setting, or a one-off notification at the end of a focus session. Nothing runs in the
/// background, listens, or calls the model. Only on/off, times and custom routine titles are stored (this device).
/// A finished focus or study session is saved to Insights as measured time.
@MainActor @Observable
final class AutomationsModel {
    static let shared = AutomationsModel()
    private let d = UserDefaults.standard
    private let activity: ActivityStore

    private(set) var enabled: [Automation: Bool] = [:]
    private(set) var times: [Automation: Date] = [:]
    var focusMinutes: Int { didSet { d.set(Automation.focusMinutes(focusMinutes), forKey: "automation.focusMinutes") } }
    private(set) var focusStart: Date?
    private(set) var focusEnds: Date?
    private(set) var focusKind: ActivityKind = .focus
    private(set) var notes: [Automation: String] = [:]
    private(set) var custom: [CustomRoutine] = []
    private(set) var customNote: String?

    init(activity: ActivityStore = .shared) {
        self.activity = activity
        focusMinutes = Automation.focusMinutes(d.object(forKey: "automation.focusMinutes") as? Int ?? 25)
        focusKind = ActivityKind(rawValue: d.string(forKey: "automation.focusKind") ?? "") ?? .focus
        focusStart = d.object(forKey: "automation.focusStart") as? Date
        focusEnds = d.object(forKey: "automation.focusEnds") as? Date
        for a in Automation.allCases {
            enabled[a] = d.object(forKey: Self.key(a)) as? Bool ?? a.enabledByDefault
            if case .dailyReminder(let h, let m) = a.mechanism {
                let hour = d.object(forKey: "\(Self.key(a)).hour") as? Int ?? h
                let minute = d.object(forKey: "\(Self.key(a)).minute") as? Int ?? m
                times[a] = Calendar.current.date(bySettingHour: hour, minute: minute, second: 0, of: Date()) ?? Date()
            }
        }
        if let data = d.data(forKey: "automation.custom"), let list = try? JSONDecoder().decode([CustomRoutine].self, from: data) {
            custom = list
        }
        // An automation that no longer exists must not keep notifying.
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: Automation.retiredNotificationIDs)
        finishElapsedSession()
    }

    nonisolated static func key(_ a: Automation) -> String { "automation.\(a.rawValue).on" }

    /// Read by the Sentinel Shortcuts action (any thread): job alerts are on unless the user turned them off.
    nonisolated static var jobAlertsOn: Bool {
        UserDefaults.standard.object(forKey: key(.jobAlerts)) as? Bool ?? true
    }

    func isOn(_ a: Automation) -> Bool {
        if a == .focusSession { return isFocusing }
        return enabled[a] ?? a.enabledByDefault
    }

    var isFocusing: Bool { focusEnds.map { $0 > Date() } ?? false }

    func set(_ a: Automation, on: Bool) async {
        notes[a] = nil
        switch a.mechanism {
        case .sentinelSetting:
            store(a, on)
        case .dailyReminder:
            if on {
                guard await notificationsAllowed(for: a) else { store(a, false); return }
                store(a, await schedule(id: a.notificationID, content: Self.content(a), at: times[a] ?? Date()))
            } else {
                UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [a.notificationID])
                store(a, false)
            }
        case .timedSession:
            if on { await startSession(.focus) } else { stopSession() }
        }
    }

    func setTime(_ a: Automation, _ date: Date) async {
        times[a] = date
        let c = Calendar.current.dateComponents([.hour, .minute], from: date)
        d.set(c.hour, forKey: "\(Self.key(a)).hour"); d.set(c.minute, forKey: "\(Self.key(a)).minute")
        if isOn(a) { _ = await schedule(id: a.notificationID, content: Self.content(a), at: date) }   // same id replaces it
    }

    // MARK: Focus and study sessions

    /// Starts a timed session. When it ends (or is stopped after at least a minute) it is saved to Insights.
    func startSession(_ kind: ActivityKind) async {
        if isFocusing { stopSession() }
        let minutes = Automation.focusMinutes(focusMinutes)
        let start = Date(), end = start.addingTimeInterval(Double(minutes) * 60)
        focusStart = start; focusEnds = end; focusKind = kind
        d.set(start, forKey: "automation.focusStart"); d.set(end, forKey: "automation.focusEnds"); d.set(kind.rawValue, forKey: "automation.focusKind")
        if await notificationsAllowed(for: .focusSession, quiet: true) {
            let content = Self.content(.focusSession)
            if kind == .study { content.title = "Study session finished" }
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: Double(minutes) * 60, repeats: false)
            try? await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: Automation.focusSession.notificationID,
                                                                                   content: content, trigger: trigger))
        } else {
            notes[.focusSession] = "Notifications are off, so LYRA can't tell you when it ends. The timer still runs here."
        }
    }

    /// Stops the session now and saves the time spent so far (sessions under a minute aren't saved).
    func stopSession() {
        if let start = focusStart {
            let end = min(Date(), focusEnds ?? Date())
            if end.timeIntervalSince(start) >= 60 { record(start: start, end: end) }
        }
        clearSession()
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [Automation.focusSession.notificationID])
    }

    /// Called on launch and when the app returns to the foreground: a session that ran to its end is saved.
    func finishElapsedSession() {
        guard let start = focusStart, let end = focusEnds, end <= Date() else { return }
        record(start: start, end: end)
        clearSession()
    }

    private func record(start: Date, end: Date) {
        let title = focusKind == .study ? "Study session" : "Focus session"
        do { try activity.add(ActivityRecord(kind: focusKind, evidence: .measured, title: title, start: start, end: end)) }
        catch { notes[.focusSession] = "The session couldn't be saved to Insights." }
    }

    private func clearSession() {
        focusStart = nil; focusEnds = nil
        for k in ["automation.focusStart", "automation.focusEnds"] { d.removeObject(forKey: k) }
    }

    // MARK: Custom routines

    func addCustom(title: String, time: Date) async {
        customNote = nil
        let c = Calendar.current.dateComponents([.hour, .minute], from: time)
        let r = CustomRoutine(title: title, hour: c.hour ?? 8, minute: c.minute ?? 0)
        guard r.isValid else { customNote = "Give the routine a name."; return }
        guard custom.count < CustomRoutine.maxCount else { customNote = "You can have up to \(CustomRoutine.maxCount) routines."; return }
        guard await notificationsAllowed(for: nil) else { return }
        guard await schedule(id: r.notificationID, content: Self.content(r), at: time) else { return }
        custom.append(r)
        saveCustom()
    }

    func setCustom(_ id: UUID, on: Bool) async {
        guard let i = custom.firstIndex(where: { $0.id == id }) else { return }
        customNote = nil
        if on {
            guard await notificationsAllowed(for: nil) else { return }
            let time = Calendar.current.date(bySettingHour: custom[i].hour, minute: custom[i].minute, second: 0, of: Date()) ?? Date()
            guard await schedule(id: custom[i].notificationID, content: Self.content(custom[i]), at: time) else { return }
        } else {
            UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [custom[i].notificationID])
        }
        custom[i].isOn = on
        saveCustom()
    }

    func deleteCustom(_ id: UUID) {
        guard let r = custom.first(where: { $0.id == id }) else { return }
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [r.notificationID])
        custom.removeAll { $0.id == id }
        saveCustom()
    }

    private func saveCustom() { d.set(try? JSONEncoder().encode(custom), forKey: "automation.custom") }

    // MARK: Private

    private func store(_ a: Automation, _ on: Bool) {
        enabled[a] = on
        d.set(on, forKey: Self.key(a))
    }

    private func schedule(id: String, content: UNNotificationContent, at time: Date) async -> Bool {
        let c = Calendar.current.dateComponents([.hour, .minute], from: time)
        let trigger = UNCalendarNotificationTrigger(dateMatching: Automation.dailyComponents(hour: c.hour ?? 7, minute: c.minute ?? 0),
                                                    repeats: true)
        do {
            try await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
            return true
        } catch {
            customNote = "I couldn't schedule it. Nothing was changed."
            return false
        }
    }

    /// Asks for notification permission only because the user just turned something on.
    private func notificationsAllowed(for a: Automation?, quiet: Bool = false) async -> Bool {
        let center = UNUserNotificationCenter.current()
        let off = "Notifications are off for LYRA. Turn them on in the Settings app → LYRA → Notifications."
        switch await SystemPermissions().state(of: .notifications) {
        case .granted: return true
        case .notDetermined:
            let ok = (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
            if !ok, !quiet { if let a { notes[a] = off } else { customNote = off } }
            return ok
        default:
            if !quiet { if let a { notes[a] = off } else { customNote = off } }
            return false
        }
    }

    private static func content(_ a: Automation) -> UNMutableNotificationContent {
        let c = UNMutableNotificationContent()
        c.title = a.notificationTitle
        c.body = a.notificationBody
        c.sound = .default
        return c
    }

    private static func content(_ r: CustomRoutine) -> UNMutableNotificationContent {
        let c = UNMutableNotificationContent()
        c.title = r.title
        c.body = "Your LYRA routine."
        c.sound = .default
        return c
    }
}
