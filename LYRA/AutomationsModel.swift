import Foundation
import LYRAKit
import Observation
import UserNotifications

/// The Automations screen's state. Each automation uses only public Apple APIs: a repeating local notification,
/// Sentinel's alert setting, or a one-off notification at the end of a focus session. Nothing runs in the
/// background, listens, or calls the model. Only on/off and times are stored (UserDefaults, this device).
@MainActor @Observable
final class AutomationsModel {
    static let shared = AutomationsModel()
    private let d = UserDefaults.standard

    private(set) var enabled: [Automation: Bool] = [:]
    private(set) var times: [Automation: Date] = [:]
    var focusMinutes: Int { didSet { d.set(Automation.focusMinutes(focusMinutes), forKey: "automation.focusMinutes") } }
    private(set) var focusEnds: Date?
    private(set) var notes: [Automation: String] = [:]

    init() {
        focusMinutes = Automation.focusMinutes(d.object(forKey: "automation.focusMinutes") as? Int ?? 25)
        if let end = d.object(forKey: "automation.focusEnds") as? Date, end > Date() { focusEnds = end }
        for a in Automation.allCases {
            enabled[a] = d.object(forKey: Self.key(a)) as? Bool ?? a.enabledByDefault
            if case .dailyReminder(let h, let m) = a.mechanism {
                let hour = d.object(forKey: "\(Self.key(a)).hour") as? Int ?? h
                let minute = d.object(forKey: "\(Self.key(a)).minute") as? Int ?? m
                times[a] = Calendar.current.date(bySettingHour: hour, minute: minute, second: 0, of: Date()) ?? Date()
            }
        }
    }

    nonisolated static func key(_ a: Automation) -> String { "automation.\(a.rawValue).on" }

    /// Read by the Sentinel Shortcuts action (any thread): job alerts are on unless the user turned them off.
    nonisolated static var jobAlertsOn: Bool {
        UserDefaults.standard.object(forKey: key(.jobAlerts)) as? Bool ?? true
    }

    func isOn(_ a: Automation) -> Bool {
        if a == .focusSession { return focusEnds.map { $0 > Date() } ?? false }
        return enabled[a] ?? a.enabledByDefault
    }

    func set(_ a: Automation, on: Bool) async {
        notes[a] = nil
        switch a.mechanism {
        case .sentinelSetting:
            store(a, on)
        case .dailyReminder:
            if on {
                guard await notificationsAllowed(for: a) else { store(a, false); return }
                if await schedule(a) { store(a, true) } else { store(a, false) }
            } else {
                UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [a.notificationID])
                store(a, false)
            }
        case .timedSession:
            if on { await startFocus() } else { stopFocus() }
        }
    }

    func setTime(_ a: Automation, _ date: Date) async {
        times[a] = date
        let c = Calendar.current.dateComponents([.hour, .minute], from: date)
        d.set(c.hour, forKey: "\(Self.key(a)).hour"); d.set(c.minute, forKey: "\(Self.key(a)).minute")
        if isOn(a) { _ = await schedule(a) }          // replaces the pending request (same identifier)
    }

    // MARK: Focus session

    func startFocus() async {
        let minutes = Automation.focusMinutes(focusMinutes)
        let end = Date().addingTimeInterval(Double(minutes) * 60)
        focusEnds = end
        d.set(end, forKey: "automation.focusEnds")
        if await notificationsAllowed(for: .focusSession, quiet: true) {
            let content = Self.content(.focusSession)
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: Double(minutes) * 60, repeats: false)
            try? await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: Automation.focusSession.notificationID,
                                                                                   content: content, trigger: trigger))
        } else {
            notes[.focusSession] = "Notifications are off, so LYRA can't tell you when it ends. The timer still runs here."
        }
    }

    func stopFocus() {
        focusEnds = nil
        d.removeObject(forKey: "automation.focusEnds")
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [Automation.focusSession.notificationID])
    }

    // MARK: Private

    private func store(_ a: Automation, _ on: Bool) {
        enabled[a] = on
        d.set(on, forKey: Self.key(a))
    }

    private func schedule(_ a: Automation) async -> Bool {
        let c = Calendar.current.dateComponents([.hour, .minute], from: times[a] ?? Date())
        let trigger = UNCalendarNotificationTrigger(dateMatching: Automation.dailyComponents(hour: c.hour ?? 7, minute: c.minute ?? 0),
                                                    repeats: true)
        do {
            try await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: a.notificationID, content: Self.content(a),
                                                                                  trigger: trigger))
            return true
        } catch {
            notes[a] = "I couldn't schedule it. Nothing was changed."
            return false
        }
    }

    /// Asks for notification permission only because the user just turned an automation on.
    private func notificationsAllowed(for a: Automation, quiet: Bool = false) async -> Bool {
        let center = UNUserNotificationCenter.current()
        switch await SystemPermissions().state(of: .notifications) {
        case .granted: return true
        case .notDetermined:
            let ok = (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
            if !ok, !quiet { notes[a] = "Notifications are off for LYRA, so this can't remind you." }
            return ok
        default:
            if !quiet { notes[a] = "Notifications are off for LYRA. Turn them on in the Settings app → LYRA → Notifications." }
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
}
