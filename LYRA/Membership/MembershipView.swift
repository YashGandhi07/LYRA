import LYRAKit
import SwiftUI
import UniformTypeIdentifiers
#if os(iOS)
import PassKit
import UIKit
#else
import AppKit
#endif

/// You → Membership. Laid out like a premium card-management app: a dark stage with the card stack, then a raised
/// panel with four actions, a weekly summary and the details. The card-app controls map to real LYRA functions:
/// lock the card, show details (Face ID), the daily limit on calls from LYRA, and hold-to-reveal the membership
/// number. No money, balances or spending.
struct MembershipView: View {
    @State private var store = MembershipStore.shared
    @Environment(ActivityStore.self) private var activity
    @State private var flipped = false
    @State private var revealed = false
    @State private var creating = false
    @State private var showDetails = false
    @State private var walletSheet = false
    @State private var limitSheet = false
    @State private var codeSheet = false
    @State private var authMessage: String?
    @State private var renaming = false
    @State private var newName = ""
    @State private var lockTick = 0

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                if let m = store.membership {
                    stage(m)
                    VStack(spacing: 16) {
                        actions(m)
                        if let authMessage { Text(authMessage).font(.footnote).foregroundStyle(Theme.amber) }
                        FocusSummaryCard(records: activity.records, isSample: activity.isSample)
                        status(m)
                        devices
                        security
                        help
                    }
                    .padding(.top, 22).padding(.bottom, 110)
                    .background(UnevenRoundedRectangle(topLeadingRadius: 30, topTrailingRadius: 30, style: .continuous).fill(Theme.card).ignoresSafeArea(edges: .bottom))
                } else {
                    empty
                }
            }
        }
        .background(CardPalette.graphite.ignoresSafeArea())
        .navigationTitle("Membership")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            if store.membership != nil {
                ToolbarItem(placement: .primaryAction) {
                    Button { walletSheet = true } label: { Image(systemName: "wallet.pass") }.accessibilityLabel("Apple Wallet")
                }
            }
        }
        .sheet(isPresented: $creating) { CreateMembershipSheet(store: store).presentationDetents([.medium, .large]) }
        .sheet(isPresented: $walletSheet) {
            if let m = store.membership { WalletSheet(membership: m, locked: store.locked).presentationDetents([.large]) }
        }
        .sheet(isPresented: $limitSheet) { CallLimitSheet().presentationDetents([.height(430)]).presentationCornerRadius(30) }
        .sheet(isPresented: $codeSheet) {
            if let m = store.membership { MembershipCodeSheet(membership: m).presentationDetents([.height(380)]).presentationCornerRadius(30) }
        }
        .alert("Rename card", isPresented: $renaming) {
            TextField("Name on the card", text: $newName)
            Button("Cancel", role: .cancel) {}
            Button("Save") { authMessage = store.rename(newName)?.message }
        } message: { Text("A Wallet pass already added keeps the old name until you prepare and sign it again.") }
        .sensoryFeedback(.impact(weight: .heavy), trigger: lockTick)
        .onDisappear { revealed = false }                            // details hide again when you leave
        #if DEBUG
        .task {                                                     // screenshots only: -debugSheet limit|code|locked
            switch UserDefaults.standard.string(forKey: "debugSheet") {
            case "locked": store.lock()
            case "back": store.debugUnlock(); flipped = true
            case "limit", "code", "none": store.debugUnlock(); if UserDefaults.standard.string(forKey: "debugSheet") == "limit" { limitSheet = true } else if UserDefaults.standard.string(forKey: "debugSheet") == "code" { codeSheet = true }
            default: break
            }
        }
        #endif
    }

    // MARK: Stage

    private func stage(_ m: Membership) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            ZStack {
                // The cards behind, as in a wallet: depth only, not separate cards.
                ForEach([2, 1], id: \.self) { i in
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .fill(LinearGradient(colors: [Color(white: 0.16), Color(white: 0.09)], startPoint: .top, endPoint: .bottom))
                        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(.white.opacity(0.06), lineWidth: 0.8))
                        .aspectRatio(1.586, contentMode: .fit)
                        .scaleEffect(1 - CGFloat(i) * 0.05)
                        .offset(y: CGFloat(-i) * 11)
                        .opacity(1 - Double(i) * 0.3)
                }
                MembershipCardView(membership: m, revealed: revealed && !store.locked, locked: store.locked, flipped: $flipped)
            }
            .padding(.horizontal, 22).padding(.top, 26)
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("\(m.tier.title) card").font(.headline).foregroundStyle(.white)
                    Text("Digital · LYR-•••-\(m.id.raw.suffix(1))\(store.locked ? " · Locked" : "")")
                        .font(.caption).foregroundStyle(.white.opacity(0.6))
                }
                Spacer()
                HStack(spacing: 5) {
                    Capsule().fill(.white.opacity(flipped ? 0.35 : 0.95)).frame(width: flipped ? 6 : 16, height: 5)
                    Capsule().fill(.white.opacity(flipped ? 0.95 : 0.35)).frame(width: flipped ? 16 : 6, height: 5)
                }
                .animation(.spring(response: 0.4), value: flipped)
                .accessibilityLabel(flipped ? "Back of card" : "Front of card")
            }
            .padding(.horizontal, 26).padding(.bottom, 24)
        }
    }

    private var empty: some View {
        VStack(spacing: 18) {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(CardPalette.bronze.opacity(0.5), style: StrokeStyle(lineWidth: 1, dash: [6, 5]))
                .aspectRatio(1.586, contentMode: .fit)
                .overlay(VStack(spacing: 10) {
                    StarMark().fill(CardPalette.metal).frame(width: 34, height: 34)
                    Text("LYRA MEMBERSHIP").font(.caption.weight(.medium)).tracking(2).foregroundStyle(CardPalette.champagne.opacity(0.8))
                })
                .padding(.horizontal, 22).padding(.top, 26)
            if let p = store.problem { Text(p).font(.footnote).foregroundStyle(Theme.amber).padding(.horizontal) }
            Text("Your membership card is created on this device. It has your name, a membership number made just for you, and the date you joined. It is not a payment card.")
                .font(.callout).foregroundStyle(.white.opacity(0.7)).multilineTextAlignment(.center).padding(.horizontal, 28)
            Button { creating = true } label: {
                Label("Create your membership", systemImage: "sparkles").frame(maxWidth: .infinity).padding(.vertical, 6)
            }
            .buttonStyle(.borderedProminent).tint(CardPalette.bronze).padding(.horizontal, 28)
        }
        .padding(.bottom, 40)
    }

    // MARK: Panel

    private func actions(_ m: Membership) -> some View {
        HStack(spacing: 0) {
            action(store.locked ? "lock.open" : "lock", store.locked ? "Unlock" : "Lock", filled: store.locked) { Task { await toggleLock() } }
            action(revealed ? "eye.slash" : "eye", revealed ? "Hide" : "Details", disabled: store.locked) { Task { await toggleReveal() } }
            action("slider.horizontal.3", "Calls") { limitSheet = true }
            action("number", "Code", disabled: store.locked) { codeSheet = true }
        }
        .padding(.horizontal, 12)
    }

    private func action(_ symbol: String, _ title: String, filled: Bool = false, disabled: Bool = false, _ run: @escaping () -> Void) -> some View {
        Button(action: run) {
            VStack(spacing: 7) {
                Image(systemName: symbol).font(.system(size: 17, weight: .medium))
                    .foregroundStyle(filled ? CardPalette.graphite : CardPalette.champagne)
                    .frame(width: 54, height: 54)
                    .background(Circle().fill(filled ? CardPalette.champagne : CardPalette.graphite)
                        .overlay(Circle().stroke(CardPalette.bronze.opacity(0.45), lineWidth: 0.8)))
                Text(title).font(.caption).foregroundStyle(.primary)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .opacity(disabled ? 0.4 : 1)
    }

    private func status(_ m: Membership) -> some View {
        card("Membership") {
            line("Status", store.locked ? "Locked" : (m.revoked ? "Wallet pass voided" : "Active"),
                 accent: store.locked || m.revoked ? Theme.amber : Theme.positive)
            line("Edition", m.tier.edition)
            line("Member since", m.createdAt.formatted(date: .long, time: .omitted))
            line("Verification", "Device owner (\(DeviceAuth.biometryName))")
            DisclosureGroup(isExpanded: $showDetails) {
                VStack(spacing: 10) {
                    line("Membership number", revealed ? m.id.description : "Hidden")
                    line("Wallet serial", revealed ? String(m.passSerial.prefix(12)) + "…" : "Hidden")
                    line("Created", m.createdAt.formatted(date: .abbreviated, time: .shortened))
                    line("Card revision", "\(m.passRevision)")
                    if !revealed {
                        Button("Show with \(DeviceAuth.biometryName)") { Task { await toggleReveal() } }.font(.callout).disabled(store.locked)
                    } else {
                        Button("Rename card") { newName = m.name; renaming = true }.font(.callout)
                    }
                }
                .padding(.top, 8)
            } label: { Text("View card details").font(.callout) }
            .tint(CardPalette.champagne)
        }
    }

    private var devices: some View {
        card("Connected devices") {
            #if os(iOS)
            line("This iPhone", "Holds your card")
            line("Mac for LYRA calls", LYRACallClient.shared.isPaired ? "Paired" : "Not paired")
            #else
            line("This Mac", "Holds your card")
            #endif
            Text("Your card lives only on this device. Nothing is uploaded or synced.").font(.caption).foregroundStyle(.secondary)
        }
    }

    private var security: some View {
        card("Security") {
            line("Card details", "Need \(DeviceAuth.biometryName)")
            line("Wallet barcode", "Membership number only")
            NavigationLink { SecuritySettingsView().screenBackground().navigationTitle("Security") } label: {
                HStack { Text("LYRA lock and security"); Spacer(); Image(systemName: "chevron.right").foregroundStyle(.tertiary) }
            }
            .buttonStyle(.plain)
        }
    }

    private var help: some View {
        card("Help") {
            NavigationLink { SupportCentreView(start: "support-membership").screenBackground().navigationTitle("Membership and Wallet") } label: {
                HStack { Text("Membership and Apple Wallet help"); Spacer(); Image(systemName: "chevron.right").foregroundStyle(.tertiary) }
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: Helpers

    private func toggleLock() async {
        if store.locked {
            if case .unavailable(let why) = await store.unlock() { authMessage = why } else { authMessage = nil }
        } else {
            withAnimation(.easeInOut(duration: 0.3)) { store.lock(); revealed = false }
            authMessage = nil
        }
        lockTick += 1
    }

    private func toggleReveal() async {
        if revealed { withAnimation { revealed = false }; return }
        switch await DeviceAuth.confirm("Show your membership details") {
        case .allowed: withAnimation { revealed = true; authMessage = nil }
        case .cancelled: authMessage = nil
        case .unavailable(let why): authMessage = why
        }
    }

    private func card<C: View>(_ title: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title.uppercased()).font(.caption.weight(.semibold)).tracking(1.2).foregroundStyle(.secondary)
            content()
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Theme.background.opacity(0.6)))
        .padding(.horizontal)
    }

    private func line(_ label: String, _ value: String, accent: Color? = nil) -> some View {
        HStack {
            Text(label).foregroundStyle(.secondary)
            Spacer()
            Text(value).foregroundStyle(accent ?? .primary).multilineTextAlignment(.trailing)
        }
        .font(.callout)
    }
}

/// "Focus this week": the reference app's monthly-spend card, rebuilt for real productivity data. The figures come
/// from LYRAKit's ProductivityReport (the same numbers as Insights); with no records it says so instead of showing 0%.
struct FocusSummaryCard: View {
    let records: [ActivityRecord]
    let isSample: Bool
    private var goal: Int { ProductivityTargets(dailyWorkMinutes: UserDefaults.standard.object(forKey: "insights.dailyMinutes") as? Int ?? 120).dailyWorkMinutes * 7 }

    var body: some View {
        let r = ProductivityReport(range: .week, records: records, reminders: [], events: [], isTracking: !records.isEmpty, now: Date(), calendar: .current)
        let done = r.workMinutes, total = Double(goal)
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Focus · last 7 days\(isSample ? " (sample)" : "")").font(.caption).foregroundStyle(.secondary)
                    Text(Self.hm(done)).font(.system(size: 30, weight: .semibold, design: .rounded)).contentTransition(.numericText())
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 3) {
                    Text("Goal").font(.caption).foregroundStyle(.secondary)
                    Text(Self.hm(total)).font(.callout.weight(.semibold))
                }
            }
            if done == 0 {
                Text("No focus, study or deep work recorded in the last 7 days. Start a focus session from Automations or Insights.")
                    .font(.footnote).foregroundStyle(.secondary)
            } else {
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(.secondary.opacity(0.2))
                        Capsule().fill(CardPalette.champagne).frame(width: g.size.width * min(1, done / max(total, 1)))
                    }
                }
                .frame(height: 7)
                Text(done >= total ? "Goal reached" : "\(Self.hm(total - done)) to go · rolling 7 days").font(.caption).foregroundStyle(.secondary)
                ForEach(r.breakdown.filter { $0.kind.isWorkTime && $0.minutes > 0 }) { s in
                    HStack {
                        Image(systemName: icon(s.kind)).frame(width: 22).foregroundStyle(CardPalette.bronze)
                        Text(s.kind.label)
                        Spacer()
                        Text(Self.hm(s.minutes)).monospacedDigit()
                        Text("\(Int((s.minutes / done * 100).rounded()))%").font(.caption).foregroundStyle(.secondary).frame(width: 40, alignment: .trailing)
                    }
                    .font(.callout)
                }
            }
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Theme.background.opacity(0.6)))
        .padding(.horizontal)
        .accessibilityElement(children: .combine)
    }

    private func icon(_ k: ActivityKind) -> String {
        switch k { case .study: "book"; case .deepWork: "brain.head.profile"; default: "scope" }
    }

    static func hm(_ minutes: Double) -> String {
        let m = Int(minutes.rounded()); return m >= 60 ? "\(m / 60)h \(m % 60)m" : "\(m)m"
    }
}

