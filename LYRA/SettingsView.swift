import AppIntents
import EventKit
import LYRAKit
import SwiftUI
import UserNotifications

struct SettingsView: View {
    @Bindable var talk: TalkModel
    @Bindable var call: CallModel
    @Environment(AppSettings.self) private var settings
    @Environment(SentinelFeed.self) private var feed
    @State private var permissions: [PermissionRow.Kind: PermissionState] = [:]
    @State private var energy = EnergyState.current()
    @State private var confirmReset = false

    var body: some View {
        @Bindable var settings = settings
        NavigationStack {
            Form {
                Section("Voice") {
                    NavigationLink { VoicePickerView() } label: {
                        LabeledContent("Voice", value: Self.voiceName(settings.resolvedVoice().identifier))
                    }
                    VStack(alignment: .leading) {
                        LabeledContent("Speaking speed", value: String(format: "%.2f×", settings.speechRate))
                        Slider(value: $settings.speechRate, in: 0.8...1.2, step: 0.05)
                    }
                    Toggle("Hands-free follow-ups", isOn: $settings.handsFreeFollowUps)
                    Toggle("Show transcript on the voice screen", isOn: $settings.showTranscript)
                }
                .onChange(of: settings.speechRate) { _, _ in Task { await talk.settingsChanged() } }
                .onChange(of: settings.voiceIdentifier) { _, _ in Task { await talk.settingsChanged() } }

                Section("Appearance") {
                    Picker("Appearance", selection: $settings.appearance) {
                        Text("System").tag(AppSettings.Appearance.system)
                        Text("Dark").tag(AppSettings.Appearance.dark)
                        Text("Light").tag(AppSettings.Appearance.light)
                    }
                    TextField("Your name (optional)", text: $settings.preferredName)
                }

                Section {
                    ForEach(PermissionRow.Kind.allCases) { k in
                        PermissionRow(kind: k, state: permissions[k] ?? .notDetermined) { await request(k) }
                    }
                } header: { Text("Permissions") } footer: {
                    Text("LYRA asks for each permission only when you tap Allow. Until Calendar and Reminders are both allowed, briefings use sample data.")
                }

                Section {
                    Picker("Quiet hours start", selection: $settings.quietStartHour) { ForEach(0..<24, id: \.self) { Text(Self.hour($0)).tag($0) } }
                    Picker("Quiet hours end", selection: $settings.quietEndHour) { ForEach(0..<24, id: \.self) { Text(Self.hour($0)).tag($0) } }
                    Stepper("At most \(settings.maxAlertsPerHour) alerts an hour", value: $settings.maxAlertsPerHour, in: 1...10)
                    Toggle("Show sender in alerts", isOn: $settings.showSenderInAlerts)
                    Toggle("Ring for urgent career news", isOn: $settings.ringForUrgentCareerNews)
                } header: { Text("Career alerts") } footer: {
                    Text("Only urgent interview invitations, offers, assessments and time changes found by Sentinel's rules can ring, at most once every 30 minutes and never during quiet hours. The ring is a LYRA alarm, not a phone call.")
                }

                Section {
                    ForEach(Self.phrases, id: \.self) { Text("“\($0)”") }
                    #if os(iOS)
                    ShortcutsLink()
                    #endif
                } header: { Text("Siri and Shortcuts") } footer: {
                    Text("Say any of these to Siri. “Connect me to LYRA” opens the voice screen and starts listening if the microphone is allowed.")
                }

                Section("Action Button and Control Center") {
                    Text("Action Button: Settings → Action Button → Shortcut → LYRA → Talk to LYRA.")
                    Text("Control Center: edit Control Center → Add a Control → LYRA → Talk to LYRA.")
                }

                Section {
                    LabeledContent("Device temperature", value: Self.thermal(energy.thermal))
                    LabeledContent("Low Power Mode", value: energy.lowPowerMode ? "On" : "Off")
                } header: { Text("Battery and performance") } footer: {
                    Text("LYRA uses the on-device model only when you ask, at most 20 times a minute. It stops AI work when the device is hot, uses shorter limits in Low Power Mode, and does no background listening or polling.")
                }

                Section {
                    LabeledContent("Apple Intelligence", value: talk.availabilityMessage == nil ? "Available" : "Unavailable")
                    if let why = talk.availabilityMessage { Text(why).font(.caption).foregroundStyle(.secondary) }
                }

                Section {
                    Button("End conversation and forget it") { Task { await talk.end() } }
                    Button("Clear Sentinel messages") { feed.clear() }
                    Button("Reset all preferences", role: .destructive) { confirmReset = true }
                } header: { Text("Privacy and data") } footer: {
                    Text("Conversations, messages and briefings are kept in memory only and are gone when LYRA closes. Only the preferences on this screen are saved, on this device.")
                }

                Section("About") {
                    LabeledContent("Version", value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "–")
                    Text("LYRA runs Apple's on-device Foundation Models. Every action passes deterministic security checks and is simulated in this version.")
                        .font(.caption).foregroundStyle(.secondary)
                    Link("Source code on GitHub", destination: URL(string: "https://github.com/YashGandhi07/LYRA")!)
                }
            }
            .formStyle(.grouped)
            .screenBackground()
            .navigationTitle("Settings")
            .task { await refresh() }
            .confirmationDialog("Reset all preferences?", isPresented: $confirmReset) {
                Button("Reset", role: .destructive) { settings.resetAll() }
            } message: { Text("LYRA returns to the welcome screen. Nothing else is affected.") }
        }
    }

    static let phrases = ["Hey Siri, connect me to LYRA", "Talk to LYRA", "Start LYRA", "Ask LYRA",
                          "Get my LYRA briefing", "Check my LYRA updates"]

    static func hour(_ h: Int) -> String {
        Calendar.current.date(bySettingHour: h, minute: 0, second: 0, of: Date())?.formatted(date: .omitted, time: .shortened) ?? "\(h):00"
    }

    static func thermal(_ t: EnergyState.Thermal) -> String {
        switch t { case .nominal: "Normal"; case .fair: "Warm"; case .serious: "Hot (AI paused)"; case .critical: "Very hot (AI paused)" }
    }

    static func voiceName(_ id: String?) -> String {
        guard let id, let v = SystemVoiceCatalog.installed().first(where: { $0.identifier == id }) else { return "System default" }
        return v.name
    }

    private func refresh() async {
        energy = EnergyState.current()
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
