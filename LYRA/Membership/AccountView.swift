import LYRAKit
import SwiftUI
import UniformTypeIdentifiers

/// You → Account. LYRA works fully in local mode: there is no LYRA server, so the account is this device's owner
/// profile. Online sign-in (Sign in with Apple, email) needs services that aren't set up; it is shown as planned,
/// never as a working button.
struct AccountView: View {
    @Environment(AppSettings.self) private var settings
    @State private var store = MembershipStore.shared
    @State private var export: ExportFile?
    @State private var exportError: String?
    @State private var confirmDelete = false
    @State private var deleted = false

    var body: some View {
        @Bindable var settings = settings
        Form {
            Section {
                HStack(spacing: 14) {
                    ZStack {
                        Circle().fill(CardPalette.graphite).overlay(Circle().stroke(CardPalette.bronze.opacity(0.5), lineWidth: 0.8))
                        Text(initials).font(.system(size: 20, weight: .light, design: .serif)).foregroundStyle(CardPalette.metal)
                    }
                    .frame(width: 56, height: 56)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(shownName).font(.headline)
                        Text(store.membership.map { "\($0.tier.edition) · since \($0.memberSince(calendar: .current))" } ?? "Local account on this device")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 4)
                TextField("Your name", text: $settings.preferredName).textContentType(.name)
            } header: { Text("Profile") } footer: { Text("Used in greetings and on your card. Stored on this device only.") }

            Section("Account") {
                nav("LYRA account", "person.badge.key") { AccountServerView() }
                nav("Membership", "wallet.pass") { MembershipView().navigationTitle("Membership") }
                nav("Security", "lock.shield") { SecuritySettingsView().navigationTitle("Security") }
                nav("Notifications", "bell") { AlertsSettingsView().navigationTitle("Notifications & Alerts") }
                nav("Privacy & Legal", "hand.raised") { LegalCentreView().navigationTitle("Privacy & Legal") }
                nav("Help & Support", "questionmark.circle") { SupportCentreView().navigationTitle("Help & Support") }
            }

            Section {
                LabeledContent("Mode", value: "Local only")
                LabeledContent("Sign in with Apple", value: "Planned")
                LabeledContent("Email sign-in and recovery", value: "Planned")
            } header: { Text("Online account") } footer: {
                Text("Everything in LYRA works without an online account. Signing in will need a paid Apple Developer membership (Sign in with Apple) and an authentication service, which aren't set up yet. LYRA will never ask for your Apple Account password.")
            }

            Section {
                Button("Export my data") { Task { await makeExport() } }
                if let exportError { Text(exportError).font(.footnote).foregroundStyle(Theme.amber) }
                Button("Delete my LYRA data…", role: .destructive) { confirmDelete = true }
                if deleted { Label("Deleted from this device", systemImage: "checkmark.circle").foregroundStyle(Theme.positive) }
            } header: { Text("Your data") } footer: {
                Text("The export is a readable JSON file: your membership, preferences and activity history. Passwords, passphrases and pairing codes are never included. Deleting removes everything LYRA keeps on this device and returns it to the welcome screen.")
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .fileExporter(isPresented: Binding(get: { export != nil }, set: { if !$0 { export = nil } }), document: export,
                      contentType: .json, defaultFilename: "LYRA export \(Date().formatted(.iso8601.year().month().day()))") { r in
            if case .failure = r { exportError = "The export couldn't be saved." }
        }
        .confirmationDialog("Delete your LYRA data?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete everything", role: .destructive) { Task { await deleteAll() } }
        } message: {
            Text("Your membership card, preferences, activity history, automations, problem log and saved Wallet setup are removed from this device. A pass already in Apple Wallet stays there until you remove it. This can't be undone.")
        }
    }

    private var shownName: String {
        !settings.displayName.isEmpty ? settings.displayName : store.membership?.name ?? "LYRA owner"
    }

    private var initials: String {
        let parts = shownName.split(separator: " ").prefix(2).compactMap(\.first)
        return parts.isEmpty || shownName == "LYRA owner" ? "L" : String(parts).uppercased()
    }

    private func nav<D: View>(_ title: String, _ symbol: String, @ViewBuilder _ d: @escaping () -> D) -> some View {
        NavigationLink { d().screenBackground() } label: { Label(title, systemImage: symbol) }
    }

    private func makeExport() async {
        guard await DeviceAuth.confirm("Export your LYRA data") == .allowed else { return }
        let d = UserDefaults.standard
        let prefixes = ["preferredName", "voiceIdentifier", "speechRate", "appearance", "handsFree", "showTranscript", "quiet", "maxAlerts",
                        "showSender", "ringUrgent", "speakingStyle", "weather.enabled", "automation.", "proactive", "security.appLock"]
        var prefs: [String: String] = [:]
        for (k, v) in d.dictionaryRepresentation() where prefixes.contains(where: { k.hasPrefix($0) }) && !k.hasSuffix(".unreadable") {
            if let data = v as? Data { prefs[k] = String(data: data, encoding: .utf8) ?? "<\(data.count) bytes>" } else { prefs[k] = "\(v)" }
        }
        do {
            let activity = try String(decoding: ActivityStore.shared.archive.encoded(), as: UTF8.self)
            let nutrition = try String(decoding: NutritionStore.shared.exportData(), as: UTF8.self)
            let e = LYRAExport(exportedAt: Date(), membership: store.membership, preferences: prefs, activityJSON: activity, nutritionJSON: nutrition)
            export = ExportFile(data: try e.encoded()); exportError = nil
        } catch { exportError = "The export couldn't be prepared. Nothing was shared." }
    }

    private func deleteAll() async {
        guard await DeviceAuth.confirm("Delete your LYRA data") == .allowed else { return }
        store.delete()
        ActivityStore.shared.deleteAll()
        NutritionStore.shared.deleteAll()
        FoodLookup.shared.deleteAll()
        HealthLog.shared.clear()
        for k in ["wallet.passTypeIdentifier", "wallet.teamIdentifier", "automation.custom", "telephone.lineOn", "healthkit.enabled", "healthkit.writeMeals", "briefing.includeHealth"] { UserDefaults.standard.removeObject(forKey: k) }
        for k in SafeDefaults.unreadableKeys { UserDefaults.standard.removeObject(forKey: k) }
        #if os(macOS)
        TelephoneService.shared.forgetEverything()
        #endif
        AppLock.shared.enabled = false
        deleted = true
        settings.resetAll()                                    // last: returns to the welcome screen
    }
}

struct ExportFile: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    let data: Data
    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws { data = configuration.file.regularFileContents ?? Data() }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}

