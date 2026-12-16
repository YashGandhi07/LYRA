import Foundation
import LYRAKit
import SwiftUI
import UserNotifications
#if os(macOS)
import AppKit
#else
import UIKit
#endif

// System health: recoverable errors LYRA hit, and the real status of each part. Nothing here runs in the
// background: the Health screen reads states when it opens. No personal information is recorded.

/// Recent recoverable problems (the last 20), kept on this device so they survive a restart. Each entry is a short
/// fixed sentence chosen in code: no names, numbers, addresses, message text or credentials.
final class HealthLog: @unchecked Sendable {
    static let shared = HealthLog()
    struct Entry: Codable, Equatable, Identifiable { var id = UUID(); var date: Date; var area: String; var message: String }

    private let lock = NSLock()
    private let key = "health.recent"
    private var cached: [Entry]?

    var entries: [Entry] {
        lock.withLock {
            if cached == nil {
                cached = UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode([Entry].self, from: $0) } ?? []
            }
            return cached ?? []
        }
    }

    func record(_ area: String, _ message: String) {
        var list = entries
        // The same problem repeating quickly is one entry with a fresh time, not 20 copies.
        if let last = list.last, last.area == area, last.message == message, Date().timeIntervalSince(last.date) < 600 {
            list[list.count - 1].date = Date()
        } else {
            list.append(Entry(date: Date(), area: area, message: message))
        }
        if list.count > 20 { list.removeFirst(list.count - 20) }
        lock.withLock { cached = list }
        UserDefaults.standard.set(try? JSONEncoder().encode(list), forKey: key)
    }

    func clear() {
        lock.withLock { cached = [] }
        UserDefaults.standard.removeObject(forKey: key)
    }
}

/// Reads JSON settings from UserDefaults without silently losing them. If stored data can't be decoded (damaged,
/// or written by a newer version of LYRA), the raw bytes are kept under a backup key, the problem is logged, and the
/// caller's default is used. The original is never deleted by reading.
enum SafeDefaults {
    static func load<T: Decodable>(_ type: T.Type, _ key: String, area: String) -> T? {
        let d = UserDefaults.standard
        switch SafeStore.load(T.self, key: key, read: { d.data(forKey: $0) }, write: { d.set($0, forKey: $1) }) {
        case .missing: return nil
        case .loaded(let v): return v
        case .damaged:
            HealthLog.shared.record(area, "Saved settings couldn't be read, so defaults are in use. A copy was kept.")
            return nil
        }
    }

    /// Keys whose damaged copies are being kept.
    static var unreadableKeys: [String] {
        UserDefaults.standard.dictionaryRepresentation().keys.filter { $0.hasSuffix(".unreadable") }.sorted()
    }
}

/// Settings → System Health.
struct HealthView: View {
    let talk: TalkModel
    @State private var permissions: [(PermissionKind, PermissionState)] = []
    @State private var pendingAlerts: Int?
    @State private var entries: [HealthLog.Entry] = HealthLog.shared.entries
    private var weather: WeatherService { WeatherService.shared }
    private var activity: ActivityStore { ActivityStore.shared }