/// The reference app's "monthly limit" sheet, for something real: the most calls LYRA may place in a day.
struct CallLimitSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var value: Double = 3
    @State private var saved = false
    private let presets = [1, 2, 3, 5]

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Daily call limit").font(.title3.weight(.semibold))
                Text("The most calls LYRA may make to you in a day. Quiet hours and \"stop calling me\" still apply.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            Text("\(Int(value)) \(Int(value) == 1 ? "call" : "calls")").font(.system(size: 40, weight: .semibold, design: .rounded))
                .frame(maxWidth: .infinity).contentTransition(.numericText()).animation(.snappy, value: value)
            Slider(value: $value, in: 1...5, step: 1).tint(CardPalette.champagne)
                .accessibilityValue("\(Int(value)) calls a day")
            HStack(spacing: 8) {
                ForEach(presets, id: \.self) { p in
                    Button("\(p)") { withAnimation(.snappy) { value = Double(p) } }
                        .font(.callout.weight(.medium)).frame(maxWidth: .infinity).padding(.vertical, 9)
                        .background(Capsule().fill(Int(value) == p ? CardPalette.champagne : Color.secondary.opacity(0.15)))
                        .foregroundStyle(Int(value) == p ? CardPalette.graphite : .primary)
                        .buttonStyle(.plain)
                }
            }
            Button {
                Self.save(Int(value)); saved = true
                Task { try? await Task.sleep(for: .seconds(0.6)); dismiss() }
            } label: {
                HStack(spacing: 6) { if saved { Image(systemName: "checkmark") }; Text(saved ? "Saved" : "Save limit") }.frame(maxWidth: .infinity).padding(.vertical, 8)
            }
            .buttonStyle(.borderedProminent).tint(CardPalette.graphite)
        }
        .padding(24)
        .sensoryFeedback(.selection, trigger: value)
        .sensoryFeedback(.success, trigger: saved)
        .onAppear { value = Double(Self.current) }
    }

    static var current: Int {
        #if os(iOS)
        ProactiveCaller.shared.settings.maxCallsPerDay
        #else
        PhoneCallStore.settings.maxCallsPerDay
        #endif
    }

    static func save(_ n: Int) {
        #if os(iOS)
        ProactiveCaller.shared.update { $0.maxCallsPerDay = n }
        #else
        var s = PhoneCallStore.settings; s.maxCallsPerDay = n; PhoneCallStore.settings = s
        #endif
    }
}

