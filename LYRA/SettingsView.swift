import AppIntents
import EventKit
import LYRAKit
import SwiftUI
import UserNotifications

/// Settings, opened from Home's top-left button: one grouped glass list; each row opens its own page.
struct SettingsView: View {
    @Bindable var talk: TalkModel
    @Bindable var call: CallModel
    @Environment(AppSettings.self) private var settings
    @Environment(WeatherService.self) private var weather
    @State private var previewer = VoicePreviewer()
    @State private var membership = MembershipStore.shared
    @State private var walletSheet = false
    @State private var walletFallback = false
    @State private var detailsOpen = false
    @State private var holderCard: DeckCard?
    @State private var studioCard: DeckCard?
    @State private var studioOpen = false
    @AppStorage("you.cardholder") private var cardholderTheme = true
    #if DEBUG
    @State private var debugPage = ["health", "membership", "account", "legal", "support"].contains(UserDefaults.standard.string(forKey: "debugTab") ?? "")
        || (UserDefaults.standard.string(forKey: "debugTab") ?? "").hasPrefix("doc:")
    private let debugTarget = UserDefaults.standard.string(forKey: "debugTab") ?? ""                       // screenshots only
    #endif

    /// The three best installed English voices for the inline list (the full list is one tap away).
    private var topVoices: [VoiceDescriptor] {
        let active = settings.resolvedVoice().identifier
        let all = SystemVoiceCatalog.installed()
            .filter { $0.language.hasPrefix("en") && !$0.isNovelty && !$0.isPersonalVoice && $0.isFemale }
            .sorted { (-$0.quality.rawValue, $0.name) < (-$1.quality.rawValue, $1.name) }
        let chosen = all.filter { $0.identifier == active }
        return Array((chosen + all.filter { $0.identifier != active }).prefix(3))
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                LYRAWordmark().foregroundStyle(Theme.ink).frame(maxWidth: .infinity).frame(height: 44).padding(.top, 4)
                Text("You").font(Theme.screenTitle).foregroundStyle(Theme.ink).frame(maxWidth: .infinity).padding(.top, 10)
                    .accessibilityAddTraits(.isHeader)
                cardArea.padding(.top, 16)
                cardButtons.padding(.top, 14)
                primaryRows.padding(.top, 14)
                Text("Settings").font(.subheadline).foregroundStyle(Theme.muted).padding(.top, 26).padding(.bottom, 2)
                settingsRows
            }
            .padding(.horizontal, 22)
            .padding(.bottom, 24)
        }
        .scrollIndicators(.hidden)
        #if DEBUG
        .onAppear {                                              // screenshots only: -debugHolderCard 0|1|2
            if let i = UserDefaults.standard.object(forKey: "debugHolderCard") as? Int ?? Int(UserDefaults.standard.string(forKey: "debugHolderCard") ?? ""),
               CardholderStore.shared.cards.indices.contains(i) {
                holderCard = CardholderStore.shared.cards[i]
            }
        }
        #endif
        .sheet(isPresented: $walletSheet) {
            if let m = membership.membership { WalletSheet(membership: m, locked: membership.locked).presentationDetents([.large]) }
        }
        .screenBackground()
        #if os(iOS)
        .toolbar(.hidden, for: .navigationBar)
        #endif
        #if DEBUG
        .navigationDestination(isPresented: $debugPage) {
            switch debugTarget {
            case "membership": MembershipView().navigationTitle("Membership")
            case "account": AccountView().screenBackground().navigationTitle("Account")
            case "legal": LegalCentreView().screenBackground().navigationTitle("Privacy & Legal")
            case "support": SupportCentreView().screenBackground().navigationTitle("Help & Support")
            case let t where t.hasPrefix("doc:"): MarkdownDocView(name: String(t.dropFirst(4))).screenBackground()
            default: HealthView(talk: talk).screenBackground().navigationTitle("System Health")
            }
        }
        #endif
        .onChange(of: settings.speakingStyle) { _, _ in Task { await talk.settingsChanged() } }
        .onChange(of: settings.voiceIdentifier) { _, _ in Task { await talk.settingsChanged() } }
        .onChange(of: settings.speechRate) { _, _ in Task { await talk.settingsChanged() } }
        .onDisappear { Task { await previewer.stop() } }
    }

    /// The cardholder (the owner's personal theme, on by default) or, with it off, the membership card alone.
    @ViewBuilder private var cardArea: some View {
        if cardholderTheme {
            CardholderView(selected: $holderCard, onEdit: { studioCard = $0 })
                .zIndex(1)
                .sheet(item: $studioCard) { c in NavigationStack { CardEditorView(card: c) } }
                .contextMenu { Button { studioOpen = true } label: { Label("Wallet Studio", systemImage: "wallet.bifold") } }
                .navigationDestination(isPresented: $studioOpen) { WalletStudioView() }
        } else if let m = membership.membership {
            NavigationLink { MembershipView() } label: {
                CardFront(membership: m, revealed: false).shadow(color: .black.opacity(0.35), radius: 14, y: 8)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("LYRA membership card for \(m.name). Opens Membership.")
        } else {
            NavigationLink { MembershipView() } label: {
                CardPlaceholder(name: settings.displayName).shadow(color: .black.opacity(0.35), radius: 14, y: 8)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Create your LYRA membership card")
        }
    }

    /// "Card details" opens the page for the card that's out (Membership if none); "Add to Wallet" opens the
    /// Wallet sheet (or Membership, to create the card first).
    private var cardButtons: some View {
        HStack(spacing: 12) {
            Button { detailsOpen = true } label: { outlined("info.circle", "Card details") }
            Button { if membership.membership != nil { walletSheet = true } else { walletFallback = true } } label: { outlined("wallet.bifold", "Add to Wallet") }
        }
        .buttonStyle(.plain)
        .navigationDestination(isPresented: $detailsOpen) {
            switch holderCard?.kind {
            case .account: AccountView().screenBackground().navigationTitle("Account")
            case .security: SecurityPrivacyView(talk: talk, call: call).screenBackground().navigationTitle("Security & privacy")
            case .some(let k) where !k.isBuiltIn: CardDetailView(cardID: holderCard?.id ?? "")
            default: MembershipView()
            }
        }
    }

    private func outlined(_ symbol: String, _ title: String) -> some View {
        HStack(spacing: 8) { Image(systemName: symbol).font(.system(size: 16, weight: .light)); Text(title).font(.subheadline) }
            .foregroundStyle(Theme.ink)
            .frame(maxWidth: .infinity, minHeight: 46)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.cardBorder, lineWidth: 0.8))
            .contentShape(Rectangle())
    }

    /// The reference's rows.
    private var primaryRows: some View {
        VStack(spacing: 0) {
            NavigationLink { MembershipView() } label: { QuietRowLabel(symbol: "person", title: "Membership") }
            Hairline().padding(.leading, 40)
            NavigationLink { SecurityPrivacyView(talk: talk, call: call).screenBackground().navigationTitle("Security & privacy") } label: {
                QuietRowLabel(symbol: "shield", title: "Security & privacy")
            }
            Hairline().padding(.leading, 40)
            NavigationLink { SupportCentreView().screenBackground().navigationTitle("Support") } label: {
                QuietRowLabel(symbol: "questionmark.circle", title: "Support")
            }
        }
        .buttonStyle(.plain)
        .navigationDestination(isPresented: $walletFallback) { MembershipView() }
    }

    private var voicePage: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                voiceSection
                preferencesSection
            }
            .padding(.horizontal, 22).padding(.vertical)
        }
        .screenBackground()
        .navigationTitle("Voice & Assistant")
    }

    private var voiceSection: some View {
        section("LYRA's Voice") {
            VStack(spacing: 0) {
                if topVoices.isEmpty { Text("No English voices are installed.").font(.callout).foregroundStyle(.secondary).padding(16) }
                ForEach(topVoices, id: \.identifier) { v in
                    VoiceRow(voice: v, selected: settings.resolvedVoice().identifier == v.identifier, playing: previewer.playing == v.identifier,
                             select: { settings.voiceIdentifier = v.identifier },
                             preview: { Task { await previewer.preview(v.identifier, settings: settings) } })
                    Divider().padding(.leading, 58)
                }
                NavigationLink { VoiceSettingsView(talk: talk).screenBackground().navigationTitle("LYRA Voice") } label: {
                    SettingsRowLabel(symbol: "list.bullet", title: "All voices and voice engine", chevron: true)
                }
                .buttonStyle(.plain)
            }
            .padding(6)
            .surface()
        }
    }

    private var preferencesSection: some View {
        @Bindable var settings = settings
        return section("Assistant Preferences") {
            VStack(spacing: 0) {
                HStack {
                    Label("Response Style", systemImage: "text.bubble").foregroundStyle(Theme.ink)
                    Spacer()
                    Picker("Response Style", selection: $settings.speakingStyle) {
                        ForEach(SpeakingStyle.allCases) { Text($0.label).tag($0) }
                    }
                    .labelsHidden().tint(Theme.accentSoft)
                }
                .padding(.horizontal, 16).padding(.vertical, 10)
                Text(settings.speakingStyle.detail).font(.caption).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 16).padding(.bottom, 10)
                Divider().padding(.leading, 16)
                VStack(alignment: .leading, spacing: 4) {
                    LabeledContent { Text(String(format: "%.2f×", settings.speechRate)).monospacedDigit() } label: {
                        Label("Speaking Speed", systemImage: "speedometer").foregroundStyle(Theme.ink)
                    }
                    Slider(value: $settings.speechRate, in: 0.8...1.2, step: 0.05).tint(Theme.accent)
                        .accessibilityLabel("Speaking speed")
                }
                .padding(16)
                Divider().padding(.leading, 16)
                Toggle(isOn: $settings.handsFreeFollowUps) {
                    VStack(alignment: .leading, spacing: 2) {
                        Label("Hands-free follow-ups", systemImage: "waveform.badge.mic").foregroundStyle(Theme.ink)
                        Text("Listen again after each reply, until you go quiet.").font(.caption).foregroundStyle(.secondary)
                    }
                }
                .tint(Theme.accentDeep).padding(16)
                Divider().padding(.leading, 16)
                Toggle(isOn: $settings.showTranscript) { Label("Show transcript while talking", systemImage: "captions.bubble").foregroundStyle(Theme.ink) }
                    .tint(Theme.accentDeep).padding(16)
            }
            .surface()
        }
    }

    private var settingsRows: some View {
        VStack(spacing: 0) {
            row("person.crop.circle", "Account", value: settings.displayName.isEmpty ? nil : settings.displayName) { AccountView() }
            row("waveform", "Voice & Assistant") { voicePage }
            row("fork.knife", "Health & Nutrition") { NutritionView() }
            row("person", "Personalisation") { PersonalizationView() }
            row("wallet.bifold", "Wallet Studio") { WalletStudioView() }
            row("cloud.sun", "Weather", value: weather.isEnabled ? "On" : "Off") { WeatherSettingsView() }
            row("bell", "Notifications & Alerts") { AlertsSettingsView() }
            row("phone", "Calls") { CallsSettingsView() }
            row("mic.badge.plus", "Siri & Shortcuts") { IntegrationsView() }
            row("bolt", "Battery & Performance") { BatteryView(talk: talk) }
            row("stethoscope", "System Health") { HealthView(talk: talk) }
            row("info.circle", "About LYRA", last: true) { AboutView(talk: talk) }
        }
    }

    private func section<C: View>(_ title: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary).padding(.leading, 4)
            content()
        }
    }

    private func row<D: View>(_ symbol: String, _ title: String, value: String? = nil, last: Bool = false, @ViewBuilder destination: @escaping () -> D) -> some View {
        VStack(spacing: 0) {
            NavigationLink { destination().screenBackground().navigationTitle(title) } label: {
                QuietRowLabel(symbol: symbol, title: title, value: value)
            }
            .buttonStyle(.plain)
            if !last { Hairline().padding(.leading, 40) }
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
            Image(systemName: symbol).font(.body).frame(width: 26).foregroundStyle(tint == .primary ? Theme.accentSoft : tint)
            Text(title).foregroundStyle(tint == .primary ? Theme.ink : tint)
            Spacer()
            if let value { Text(value).font(.subheadline).foregroundStyle(.secondary).lineLimit(1) }
            if chevron { Image(systemName: "chevron.right").font(.footnote).foregroundStyle(.secondary) }
        }
        .padding(.horizontal, 14).padding(.vertical, 14)
        .contentShape(Rectangle())
    }
}

