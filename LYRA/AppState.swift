import Foundation
import LYRAKit
import Observation
import SwiftUI

/// Where the app should go next. Siri, the Action Button, Control Center and alarm answers set this; the root
/// view reacts. In memory only.
@MainActor @Observable
final class AppRouter {
    static let shared = AppRouter()
    enum Destination: Hashable { case home, chat, sentinel, briefing, settings }
    var tab: Destination = .home
    /// True while the full-screen voice conversation is showing.
    var voiceOpen = false
    /// Set by "Hey Siri, connect me to LYRA": start listening as soon as the voice screen can.
    var listenOnOpen = false

    func openVoice(listen: Bool) { listenOnOpen = listen; voiceOpen = true }

    #if DEBUG
    /// Simulator screenshots only: `-debugTab sentinel` or `-debugVoice YES` as launch arguments. Not in release builds.
    init() {
        let d = UserDefaults.standard
        switch d.string(forKey: "debugTab") {
        case "chat": tab = .chat
        case "sentinel": tab = .sentinel
        case "briefing": tab = .briefing
        case "settings": tab = .settings
        default: break
        }
        voiceOpen = d.bool(forKey: "debugVoice")
    }
    #endif
}

/// The user's preferences. Stored in UserDefaults on this device: preferences only, never messages,
/// conversations or calendar data. Not synced (no iCloud key-value store).
@MainActor @Observable
final class AppSettings {
    static let shared = AppSettings()
    private let d = UserDefaults.standard

    enum Appearance: String, CaseIterable, Identifiable { case system, dark, light; var id: String { rawValue } }

    var onboardingComplete: Bool { didSet { d.set(onboardingComplete, forKey: "onboardingComplete") } }
    var preferredName: String { didSet { d.set(String(preferredName.prefix(40)), forKey: "preferredName") } }
    var voiceIdentifier: String? { didSet { d.set(voiceIdentifier, forKey: "voiceIdentifier") } }
    var speechRate: Double { didSet { d.set(speechRate, forKey: "speechRate") } }
    var appearance: Appearance { didSet { d.set(appearance.rawValue, forKey: "appearance") } }
    var handsFreeFollowUps: Bool { didSet { d.set(handsFreeFollowUps, forKey: "handsFree") } }
    var showTranscript: Bool { didSet { d.set(showTranscript, forKey: "showTranscript") } }
    var quietStartHour: Int { didSet { d.set(quietStartHour, forKey: "quietStart") } }
    var quietEndHour: Int { didSet { d.set(quietEndHour, forKey: "quietEnd") } }
    var maxAlertsPerHour: Int { didSet { d.set(maxAlertsPerHour, forKey: "maxAlerts") } }
    var showSenderInAlerts: Bool { didSet { d.set(showSenderInAlerts, forKey: "showSender") } }
    var ringForUrgentCareerNews: Bool { didSet { d.set(ringForUrgentCareerNews, forKey: "ringUrgent") } }

    init() {
        onboardingComplete = d.bool(forKey: "onboardingComplete")
        preferredName = d.string(forKey: "preferredName") ?? ""
        voiceIdentifier = d.string(forKey: "voiceIdentifier")
        speechRate = d.object(forKey: "speechRate") as? Double ?? 1.0
        appearance = Appearance(rawValue: d.string(forKey: "appearance") ?? "") ?? .system
        handsFreeFollowUps = d.object(forKey: "handsFree") as? Bool ?? true
        showTranscript = d.object(forKey: "showTranscript") as? Bool ?? true
        quietStartHour = d.object(forKey: "quietStart") as? Int ?? 22
        quietEndHour = d.object(forKey: "quietEnd") as? Int ?? 7
        maxAlertsPerHour = d.object(forKey: "maxAlerts") as? Int ?? 3
        showSenderInAlerts = d.bool(forKey: "showSender")
        ringForUrgentCareerNews = d.bool(forKey: "ringUrgent")
    }

    var colorScheme: ColorScheme? {
        switch appearance { case .system: nil; case .dark: .dark; case .light: .light }
    }

    /// The Sentinel notification policy built from these preferences.
    nonisolated static func policy(from d: UserDefaults = .standard) -> NotificationPolicy {
        var p = NotificationPolicy()
        p.quietStartHour = min(max(d.object(forKey: "quietStart") as? Int ?? 22, 0), 23)
        p.quietEndHour = min(max(d.object(forKey: "quietEnd") as? Int ?? 7, 0), 23)
        p.maxAlertsPerHour = min(max(d.object(forKey: "maxAlerts") as? Int ?? 3, 1), 10)
        p.showSender = d.bool(forKey: "showSender")
        return p
    }

    /// The chosen voice if it is still installed; otherwise LYRA's automatic female-voice choice.
    func resolvedVoice() -> (identifier: String?, note: String?) {
        let installed = SystemVoiceCatalog.installed()
        if let id = voiceIdentifier, installed.contains(where: { $0.identifier == id }) { return (id, nil) }
        let choice = VoiceSelector.choose(from: installed)
        return (choice?.voice.identifier, choice?.suggestion)
    }

    /// Clears every stored preference (Settings → Privacy → Reset LYRA).
    func resetAll() {
        for key in ["onboardingComplete", "preferredName", "voiceIdentifier", "speechRate", "appearance", "handsFree",
                    "showTranscript", "quietStart", "quietEnd", "maxAlerts", "showSender", "ringUrgent"] { d.removeObject(forKey: key) }
        let fresh = AppSettings()
        onboardingComplete = fresh.onboardingComplete; preferredName = fresh.preferredName; voiceIdentifier = nil
        speechRate = fresh.speechRate; appearance = fresh.appearance; handsFreeFollowUps = fresh.handsFreeFollowUps
        showTranscript = fresh.showTranscript; quietStartHour = fresh.quietStartHour; quietEndHour = fresh.quietEndHour
        maxAlertsPerHour = fresh.maxAlertsPerHour; showSenderInAlerts = false; ringForUrgentCareerNews = false
    }
}