/// The reference app's PIN sheet, for the membership number: hold to see it, after Face ID. LYRA never asks for it.
struct MembershipCodeSheet: View {
    let membership: Membership
    @State private var authorised = false
    @State private var holding = false
    @State private var message: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Membership number").font(.title3.weight(.semibold))
                Text("Hold the button to see it. Nobody from LYRA will ever ask you for it.").font(.footnote).foregroundStyle(.secondary)
            }
            let groups = [String(membership.id.raw.prefix(5)), String(membership.id.raw.dropFirst(5).prefix(5)), String(membership.id.raw.suffix(1))]
            HStack(spacing: 10) {
                Text("LYR").font(.system(.title3, design: .monospaced)).foregroundStyle(.secondary)
                ForEach(groups, id: \.self) { g in
                    Text(holding ? g : String(repeating: "•", count: g.count))
                        .font(.system(.title3, design: .monospaced).weight(.semibold))
                        .frame(maxWidth: .infinity).padding(.vertical, 14)
                        .background(RoundedRectangle(cornerRadius: 12).fill(Color.secondary.opacity(0.15)))
                        .contentTransition(.opacity)
                }
            }
            .animation(.easeOut(duration: 0.15), value: holding)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(holding ? membership.id.description : "Membership number hidden")
            if let message { Text(message).font(.footnote).foregroundStyle(Theme.amber) }
            Label(authorised ? "Hold to reveal" : "Unlock with \(DeviceAuth.biometryName)", systemImage: authorised ? "hand.tap" : "faceid")
                .font(.callout.weight(.semibold)).foregroundStyle(.white)
                .frame(maxWidth: .infinity).padding(.vertical, 15)
                .background(Capsule().fill(CardPalette.graphite))
                .scaleEffect(holding ? 0.97 : 1)
                .onTapGesture { if !authorised { Task { await authorise() } } }
                .onLongPressGesture(minimumDuration: 0.25, maximumDistance: 40, perform: {}, onPressingChanged: { pressing in
                    guard authorised else { return }
                    holding = pressing
                })
                .accessibilityAddTraits(.isButton)
                .accessibilityAction(named: "Reveal for 5 seconds") {
                    guard authorised else { Task { await authorise() }; return }
                    holding = true
                    Task { try? await Task.sleep(for: .seconds(5)); holding = false }
                }
        }
        .padding(24)
        .sensoryFeedback(.impact(weight: .light), trigger: holding)
        .onDisappear { holding = false; authorised = false }
    }

    private func authorise() async {
        switch await DeviceAuth.confirm("Show your membership number") {
        case .allowed: authorised = true; message = nil
        case .cancelled: break
        case .unavailable(let why): message = why
        }
    }
}