// MARK: - Pages

/// The design's "LYRA Voice" page: installed female voices with previews, speaking style, speed, and which engine
/// is speaking. Voice descriptions are facts (quality and accent), never invented personality traits.
struct VoiceSettingsView: View {
    @Bindable var talk: TalkModel
    @Environment(AppSettings.self) private var settings
    @State private var previewer = VoicePreviewer()
    @State private var membership = MembershipStore.shared
    @State private var walletSheet = false
    @State private var walletFallback = false
    @State private var showAll = false

    private var voices: [VoiceDescriptor] {
        SystemVoiceCatalog.installed()
            .filter { $0.language.hasPrefix("en") && !$0.isNovelty && !$0.isPersonalVoice && (showAll || $0.isFemale) }
            .sorted { (-$0.quality.rawValue, $0.isFemale ? 0 : 1, $0.name) < (-$1.quality.rawValue, $1.isFemale ? 0 : 1, $1.name) }
    }

    private var active: VoiceDescriptor? {
        let id = settings.resolvedVoice().identifier
        return SystemVoiceCatalog.installed().first { $0.identifier == id }
    }

    var body: some View {
        @Bindable var settings = settings
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 14) {
                    Image(systemName: "waveform").font(.system(size: 30, weight: .medium))
                        .foregroundStyle(LinearGradient(colors: [Theme.urgent, Theme.pink, Theme.accentSoft], startPoint: .leading, endPoint: .trailing))
                    VStack(alignment: .leading, spacing: 3) {
                        Text("LYRA Voice").font(.title2.weight(.bold)).foregroundStyle(Theme.ink)
                        Text("Choose how LYRA sounds and speaks.").font(.subheadline).foregroundStyle(.secondary)
                    }
                }

