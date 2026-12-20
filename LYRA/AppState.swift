import Foundation
import LYRAKit
import Observation
import SwiftUI

/// Where the app should go next. Siri, the Action Button, Control Center and alarm answers set this; the root
/// view reacts. In memory only.
@MainActor @Observable
final class AppRouter {
    static let shared = AppRouter()
    /// The five tabs of the final design: Today (home), Focus, Health, Wallet and LYRA (the assistant, `chat`).
    enum Destination: Hashable { case home, focus, health, wallet, chat }
    /// Pages pushed on Today: calendar, notifications, weather, You (account) and the older pages they link to.
    enum HomeRoute: Hashable { case briefing, schedule, tasks, career, nutrition, calendar, notifications, weather, you, automations, insights, scanBarcode, scanMeal, walletStudio, intelligence, payments }
    var tab: Destination = .home
    var homePath: [HomeRoute] = []
    /// True while the full-screen voice conversation is showing.
    var voiceOpen = false
    /// Set by "Hey Siri, connect me to LYRA": start listening as soon as the voice screen can.
    var listenOnOpen = false

    func openVoice(listen: Bool) { listenOnOpen = listen; voiceOpen = true }

    /// Opens a Home page from anywhere (Siri, other tabs).
    func show(_ route: HomeRoute) {
        voiceOpen = false
        tab = .home
        if homePath.last != route { homePath = [route] }
    }

    /// Career updates (Sentinel) are one module of LYRA, opened from Home's Career card.
    func showCareer() { show(.career) }

