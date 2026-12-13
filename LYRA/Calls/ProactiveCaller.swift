import CryptoKit
import Foundation
import LYRAKit
import Observation
import UserNotifications

// LYRA reaching out. When something important happens and the user has allowed it, LYRA asks the user to call:
// a notification with "Call LYRA" and "Stop LYRA calls". Tapping Call LYRA places a genuine CallKit call to LYRA
// on the Mac, which opens by saying it is an AI and why it asked.
//
// LYRA does not ring the iPhone itself: an incoming VoIP call needs PushKit (paid Apple Developer Program), and
// iOS forbids presenting a notification as a call. Alarms stay alarms; this is neither.

@MainActor @Observable
final class ProactiveCaller: NSObject {
    static let shared = ProactiveCaller()
    static let category = "lyra.callRequest"
    static let callAction = "lyra.call"
    static let stopAction = "lyra.stopCalls"

    private(set) var settings: ProactiveCallSettings
    private(set) var ledger: CallLedger
    private(set) var lastDecision: String?

    private static let settingsKey = "proactive.settings", ledgerKey = "proactive.ledger"

    override init() {
        let d = UserDefaults.standard
        settings = d.data(forKey: Self.settingsKey).flatMap { try? JSONDecoder().decode(ProactiveCallSettings.self, from: $0) } ?? ProactiveCallSettings()
        ledger = d.data(forKey: Self.ledgerKey).flatMap { try? JSONDecoder().decode(CallLedger.self, from: $0) } ?? CallLedger()
        super.init()
    }

    func update(_ change: (inout ProactiveCallSettings) -> Void) {
        change(&settings)
        settings.maxCallsPerDay = min(max(settings.maxCallsPerDay, 1), 5)
        settings.quietStartHour = min(max(settings.quietStartHour, 0), 23)
        settings.quietEndHour = min(max(settings.quietEndHour, 0), 23)
        UserDefaults.standard.set(try? JSONEncoder().encode(settings), forKey: Self.settingsKey)
    }

    /// Immediate opt-out, from Settings or the notification's own button.
    func stopAll() {
        update { $0.enabled = false }
        UNUserNotificationCenter.current().getDeliveredNotifications { notes in
            let ids = notes.filter { $0.request.content.categoryIdentifier == Self.category }.map(\.request.identifier)
            UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: ids)
        }
    }

    func clearHistory() {
        ledger = CallLedger()
        UserDefaults.standard.removeObject(forKey: Self.ledgerKey)
    }

    private func saveLedger() { UserDefaults.standard.set(try? JSONEncoder().encode(ledger), forKey: Self.ledgerKey) }

    /// A stable key for an item, without storing its text: so the same message never prompts twice.
    nonisolated static func key(_ parts: String...) -> String {
        let digest = SHA256.hash(data: Data(parts.joined(separator: "|").lowercased().utf8))
        return digest.prefix(8).map { String(format: "%02x", $0) }.joined()
    }

    /// Runs the policy. Returns true when LYRA asked the user to call (so the caller needn't notify as well).
    @discardableResult
    func consider(_ reason: CallReason, now: Date = Date()) async -> Bool {
        #if os(iOS)
        let paired = LYRACallClient.shared.isPaired
        #else
        let paired = false
        #endif
        let decision = ProactiveCallPolicy.decide(reason, settings: settings, ledger: ledger, endpointPaired: paired,
                                                  now: now, calendar: .current)
        switch decision {
        case .call:
            ledger.record(.init(date: now, reason: reason, outcome: nil), now: now)
            saveLedger()
            #if os(iOS)
            // First choice: the Mac rings this phone through LYRA's telephone line (a real call). The notification
            // below is the fallback when the Mac is away, its line is off, or its policy says no.
            if let code = LYRACallClient.shared.pairingCode, await MacPhoneRelay.ask(reason, code: code) {
                lastDecision = "LYRA is calling your phone about \(reason.kind.rawValue)."
                return true
            }
            #endif
            lastDecision = "Asked you to call about \(reason.kind.rawValue)."
            let content = UNMutableNotificationContent()
            content.title = reason.requestTitle
            content.body = reason.requestBody
            content.categoryIdentifier = Self.category
            content.sound = .default
            content.userInfo = ["kind": reason.kind.rawValue, "key": reason.key]
            try? await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "call.\(reason.key)", content: content, trigger: nil))
            return true
        case .notifyInstead(let why), .suppress(let why):
            lastDecision = why
            return false
        }
    }

    /// Registers the notification buttons and handles taps. Called once at launch.
    func register() {
        let call = UNNotificationAction(identifier: Self.callAction, title: "Call LYRA", options: [.foreground])
        let stop = UNNotificationAction(identifier: Self.stopAction, title: "Stop LYRA calls", options: [.destructive])
        let category = UNNotificationCategory(identifier: Self.category, actions: [call, stop], intentIdentifiers: [],
                                              options: [.customDismissAction])
        let center = UNUserNotificationCenter.current()
        center.getNotificationCategories { existing in
            center.setNotificationCategories(existing.filter { $0.identifier != Self.category }.union([category]))
        }
        center.delegate = self
    }

    fileprivate func handle(action: String, kind: String?, key: String?) {
        guard let key else { return }
        switch action {
        case Self.callAction, UNNotificationDefaultActionIdentifier:
            ledger.setOutcome(key: key, .localHangUp)          // the user took it up
            saveLedger()
            #if os(iOS)
            LYRACallClient.shared.call(purpose: kind.flatMap(CallReason.Kind.init(rawValue:)))
            #endif
        case Self.stopAction:
            ledger.setOutcome(key: key, .declined); saveLedger()
            stopAll()
        case UNNotificationDismissActionIdentifier:
            ledger.setOutcome(key: key, .declined); saveLedger()   // no more asks today
        default: break
        }
    }
}