                NicoleCard()

                VStack(spacing: 0) {
                    if voices.isEmpty {
                        Text("No English voices are installed.").font(.callout).foregroundStyle(.secondary).padding(16)
                    }
                    ForEach(Array(voices.enumerated()), id: \.element.identifier) { i, v in
                        VoiceRow(voice: v, selected: active?.identifier == v.identifier, playing: previewer.playing == v.identifier,
                                 select: { settings.voiceIdentifier = v.identifier },
                                 preview: { Task { await previewer.preview(v.identifier, settings: settings) } })
                        if i < voices.count - 1 { Divider().padding(.leading, 58) }
                    }
                }
                .padding(6)
                .surface()
                Toggle("Include male and other voices", isOn: $showAll).font(.subheadline).tint(Theme.accent).padding(.horizontal, 4)

                VStack(spacing: 0) {
                    HStack {
                        Text("Speaking Style").font(.headline).foregroundStyle(Theme.ink)
                        Spacer()
                        Picker("Speaking Style", selection: $settings.speakingStyle) {
                            ForEach(SpeakingStyle.allCases) { Text($0.label).tag($0) }
                        }
                        .labelsHidden()
                        .tint(Theme.accent)
                    }
                    .padding(16)
                    Divider().padding(.leading, 16)
                    VStack(alignment: .leading, spacing: 6) {
                        Text(settings.speakingStyle.detail).font(.caption).foregroundStyle(.secondary)
                        LabeledContent("Speed", value: String(format: "%.2f×", settings.speechRate)).font(.subheadline)
                        Slider(value: $settings.speechRate, in: 0.8...1.2, step: 0.05).tint(Theme.accent)
                    }
                    .padding(16)
                }
                .surface()