struct CreateMembershipSheet: View {
    let store: MembershipStore
    @Environment(\.dismiss) private var dismiss
    @Environment(AppSettings.self) private var settings
    @State private var name = ""
    @State private var error: String?
    @State private var done = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name on the card", text: $name).textContentType(.name)
                        #if os(iOS)
                        .textInputAutocapitalization(.words)
                        #endif
                } footer: {
                    Text("Your card is the Founder Edition: the first membership on this device. LYRA makes a membership number just for you and records today's date. Saved on this device only.")
                }
                if let error { Text(error).foregroundStyle(Theme.amber) }
                if done { Label("Membership created", systemImage: "checkmark.seal.fill").foregroundStyle(Theme.positive) }
            }
            .formStyle(.grouped)
            .navigationTitle("New membership")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Create") {
                        if let e = store.create(name: name) { error = e; return }
                        withAnimation { done = true }
                        Task { try? await Task.sleep(for: .seconds(0.7)); dismiss() }
                    }
                    .disabled(done || name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .sensoryFeedback(.success, trigger: done)
            .onAppear { if name.isEmpty { name = settings.displayName } }
        }
    }
}

/// Apple Wallet. A real pass must be signed with a Pass Type ID certificate from a paid Apple Developer account.
/// LYRA prepares the pass contents; the owner signs them on the Mac (`scripts/wallet/sign-pass.sh`), so the private
/// key never enters the app or the repository; the signed pass is then added here or by opening it.
struct WalletSheet: View {
    let membership: Membership
    var locked = false
    @Environment(\.dismiss) private var dismiss
    @AppStorage("wallet.passTypeIdentifier") private var passType = ""
    @AppStorage("wallet.teamIdentifier") private var team = ""
    @State private var exportFolder: PassFolder?
    @State private var importing = false
    @State private var message: String?
    #if os(iOS)
    @State private var pendingPass: PKPass?
    #endif