struct SecuritySettingsView: View {
    @State private var lock = AppLock.shared
    var body: some View {
        Form {
            Section {
                Toggle("Lock LYRA with \(DeviceAuth.biometryName)", isOn: Binding(get: { lock.enabled }, set: { on in Task { await lock.set(on) } }))
            } footer: { Text("When on, LYRA asks for \(DeviceAuth.biometryName) when it opens and when you come back after more than a minute away. Off by default.") }
            Section("Always protected") {
                LabeledContent("Membership details", value: DeviceAuth.biometryName)
                LabeledContent("Data export and deletion", value: DeviceAuth.biometryName)
                LabeledContent("Actions on your calendar and reminders", value: "Your yes, every time")
            }
            Section("Calls") {
                LabeledContent("LYRA calls (Wi-Fi)", value: "Pairing code, TLS")
                LabeledContent("Telephone line", value: "Spoken passphrase")
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
    }
}

/// Shown over everything while the app lock is engaged.
struct LockScreen: View {
    let lock: AppLock
    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()
            VStack(spacing: 18) {
                Text("LYRA").font(.system(size: 24, design: .serif)).tracking(10).foregroundStyle(Theme.ink)
                Text("LYRA is locked").font(.system(size: 20, design: .serif)).foregroundStyle(Theme.ink)
                Button("Unlock with \(DeviceAuth.biometryName)") { Task { await lock.unlock() } }
                    .buttonStyle(.borderedProminent).tint(Theme.accent)
            }
        }
        .task { await lock.unlock() }
    }
}