                VStack(alignment: .leading, spacing: 8) {
                    Label("Voice engine", systemImage: "cpu").font(.headline).foregroundStyle(Theme.ink)
                    Text("Apple Speech Synthesis, on this device" + (active.map { " · \($0.name), \(VoiceRow.quality($0.quality))" } ?? ""))
                        .font(.callout)
                    if (active?.quality ?? .standard) == .standard {
                        Text("Standard voices sound robotic. For a far more natural voice, download a Premium or Enhanced voice: Settings → Accessibility → Spoken Content → Voices → English. It's free and comes from Apple. LYRA picks it up automatically.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
                .surface()

                VStack(spacing: 0) {
                    Toggle("Hands-free follow-ups", isOn: $settings.handsFreeFollowUps).padding(16)
                    Divider().padding(.leading, 16)
                    Toggle("Show transcript on the voice screen", isOn: $settings.showTranscript).padding(16)
                }
                .tint(Theme.accent)
                .surface()
                Text("With hands-free follow-ups, LYRA listens again after each reply until you stop talking, close the screen or end the conversation (at most 12 turns). She never listens while she is speaking.")
                    .font(.caption).foregroundStyle(.secondary).padding(.horizontal, 4)
            }
            .padding()
        }
        .onChange(of: settings.speechRate) { _, _ in Task { await talk.settingsChanged() } }
        .onChange(of: settings.voiceIdentifier) { _, _ in Task { await talk.settingsChanged() } }
        .onChange(of: settings.speakingStyle) { _, _ in Task { await talk.settingsChanged() } }
        .onDisappear { Task { await previewer.stop() } }
    }
}