    private var identity: WalletPass.Identity? { WalletPass.Identity(passTypeIdentifier: passType, teamIdentifier: team) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text("Apple Wallet shows your LYRA card with its artwork, name, edition, membership number and a QR code holding only that number. On iOS 27 and later it uses the full-size poster design; earlier versions show the standard design. Wallet can't show the card's 3D tilt or flip animation.")
                        .font(.callout)
                }
                #if os(iOS)
                Section("Add to Apple Wallet") {
                    if let pendingPass {
                        AddPassButton { present(pendingPass) }.frame(height: 48)
                    } else {
                        Button("Choose a signed pass (.pkpass)") { importing = true }
                    }
                    if let message { Text(message).font(.footnote).foregroundStyle(Theme.amber) }
                }
                #endif
                Section {
                    TextField("Pass Type ID (pass.…)", text: $passType)
                        #if os(iOS)
                        .textInputAutocapitalization(.never)
                        #endif
                        .autocorrectionDisabled()
                    TextField("Team ID (10 characters)", text: $team).autocorrectionDisabled()
                    Button("Prepare pass for signing") { prepare() }.disabled(identity == nil || locked)
                } header: { Text("Signing setup") } footer: {
                    Text("Needs a paid Apple Developer account, a Pass Type ID and its certificate. Neither identifier is secret. The certificate and its private key stay on your Mac.")
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Apple Wallet")
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .fileExporter(isPresented: Binding(get: { exportFolder != nil }, set: { if !$0 { exportFolder = nil } }),
                          document: exportFolder, contentType: .folder, defaultFilename: "LYRA.pass") { r in
                if case .failure = r { message = "The pass contents couldn't be saved." }
            }
            #if os(iOS)
            .fileImporter(isPresented: $importing, allowedContentTypes: [UTType("com.apple.pkpass") ?? .data]) { r in importPass(r) }
            #endif
        }
    }

    @MainActor private func prepare() {
        guard let identity else { return }
        do {
            var files = try PassArtwork.images()
            files["pass.json"] = try WalletPass.passJSON(membership, identity: identity, calendar: .current)
            exportFolder = PassFolder(files: files)
        } catch { message = "The pass couldn't be prepared." }
    }

    #if os(iOS)
    private func importPass(_ r: Result<URL, Error>) {
        guard case .success(let url) = r else { return }
        let ok = url.startAccessingSecurityScopedResource(); defer { if ok { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url) else { message = "The file couldn't be read."; return }
        // PKPass checks the signature and certificate chain: an unsigned or tampered pass is refused here.
        guard let pass = try? PKPass(data: data) else { message = "This pass isn't validly signed, so Wallet won't accept it."; return }
        guard pass.serialNumber == membership.passSerial else { message = "This pass belongs to a different membership."; return }
        pendingPass = pass; message = nil
    }

    private func present(_ pass: PKPass) {
        guard PKAddPassesViewController.canAddPasses(), let vc = PKAddPassesViewController(pass: pass),
              let root = UIApplication.shared.connectedScenes.compactMap({ ($0 as? UIWindowScene)?.keyWindow }).first?.rootViewController else {
            message = "Wallet isn't available on this device."; return
        }
        var top = root; while let p = top.presentedViewController { top = p }
        top.present(vc, animated: true)
    }
    #endif
}