    var body: some View {
        Form {
            Section("Intelligence and voice") {
                row("Apple Intelligence model", talk.availabilityMessage == nil ? "Available" : "Unavailable",
                    ok: talk.availabilityMessage == nil, detail: talk.availabilityMessage)
                let voice = AppSettings.shared.resolvedVoice()
                row("Voice", voice.identifier == nil ? "System default" : "Apple voice", ok: true, detail: voice.note)
                row("Natural voice (Nicole)", !NicoleEngine.isInstalled ? "Not in this build" : (NicoleEngine.isEnabled ? "On" : "Off"), ok: true,
                    detail: NicoleEngine.isInstalled ? "Used when she can say a whole reply; otherwise Apple's voice says all of it." : "Apple's voice is used.")
            }
            Section("Calls and telephone") {
                #if os(macOS)
                telephoneRow
                #else
                row("Mac for LYRA calls", LYRACallClient.shared.isPaired ? "Paired" : "Not paired", ok: true,
                    detail: "Reachable only on the same Wi-Fi while the Mac is awake with LYRA open.")
                row("LYRA's phone number", "Runs on the Mac", ok: true, detail: "See Settings → Calls on your Mac.")
                #endif
            }
            Section("Permissions") {
                ForEach(permissions, id: \.0) { kind, state in
                    row(kind.label, state.label, ok: state != .denied && state != .restricted, detail: state == .granted ? nil : kind.purpose)
                }
                if permissions.contains(where: { $0.1 == .denied }) { Button("Open System Settings") { openSettings() } }
            }
            Section("Data and services") {
                row("Weather", weatherStatus.0, ok: weatherStatus.1, detail: weatherStatus.2)
                row("Scheduled alerts", pendingAlerts.map { "\($0) pending" } ?? "Checking…", ok: true,
                    detail: "Automations use fixed identifiers, so a restart replaces them instead of adding copies.")
                row("Activity history", activity.lastError == nil ? "Readable" : "Recovered", ok: activity.lastError == nil, detail: activity.lastError)
                let damaged = SafeDefaults.unreadableKeys
                row("Saved settings", damaged.isEmpty ? "Readable" : "\(damaged.count) damaged copy kept", ok: damaged.isEmpty,
                    detail: damaged.isEmpty ? nil : "Defaults are in use for those settings; the damaged data was kept, not deleted.")
                row("Sync", "Not used", ok: true, detail: "LYRA keeps your data on this device. Nothing is synced or uploaded.")
                signingRow
            }
            Section {
                if entries.isEmpty { Text("No problems recorded.").foregroundStyle(.secondary) }
                ForEach(entries.reversed()) { e in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(e.message).font(.callout)
                        Text("\(e.area) · \(e.date.formatted(date: .abbreviated, time: .shortened))").font(.caption).foregroundStyle(.secondary)
                    }
                }
                if !entries.isEmpty { Button("Clear") { HealthLog.shared.clear(); entries = [] } }
            } header: { Text("Recent problems") } footer: {
                Text("Recoverable problems only, kept on this device (the last 20). No personal information.")
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .task { await refresh() }
    }

    #if os(macOS)
    @ViewBuilder private var telephoneRow: some View {
        let t = TelephoneService.shared
        switch t.status {
        case .off: row("Telephone line", t.isConfigured ? "Off" : "Not set up", ok: true, detail: "LYRA's number can't be reached while the line is off.")
        case .notConfigured: row("Telephone line", "Not set up", ok: true, detail: "Needs an approved carrier account.")
        case .connecting: row("Telephone line", "Connecting", ok: true, detail: nil)
        case .registered: row("Telephone line", "Registered", ok: true, detail: "Reachable while this Mac is awake, online and LYRA is open.")
        case .inCall: row("Telephone line", "In a call", ok: true, detail: nil)
        case .failed(let why): row("Telephone line", "Unavailable", ok: false, detail: why)
        }
        row("Answer LYRA calls", LYRAEndpoint.shared.status == .off ? "Off" : "On", ok: true, detail: nil)
    }
    #endif

    private var weatherStatus: (String, Bool, String?) {
        guard weather.isEnabled else { return ("Off", true, "Turned off until you allow it.") }
        if case .failed(let why) = weather.status { return ("Unavailable", false, why) }
        guard let s = weather.snapshot else { return ("No data yet", true, nil) }
        return ("Updated \(s.fetchedAt.formatted(date: .omitted, time: .shortened))", true, nil)
    }

    /// Free-account builds stop launching 7 days after signing; this says when, so it never comes as a surprise.
    @ViewBuilder private var signingRow: some View {
        let e = AppSigning.expires
        switch SigningExpiry.state(expires: e, now: Date()) {
        case .notApplicable: EmptyView()
        case .valid(let days):
            row("App signing", "\(days) day\(days == 1 ? "" : "s") left", ok: true,
                detail: "This build stops opening on \(e!.formatted(date: .abbreviated, time: .shortened)). Reinstall from the Mac before then (scripts/install-iphone.sh).")
        case .expiringSoon(let h):
            row("App signing", "Expires in \(h) h", ok: false,
                detail: "Reinstall from the Mac (scripts/install-iphone.sh) before \(e!.formatted(date: .omitted, time: .shortened)), or iOS will refuse to open LYRA.")
        case .expired:
            row("App signing", "Expired", ok: false, detail: "Reinstall from the Mac.")
        }
    }

    private func row(_ title: String, _ value: String, ok: Bool, detail: String?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            LabeledContent {
                Text(value).foregroundStyle(ok ? Color.secondary : Theme.amber)
            } label: {
                Label(title, systemImage: ok ? "checkmark.circle" : "exclamationmark.triangle")
            }
            if let detail { Text(detail).font(.caption).foregroundStyle(.secondary) }
        }
    }

    private func refresh() async {
        let reader = SystemPermissions()
        var out: [(PermissionKind, PermissionState)] = []
        for k in PermissionKind.allCases { out.append((k, await reader.state(of: k))) }
        permissions = out
        pendingAlerts = await UNUserNotificationCenter.current().pendingNotificationRequests().count
        entries = HealthLog.shared.entries
    }

    private func openSettings() {
        #if os(macOS)
        if let u = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy") { NSWorkspace.shared.open(u) }
        #else
        if let u = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(u) }
        #endif
    }
}

private extension PermissionKind {
    var label: String {
        switch self {
        case .microphone: "Microphone"
        case .speechRecognition: "Speech recognition"
        case .calendar: "Calendar"
        case .reminders: "Reminders"
        case .notifications: "Notifications"
        }
    }
}

private extension PermissionState {
    var label: String {
        switch self {
        case .granted: "Allowed"
        case .denied: "Denied"
        case .notDetermined: "Not asked yet"
        case .restricted: "Restricted"
        case .unavailable: "Unavailable"
        }
    }
}

/// The expiry of this build's provisioning profile (free Apple Account builds only; nil elsewhere).
enum AppSigning {
    static let expires: Date? = {
        guard let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"),
              let data = try? Data(contentsOf: url) else { return nil }
        return SigningExpiry.expirationDate(provisioningProfile: data)
    }()

    /// A reminder 24 hours before LYRA stops opening. Only if notifications are already allowed: this never asks.
    static func scheduleReminder() async {
        guard let e = expires, let when = SigningExpiry.reminderDate(expires: e, now: Date()) else { return }
        let center = UNUserNotificationCenter.current()
        guard await center.notificationSettings().authorizationStatus == .authorized else { return }
        let c = UNMutableNotificationContent()
        c.title = "Reinstall LYRA from your Mac"
        c.body = "This build stops opening tomorrow. Run the install script on your Mac to keep using LYRA."
        let comps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: when)
        let r = UNNotificationRequest(identifier: "lyra.signingExpiry", content: c,
                                      trigger: UNCalendarNotificationTrigger(dateMatching: comps, repeats: false))
        try? await center.add(r)   // same identifier: replaces, never duplicates
    }
}
