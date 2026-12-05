import AppIntents
import EventKit
import LYRAKit
import SwiftUI
import UserNotifications

/// The design's Settings: a centred gear and title over one grouped list; each row opens its own page.
struct SettingsView: View {
    @Bindable var talk: TalkModel
    @Bindable var call: CallModel
    @Environment(AppSettings.self) private var settings

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    VStack(spacing: 8) {
                        Image(systemName: "gearshape").font(.system(size: 34, weight: .light))
                        Text("Settings").font(.title2.weight(.semibold))
                    }
                    .padding(.top, 4)
                    VStack(spacing: 0) {
                        row("waveform", "Voice", value: SettingsView.voiceLabel(settings.resolvedVoice().identifier)) { VoiceSettingsView(talk: talk) }
                        row("checkmark.shield", "Permissions") { PermissionsView(talk: talk, call: call) }
                        row("person", "Personalization") { PersonalizationView() }
                        row("lock", "Privacy & Data") { PrivacyView(talk: talk) }
                        row("bolt", "Battery & Performance") { BatteryView(talk: talk) }
                        row("bell", "Notifications & Alerts") { AlertsSettingsView() }
                        row("square.stack.3d.up", "Shortcuts & Integrations") { IntegrationsView() }
                        row("info.circle", "About LYRA", last: true) { AboutView(talk: talk) }
                    }
                    .surface()
                }
                .padding(.horizontal)
                .padding(.bottom)
            }
            .screenBackground()
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
        }
    }

    private func row<D: View>(_ symbol: String, _ title: String, value: String? = nil, last: Bool = false, @ViewBuilder destination: @escaping () -> D) -> some View {
        VStack(spacing: 0) {
            NavigationLink { destination().screenBackground().navigationTitle(title) } label: {
                SettingsRowLabel(symbol: symbol, title: title, value: value, chevron: true)
            }
            .buttonStyle(.plain)
            if !last { Divider().padding(.leading, 52) }
        }
    }

    static func voiceLabel(_ id: String?) -> String {
        guard let id, let v = SystemVoiceCatalog.installed().first(where: { $0.identifier == id }) else { return "System" }
        return v.isFemale ? "\(v.name) (Female)" : v.name
    }

    static func voiceName(_ id: String?) -> String {
        guard let id, let v = SystemVoiceCatalog.installed().first(where: { $0.identifier == id }) else { return "System" }
        return v.name
    }

    static func hour(_ h: Int) -> String {
        Calendar.current.date(bySettingHour: h, minute: 0, second: 0, of: Date())?.formatted(date: .omitted, time: .shortened) ?? "\(h):00"
    }
}

/// Icon, title, optional value and chevron: the design's list row.
struct SettingsRowLabel: View {
    var symbol: String
    var title: String
    var value: String? = nil
    var chevron = false
    var tint: Color = .primary
    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: symbol).font(.body).frame(width: 24).foregroundStyle(tint == .primary ? Color.primary.opacity(0.85) : tint)
            Text(title).foregroundStyle(tint)
            Spacer()
            if let value { Text(value).font(.subheadline).foregroundStyle(.secondary).lineLimit(1) }
            if chevron { Image(systemName: "chevron.right").font(.footnote).foregroundStyle(.secondary) }
        }
        .padding(.horizontal, 14).padding(.vertical, 14)
        .contentShape(Rectangle())
    }
}

// MARK: - Pages

struct VoiceSettingsView: View {
    @Bindable var talk: TalkModel
    @Environment(AppSettings.self) private var settings
    var body: some View {
        @Bindable var settings = settings
        Form {
            Section {
                NavigationLink { VoicePickerView() } label: {
                    LabeledContent("Voice", value: SettingsView.voiceName(settings.resolvedVoice().identifier))
                }
                VStack(alignment: .leading) {
                    LabeledContent("Speaking speed", value: String(format: "%.2f×", settings.speechRate))
                    Slider(value: $settings.speechRate, in: 0.8...1.2, step: 0.05)
                }
            } footer: { Text("LYRA picks the best installed English female voice unless you choose one.") }
            Section {
                Toggle("Hands-free follow-ups", isOn: $settings.handsFreeFollowUps)
                Toggle("Show transcript on the voice screen", isOn: $settings.showTranscript)
            } footer: { Text("With hands-free follow-ups, LYRA listens again after each reply until you stop talking, close the screen or end the conversation (at most 12 turns).") }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .onChange(of: settings.speechRate) { _, _ in Task { await talk.settingsChanged() } }
        .onChange(of: settings.voiceIdentifier) { _, _ in Task { await talk.settingsChanged() } }
    }
}

struct PermissionsView: View {
    @Bindable var talk: TalkModel
    @Bindable var call: CallModel
    @State private var permissions: [PermissionRow.Kind: PermissionState] = [:]