extension ProactiveCaller: UNUserNotificationCenterDelegate {
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let info = response.notification.request.content.userInfo
        let action = response.actionIdentifier
        let kind = info["kind"] as? String, key = info["key"] as? String
        await MainActor.run { ProactiveCaller.shared.handle(action: action, kind: kind, key: key) }
    }

    /// LYRA's own notifications also show while LYRA is open.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }
}

#if os(iOS)
import Network

/// Asks the paired Mac to place a telephone call to this phone. Same TLS pre-shared-key link as LYRA calls, so only
/// the paired Mac can receive it. Sends the kind, urgency and an opaque item key only. Gives up after 4 seconds.
@MainActor
final class MacPhoneRelay {
    private var link: CallLink?
    private var browser: NWBrowser?
    private var continuation: CheckedContinuation<Bool, Never>?

    static func ask(_ reason: CallReason, code: PairingCode) async -> Bool {
        await MacPhoneRelay().run(reason, code: code)
    }

    private func run(_ reason: CallReason, code: PairingCode) async -> Bool {
        await withCheckedContinuation { c in
            continuation = c
            let b = NWBrowser(for: .bonjour(type: CallService.bonjourType, domain: nil), using: CallTLS.parameters(code))
            browser = b
            b.browseResultsChangedHandler = { results, _ in
                guard let endpoint = results.first?.endpoint else { return }
                Task { @MainActor in self.open(endpoint, reason, code) }
            }
            b.start(queue: .main)
            Task { @MainActor in try? await Task.sleep(for: .seconds(4)); self.finish(false) }
        }
    }

    private func open(_ endpoint: NWEndpoint, _ reason: CallReason, _ code: PairingCode) {
        guard link == nil, continuation != nil else { return }
        browser?.cancel()
        let l = CallLink(NWConnection(to: endpoint, using: CallTLS.parameters(code)))
        link = l
        l.start { status in
            Task { @MainActor in if status == .ready { l.send(.phoneMe(reason)) } else { self.finish(false) } }
        }
        Task { @MainActor in
            for await frame in l.frames { if case .phoneMeResult(let placed) = frame { self.finish(placed); return } }
            self.finish(false)
        }
    }

    private func finish(_ placed: Bool) {
        guard let c = continuation else { return }
        continuation = nil
        browser?.cancel(); browser = nil
        link?.send(.control(.hangUp)); link?.close(); link = nil
        c.resume(returning: placed)
    }
}
#endif