    #if DEBUG
    /// Screenshots only: `-debugTab insights` or `-debugVoice YES` as launch arguments. Not in release builds.
    init() {
        let d = UserDefaults.standard
        switch d.string(forKey: "debugTab") {
        case "chat": tab = .chat
        case "focus", "insights": tab = .focus
        case "health": tab = .health
        case "wallet", "membership": tab = .wallet
        case "automations": homePath = [.automations]
        case "calendar": homePath = [.calendar]
        case "notifications": homePath = [.notifications]
        case "weather": homePath = [.weather]
        case "settings", "you", "account", "legal", "support": homePath = [.you]
        case "sentinel", "career": homePath = [.career]
        case "briefing": homePath = [.briefing]
        case "schedule": homePath = [.schedule]
        case "tasks": homePath = [.tasks]
        case "nutrition": homePath = [.nutrition]
        case "scanbarcode": homePath = [.scanBarcode]
        case "scanmeal": homePath = [.scanMeal]
        case "studio": homePath = [.walletStudio]
        case "intelligence": homePath = [.intelligence]
        case "payments": homePath = [.payments]
        case let t? where t.hasPrefix("doc:"): homePath = [.you]
        default: break
        }
        voiceOpen = d.bool(forKey: "debugVoice")
        listenOnOpen = voiceOpen && d.bool(forKey: "debugVoiceListen")   // the voice screen opens already listening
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
    /// Saved as typed (so editing in Settings feels normal) and read back normalised on the next launch.
    /// Saved on the device (kept across restarts and updates) and, when signed in, in the account profile.
    var preferredName: String {
        didSet {
            d.set(String(preferredName.prefix(UserName.maxLength)), forKey: "preferredName")
            if preferredName != oldValue { let n = preferredName; Task { @MainActor in AccountClient.shared.localNameChanged(n) } }
        }
    }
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
    var speakingStyle: SpeakingStyle { didSet { d.set(speakingStyle.rawValue, forKey: "speakingStyle") } }
    /// The user has answered the one-time "add your name" offer (saved a name or chose Not now). Never asked again.
    var nameAsked: Bool { didSet { d.set(nameAsked, forKey: "nameAsked") } }

    init() {
        // Onboarding is shown only on a real first run; a lost flag is recovered from other preferences.
        onboardingComplete = !Onboarding.needsOnboarding(d)
        preferredName = Onboarding.storedName(d)
        voiceIdentifier = d.string(forKey: "voiceIdentifier")
        speechRate = d.object(forKey: "speechRate") as? Double ?? 1.0
        appearance = Appearance(rawValue: d.string(forKey: "appearance") ?? "") ?? .dark
        handsFreeFollowUps = d.object(forKey: "handsFree") as? Bool ?? true
        showTranscript = d.object(forKey: "showTranscript") as? Bool ?? true
        quietStartHour = d.object(forKey: "quietStart") as? Int ?? 22
        quietEndHour = d.object(forKey: "quietEnd") as? Int ?? 7
        maxAlertsPerHour = d.object(forKey: "maxAlerts") as? Int ?? 3
        showSenderInAlerts = d.bool(forKey: "showSender")
        ringForUrgentCareerNews = d.bool(forKey: "ringUrgent")
        speakingStyle = SpeakingStyle(rawValue: d.string(forKey: "speakingStyle") ?? "") ?? .conversational
        nameAsked = d.bool(forKey: "nameAsked")
        adoptAvaPremiumIfInstalled()
    }

    /// The owner chose Ava (Premium), Apple's voice recorded from a professional voice actor, as the next voice
    /// candidate (20 Dec 2026). Once it is downloaded (Settings → Accessibility → Read & Speak → Voices), LYRA
    /// switches to it once and turns Nicole off; choosing another voice later is respected.
    static let avaPremiumID = "com.apple.voice.premium.en-US.Ava"
    var avaPremiumInstalled: Bool { SystemVoiceCatalog.installed().contains { $0.identifier == Self.avaPremiumID } }
    @discardableResult
    func adoptAvaPremiumIfInstalled() -> Bool {
        guard !d.bool(forKey: "voice.candidate.ava"), avaPremiumInstalled else { return false }
        voiceIdentifier = Self.avaPremiumID
        d.set(false, forKey: NicoleEngine.enabledKey)
        d.set(true, forKey: "voice.candidate.ava")
        return true
    }

    /// Finishes the first-run welcome: the optional name and the completed flag are stored together.
    func completeOnboarding(name: String) {
        Onboarding.complete(name: name, in: d)
        preferredName = Onboarding.storedName(d)
        nameAsked = true
        onboardingComplete = true
    }

    /// The name for greetings: the saved name, or else the first name on the membership card.
    var displayName: String { Greeting.name(saved: preferredName, membershipName: MembershipStore.shared.membership?.name) }

    /// Home's one-time offer: shown only while no name is known and the user hasn't answered it.
    var shouldOfferName: Bool { Greeting.shouldOfferName(resolved: displayName, alreadyAsked: nameAsked) }

    /// Saves the name from Home's offer (or records "Not now" with an empty name).
    func answerNameOffer(_ name: String) {
        let n = UserName.normalized(name)
        if !n.isEmpty { preferredName = n }
        nameAsked = true
    }

    /// A speaker with the chosen voice, speed and speaking style: Nicole when she can say the whole reply,
    /// otherwise the chosen Apple voice for all of it.
    func makeSpeaker(_ use: NeuralVoicePolicy.Use = .conversation) -> NicoleSpeaker {
        NicoleSpeaker(apple: SystemSpeaker(voiceIdentifier: resolvedVoice().identifier, rateScale: speechRate * speakingStyle.rateScale,
                                           sentencePause: speakingStyle.sentencePause),
                      use: use, speed: speechRate * speakingStyle.rateScale)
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
        for key in ["onboardingComplete", "preferredName", "voiceIdentifier", "speechRate", "appearance", "handsFree", "nameAsked",
                    "showTranscript", "quietStart", "quietEnd", "maxAlerts", "showSender", "ringUrgent", "speakingStyle"] { d.removeObject(forKey: key) }
        let fresh = AppSettings()
        onboardingComplete = fresh.onboardingComplete; preferredName = fresh.preferredName; voiceIdentifier = nil
        speechRate = fresh.speechRate; appearance = fresh.appearance; handsFreeFollowUps = fresh.handsFreeFollowUps
        showTranscript = fresh.showTranscript; quietStartHour = fresh.quietStartHour; quietEndHour = fresh.quietEndHour
        maxAlertsPerHour = fresh.maxAlertsPerHour; showSenderInAlerts = false; ringForUrgentCareerNews = false
        speakingStyle = .conversational
    }
}

/// The app's preferences store, as LYRAKit's onboarding rules see it.
extension UserDefaults: @retroactive PreferenceStore {}

/// The hour that picks Home's sky, the greeting and morning vs evening briefing.
enum AppClock {
    /// Debug builds accept `-debugHour 8` so screenshots can show each sky; release builds always use the clock.
    static func hour(at date: Date = Date()) -> Int {
        #if DEBUG
        let d = UserDefaults.standard
        if d.object(forKey: "debugHour") != nil, (0..<24).contains(d.integer(forKey: "debugHour")) { return d.integer(forKey: "debugHour") }
        #endif
        return Calendar.current.component(.hour, from: date)
    }
}