    var body: some View {
        Form {
            Section {
                ForEach(PermissionRow.Kind.allCases) { k in
                    PermissionRow(kind: k, state: permissions[k] ?? .notDetermined) { await request(k) }
                }
            } footer: {
                Text("LYRA asks for each permission only when you tap Allow. Until Calendar and Reminders are both allowed, briefings use sample data.")
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .task { await refresh() }
    }

    private func refresh() async {
        let p = SystemPermissions()
        var out: [PermissionRow.Kind: PermissionState] = [:]
        for k in PermissionRow.Kind.allCases {
            out[k] = switch k {
            case .microphone: await p.state(of: .microphone)
            case .speech: await p.state(of: .speechRecognition)
            case .calendar: await p.state(of: .calendar)
            case .reminders: await p.state(of: .reminders)
            case .notifications: await p.state(of: .notifications)
            case .alarms: await call.alarmPermission
            }
        }
        permissions = out
    }

    private func request(_ k: PermissionRow.Kind) async {
        switch k {
        case .microphone, .speech: await talk.requestVoicePermissions()
        case .calendar: _ = try? await EKEventStore().requestFullAccessToEvents()
        case .reminders: _ = try? await EKEventStore().requestFullAccessToReminders()
        case .notifications: _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
        case .alarms: await call.allowAlarms()
        }
        await refresh()
    }
}

struct PersonalizationView: View {
    @Environment(AppSettings.self) private var settings
    var body: some View {
        @Bindable var settings = settings
        Form {
            Section { TextField("Your name (optional)", text: $settings.preferredName) } footer: { Text("Used in the greeting on Home. Stored on this device only.") }
            Section("Appearance") {
                Picker("Appearance", selection: $settings.appearance) {
                    Text("System").tag(AppSettings.Appearance.system)
                    Text("Dark").tag(AppSettings.Appearance.dark)
                    Text("Light").tag(AppSettings.Appearance.light)
                }
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
    }
}

struct PrivacyView: View {
    @Bindable var talk: TalkModel
    @Environment(AppSettings.self) private var settings
    @Environment(SentinelFeed.self) private var feed
    @State private var confirmReset = false
    var body: some View {
        Form {
            Section {
                Button("End conversation and forget it") { Task { await talk.end() } }
                Button("Clear Sentinel messages") { feed.clear() }
                Button("Reset all preferences", role: .destructive) { confirmReset = true }
            } footer: {
                Text("The AI runs on this device. Conversations, messages and briefings are kept in memory only and are gone when LYRA closes. Only your preferences are saved, on this device, and they aren’t synced.")
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .confirmationDialog("Reset all preferences?", isPresented: $confirmReset) {
            Button("Reset", role: .destructive) { settings.resetAll() }
        } message: { Text("LYRA returns to the welcome screen. Nothing else is affected.") }
    }
}

struct BatteryView: View {
    @Bindable var talk: TalkModel
    @State private var energy = EnergyState.current()
    var body: some View {
        Form {
            Section {
                LabeledContent("Device temperature", value: Self.thermal(energy.thermal))
                LabeledContent("Low Power Mode", value: energy.lowPowerMode ? "On" : "Off")
            } footer: {
                Text("LYRA uses the on-device model only when you ask, at most 20 times a minute. It stops AI work when the device is hot, uses shorter limits in Low Power Mode, and does no background listening or polling. The voice animation stops when nothing is happening.")
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .task { energy = EnergyState.current() }
    }

    static func thermal(_ t: EnergyState.Thermal) -> String {
        switch t { case .nominal: "Normal"; case .fair: "Warm"; case .serious: "Hot (AI paused)"; case .critical: "Very hot (AI paused)" }
    }
}

struct AlertsSettingsView: View {
    @Environment(AppSettings.self) private var settings
    var body: some View {
        @Bindable var settings = settings
        Form {
            Section("Quiet hours") {
                Picker("Start", selection: $settings.quietStartHour) { ForEach(0..<24, id: \.self) { Text(SettingsView.hour($0)).tag($0) } }
                Picker("End", selection: $settings.quietEndHour) { ForEach(0..<24, id: \.self) { Text(SettingsView.hour($0)).tag($0) } }
            }
            Section {
                Stepper("At most \(settings.maxAlertsPerHour) alerts an hour", value: $settings.maxAlertsPerHour, in: 1...10)
                Toggle("Show sender in alerts", isOn: $settings.showSenderInAlerts)
                Toggle("Ring for urgent career news", isOn: $settings.ringForUrgentCareerNews)
            } footer: {
                Text("Only urgent interview invitations, offers, assessments and time changes found by Sentinel’s rules can ring, at most once every 30 minutes and never during quiet hours. The ring is a LYRA alarm, not a phone call.")
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
    }
}

struct IntegrationsView: View {
    var body: some View {
        Form {
            Section {
                ForEach(Self.phrases, id: \.self) { Text("“\($0)”") }
                #if os(iOS)
                ShortcutsLink()
                #endif
            } header: { Text("Siri") } footer: {
                Text("“Connect me to LYRA” opens the voice screen and starts listening if the microphone is allowed.")
            }
            Section("Action Button") { Text("Settings → Action Button → Shortcut → LYRA → Talk to LYRA.") }
            Section("Control Center") { Text("Edit Control Center → Add a Control → LYRA → Talk to LYRA.") }
            Section("Mail and Messages") { Text("Use a Shortcuts automation with “Check Message for Job News” (see Sentinel → Set up with Shortcuts).") }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
    }

    static let phrases = ["Hey Siri, connect me to LYRA", "Talk to LYRA", "Start LYRA", "Ask LYRA",
                          "Get my LYRA briefing", "Check my LYRA updates"]
}

struct AboutView: View {
    @Bindable var talk: TalkModel
    var body: some View {
        Form {
            Section {
                HStack { Spacer(); LYRAWordmark(size: 22); Spacer() }.padding(.vertical, 8)
                LabeledContent("Version", value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "–")
                LabeledContent("Apple Intelligence", value: talk.availabilityMessage == nil ? "Available" : "Unavailable")
                if let why = talk.availabilityMessage { Text(why).font(.caption).foregroundStyle(.secondary) }
            }
            Section {
                Text("LYRA runs Apple’s on-device Foundation Models. Every action passes deterministic security checks, needs your yes if it changes anything, and is simulated in this version.")
                    .font(.callout).foregroundStyle(.secondary)
                Link("Source code on GitHub", destination: URL(string: "https://github.com/YashGandhi07/LYRA")!)
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
    }
}

struct PermissionRow: View {
    enum Kind: String, CaseIterable, Identifiable {
        case microphone = "Microphone", speech = "Speech recognition", calendar = "Calendar", reminders = "Reminders",
             notifications = "Notifications", alarms = "Alarms"
        var id: String { rawValue }
        var why: String {
            switch self {
            case .microphone: "Hear you during a voice turn"
            case .speech: "Turn speech into text on device"
            case .calendar: "Real events in briefings"
            case .reminders: "Real tasks in priorities"
            case .notifications: "Briefing reminders and career alerts"
            case .alarms: "LYRA wake-up and urgent alarms (iPhone)"
            }
        }
    }
    var kind: Kind
    var state: PermissionState
    var request: () async -> Void

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(kind.rawValue)
                Text(kind.why).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            switch state {
            case .granted: Badge(text: "Allowed", tint: Theme.positive)
            case .notDetermined: Button("Allow") { Task { await request() } }.buttonStyle(.bordered)
            case .denied, .restricted:
                #if os(iOS)
                Link("Open Settings", destination: URL(string: UIApplication.openSettingsURLString)!).font(.callout)
                #else
                Badge(text: "Off in System Settings")
                #endif
            case .unavailable: Badge(text: "Not on this device")
            }
        }
    }
}

/// Lists installed English voices, female first and best quality first, with a preview button.
struct VoicePickerView: View {
    @Environment(AppSettings.self) private var settings
    @State private var previewer = VoicePreviewer()

    private var voices: [VoiceDescriptor] {
        SystemVoiceCatalog.installed()
            .filter { $0.language.hasPrefix("en") && !$0.isNovelty && !$0.isPersonalVoice }
            .sorted { ($0.isFemale ? 0 : 1, -$0.quality.rawValue, $0.name) < ($1.isFemale ? 0 : 1, -$1.quality.rawValue, $1.name) }
    }

    var body: some View {
        List {
            Section {
                ForEach(voices, id: \.identifier) { v in
                    HStack {
                        Button {
                            settings.voiceIdentifier = v.identifier
                        } label: {
                            HStack {
                                VStack(alignment: .leading) {
                                    Text(v.name)
                                    Text("\(v.language) · \(Self.quality(v.quality))\(v.isFemale ? " · female" : "")")
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                if settings.resolvedVoice().identifier == v.identifier { Image(systemName: "checkmark").foregroundStyle(Theme.accent) }
                            }
                        }
                        .buttonStyle(.plain)
                        Button { Task { await previewer.preview(v.identifier, rate: settings.speechRate) } } label: {
                            Image(systemName: previewer.playing == v.identifier ? "stop.circle" : "play.circle").font(.title3)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Preview \(v.name)")
                    }
                }
            } footer: {
                Text("For the most natural sound, download an Enhanced or Premium voice: on iPhone, Settings → Accessibility → Spoken Content → Voices → English; on Mac, System Settings → Accessibility → Spoken Content → System Voice → Manage Voices. Downloads come from Apple and are free.")
            }
        }
        .scrollContentBackground(.hidden)
        .navigationTitle("Voice")
        .onDisappear { Task { await previewer.stop() } }
    }

    static func quality(_ q: VoiceDescriptor.Quality) -> String {
        switch q { case .premium: "Premium"; case .enhanced: "Enhanced"; default: "Standard" }
    }
}

@MainActor @Observable
final class VoicePreviewer {
    private(set) var playing: String?
    private var speaker: SystemSpeaker?

    func preview(_ id: String, rate: Double) async {
        let wasPlaying = playing
        await stop()
        guard wasPlaying != id else { return }
        let s = SystemSpeaker(voiceIdentifier: id, rateScale: rate)
        speaker = s; playing = id
        _ = await s.speak("Hi, I'm LYRA. Your next meeting starts at ten, and you have one important career update.")
        if speaker === s { speaker = nil; playing = nil }
    }

    func stop() async {
        await speaker?.stop()
        speaker = nil; playing = nil
    }
}