#if os(iOS)
/// Apple's own Add to Apple Wallet button.
struct AddPassButton: UIViewRepresentable {
    let action: () -> Void
    func makeCoordinator() -> Coordinator { Coordinator(action) }
    func makeUIView(context: Context) -> PKAddPassButton {
        let b = PKAddPassButton(addPassButtonStyle: .black)
        b.addTarget(context.coordinator, action: #selector(Coordinator.tap), for: .touchUpInside)
        return b
    }
    func updateUIView(_ v: PKAddPassButton, context: Context) {}
    final class Coordinator: NSObject {
        let action: () -> Void
        init(_ a: @escaping () -> Void) { action = a }
        @objc func tap() { action() }
    }
}
#endif

/// The unsigned pass folder (pass.json and images) handed to the signing script.
struct PassFolder: FileDocument {
    static var readableContentTypes: [UTType] { [.folder] }
    let files: [String: Data]
    init(files: [String: Data]) { self.files = files }
    init(configuration: ReadConfiguration) throws { throw CocoaError(.fileReadUnsupportedScheme) }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(directoryWithFileWrappers: files.mapValues { FileWrapper(regularFileWithContents: $0) })
    }
}

/// Wallet images rendered from the same artwork as the in-app card (icon, logo, thumbnail at 1x, 2x and 3x).
@MainActor enum PassArtwork {
    static func images() throws -> [String: Data] {
        var out: [String: Data] = [:]
        let icon = ZStack { CardPalette.graphite; StarMark().fill(CardPalette.metal).padding(6) }
        let logo = Text("LYRA").font(.system(size: 28, weight: .light, design: .serif)).tracking(7).foregroundStyle(CardPalette.metal)
        let thumb = ZStack { RoundedRectangle(cornerRadius: 14).fill(CardPalette.graphite); StarMark().fill(CardPalette.metal).padding(20) }
        for (scale, suffix) in [(1.0, ""), (2.0, "@2x"), (3.0, "@3x")] {
            out["icon\(suffix).png"] = try png(icon.frame(width: 29, height: 29), scale)
            out["logo\(suffix).png"] = try png(logo.frame(width: 160, height: 50, alignment: .leading), scale)
            out["thumbnail\(suffix).png"] = try png(thumb.frame(width: 90, height: 90), scale)
        }
        return out
    }

    private static func png(_ v: some View, _ scale: CGFloat) throws -> Data {
        let r = ImageRenderer(content: v); r.scale = scale
        #if os(iOS)
        guard let d = r.uiImage?.pngData() else { throw CocoaError(.fileWriteUnknown) }
        return d
        #else
        guard let cg = r.cgImage else { throw CocoaError(.fileWriteUnknown) }
        let rep = NSBitmapImageRep(cgImage: cg)
        guard let d = rep.representation(using: .png, properties: [:]) else { throw CocoaError(.fileWriteUnknown) }
        return d
        #endif
    }
}