/// One voice: name, quality and accent, a check when chosen, and a preview button.
struct VoiceRow: View {
    var voice: VoiceDescriptor
    var selected: Bool
    var playing: Bool
    var select: () -> Void
    var preview: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Button(action: select) {
                HStack(spacing: 12) {
                    Image(systemName: "waveform").font(.title3)
                        .foregroundStyle(LinearGradient(colors: [Theme.urgent.opacity(0.8), Theme.accentSoft], startPoint: .leading, endPoint: .trailing))
                        .frame(width: 34)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(voice.name).font(.headline).foregroundStyle(Theme.ink)
                        Text("\(Self.quality(voice.quality)) · \(Self.accent(voice.language))").font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if selected { Image(systemName: "checkmark.circle.fill").font(.title3).foregroundStyle(Theme.accent) }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Button(action: preview) {
                Image(systemName: playing ? "stop.fill" : "play.fill").font(.footnote)
                    .foregroundStyle(selected ? .white : Theme.accentDeep)
                    .frame(width: 34, height: 34)
                    .background(selected ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(Theme.lavender), in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(playing ? "Stop preview" : "Preview \(voice.name)")
        }
        .padding(.horizontal, 12).padding(.vertical, 12)
        .background(selected ? AnyShapeStyle(Theme.lavender.opacity(0.75)) : AnyShapeStyle(Color.clear),
                    in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .sensoryFeedback(.selection, trigger: selected)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    static func quality(_ q: VoiceDescriptor.Quality) -> String {
        switch q { case .premium: "Premium"; case .enhanced: "Enhanced"; default: "Standard" }
    }

    static func accent(_ language: String) -> String {
        Locale.current.localizedString(forIdentifier: language) ?? language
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
    @AppStorage("you.cardholder") private var cardholderTheme = true
    @AppStorage(LYRALook.key) private var look = LYRALook.executive.rawValue
    @AppStorage("home.background") private var background = "toronto"
    @AppStorage("home.briefing") private var showBriefing = true
    @AppStorage("home.schedule") private var showSchedule = true
    @AppStorage("home.health") private var showHealth = true
    var body: some View {
        @Bindable var settings = settings
        Form {
            Section { TextField("Your name (optional)", text: $settings.preferredName).textContentType(.givenName) } footer: { Text("Used in greetings. Stored on this device only, and kept across restarts and updates.") }
            Section {
                Picker("Look", selection: $look) { ForEach(LYRALook.allCases) { Text($0.name).tag($0.rawValue) } }
                Picker("Home background", selection: $background) { Text("Toronto").tag("toronto"); Text("Minimal").tag("minimal") }
                Toggle("Daily briefing", isOn: $showBriefing)
                Toggle("Today's schedule", isOn: $showSchedule)
                Toggle("Health & focus", isOn: $showHealth)
            } header: { Text("Home") } footer: { Text("Changing the look redraws LYRA.") }
            Section {
                Toggle("Cardholder on You", isOn: $cardholderTheme)
            } footer: { Text("Shows your LYRA cards in a leather cardholder. Turn off to show the membership card on its own.") }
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
    @State private var confirmActivity = false
    @State private var confirmNutrition = false
    var body: some View {
        Form {
            Section {
                Button("End conversation and forget it") { Task { await talk.end() } }
                Button("Clear Sentinel messages") { feed.clear() }
                Button("Delete activity history", role: .destructive) { confirmActivity = true }
                if NutritionStore.shared.hasData, let data = try? NutritionStore.shared.exportData() {
                    ShareLink("Export nutrition", item: NutritionExport(data: data), preview: SharePreview("LYRA nutrition.json"))
                }
                Button("Delete nutrition history", role: .destructive) { confirmNutrition = true }
                Button("Reset all preferences", role: .destructive) { confirmReset = true }
            } footer: {
                Text("The AI runs on this device. Conversations, messages and briefings are kept in memory only and are gone when LYRA closes. Saved on this device and never synced: your preferences, your Insights activity history and your nutrition log (each kept for 400 days).")
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .confirmationDialog("Reset all preferences?", isPresented: $confirmReset) {
            Button("Reset", role: .destructive) { settings.resetAll() }
        } message: { Text("LYRA returns to the welcome screen. Your activity history is kept.") }
        .confirmationDialog("Delete activity history?", isPresented: $confirmActivity) {
            Button("Delete", role: .destructive) { ActivityStore.shared.deleteAll() }
        } message: { Text("Every focus, study and recorded session is removed from Insights. This can't be undone.") }
        .confirmationDialog("Delete nutrition history?", isPresented: $confirmNutrition) {
            Button("Delete", role: .destructive) { NutritionStore.shared.deleteAll() }
        } message: { Text("Every meal, saved food and goal is removed from LYRA. Meals already saved to Apple Health stay there; remove them in the Health app.") }
    }
}

/// The nutrition log as a JSON file for the share sheet (the same format LYRA stores).
struct NutritionExport: Transferable {
    var data: Data
    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .json) { $0.data }.suggestedFileName("LYRA nutrition.json")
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
                Text("LYRA runs Apple’s on-device Foundation Models. Every action passes deterministic security checks and needs your yes if it changes anything. LYRA reads your schedule, adds and completes reminders when you tap to, and opens approved searches in Safari. Weather is the only network feature, and it is off unless you turn it on.")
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

@MainActor @Observable
final class VoicePreviewer {
    private(set) var playing: String?
    private var speaker: SystemSpeaker?

    func preview(_ id: String, settings: AppSettings) async {
        let wasPlaying = playing
        await stop()
        guard wasPlaying != id else { return }
        let s = SystemSpeaker(voiceIdentifier: id, rateScale: settings.speechRate * settings.speakingStyle.rateScale,
                              sentencePause: settings.speakingStyle.sentencePause)
        speaker = s; playing = id
        let name = settings.preferredName.trimmingCharacters(in: .whitespaces)
        _ = await s.speak("Hi\(name.isEmpty ? "" : " \(name)"), I'm LYRA. Your next meeting starts at ten, and you have two reminders due this afternoon.")
        if speaker === s { speaker = nil; playing = nil }
    }

    func stop() async {
        await speaker?.stop()
        speaker = nil; playing = nil
    }
}

/// You → Security & Privacy: what LYRA can see, what it keeps, and the legal pages, in one place.
struct SecurityPrivacyView: View {
    @Bindable var talk: TalkModel
    @Bindable var call: CallModel
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text("LYRA's assistant runs on this device with Apple's on-device model. Conversations aren't sent to a cloud AI and are forgotten when you start a new one. Calendar, Reminders, Health and the microphone are used only after you allow them, and only for what you ask.")
                    .font(.callout).foregroundStyle(Theme.muted).padding(.bottom, 12)
                link("hand.raised", "Permissions", "Calendar, Reminders, Health, microphone, notifications") { PermissionsView(talk: talk, call: call) }
                Hairline().padding(.leading, 40)
                link("lock", "Your Data", "Export or erase what LYRA stores") { PrivacyView(talk: talk) }
                Hairline().padding(.leading, 40)
                link("person.badge.key", "Account & App Lock", "Sign-in, Face ID lock") { AccountView() }
                Hairline().padding(.leading, 40)
                link("doc.text", "Privacy & Legal", "Privacy policy, terms, licences") { LegalCentreView() }
            }
            .padding(.horizontal, 22).padding(.vertical)
        }
    }

    private func link<D: View>(_ symbol: String, _ title: String, _ detail: String, @ViewBuilder _ d: @escaping () -> D) -> some View {
        NavigationLink { d().screenBackground().navigationTitle(title) } label: { QuietRowLabel(symbol: symbol, title: title, detail: detail) }
            .buttonStyle(.plain)
    }
}
