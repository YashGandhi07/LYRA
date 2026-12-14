import LYRAKit
import SwiftUI
import UniformTypeIdentifiers
#if os(iOS)
import PassKit
import UIKit
#else
import AppKit
#endif

/// You → Membership. The card, its status and details, Wallet, sharing and help. Every enabled control does
/// something real; things that need setup LYRA doesn't have yet say so instead of pretending.
struct MembershipView: View {
    @State private var store = MembershipStore.shared
    @State private var flipped = false
    @State private var revealed = false
    @State private var creating = false
    @State private var showDetails = false
    @State private var walletSheet = false
    @State private var authMessage: String?
    @State private var renaming = false
    @State private var newName = ""

    var body: some View {
        ScrollView {
            VStack(spacing: 22) {
                if let m = store.membership {
                    MembershipCardView(membership: m, revealed: revealed, flipped: $flipped)
                        .padding(.horizontal, 22).padding(.top, 8)
                    Text("Tap to flip · drag to tilt").font(.caption).foregroundStyle(.secondary)
                    actions(m)
                    if let authMessage { Text(authMessage).font(.footnote).foregroundStyle(Theme.amber) }
                    status(m)
                    devices
                    security
                    help
                } else {
                    empty
                }
            }
            .padding(.bottom, 30)
        }
        .screenBackground()
        .sheet(isPresented: $creating) { CreateMembershipSheet(store: store).presentationDetents([.medium, .large]) }
        .sheet(isPresented: $walletSheet) {
            if let m = store.membership { WalletSheet(membership: m).presentationDetents([.large]) }
        }
        .alert("Rename card", isPresented: $renaming) {
            TextField("Name on the card", text: $newName)
            Button("Cancel", role: .cancel) {}
            Button("Save") { authMessage = store.rename(newName)?.message }
        } message: { Text("A Wallet pass already added keeps the old name until you prepare and sign it again.") }
        .onDisappear { revealed = false }                            // details hide again when you leave
    }

    // MARK: Sections

    private var empty: some View {
        VStack(spacing: 18) {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(CardPalette.bronze.opacity(0.5), style: StrokeStyle(lineWidth: 1, dash: [6, 5]))
                .aspectRatio(1.586, contentMode: .fit)
                .overlay(VStack(spacing: 10) {
                    StarMark().fill(CardPalette.metal).frame(width: 34, height: 34)
                    Text("LYRA MEMBERSHIP").font(.caption.weight(.medium)).tracking(2).foregroundStyle(CardPalette.champagne.opacity(0.8))
                })
                .padding(.horizontal, 22).padding(.top, 8)
            if let p = store.problem { Text(p).font(.footnote).foregroundStyle(Theme.amber).padding(.horizontal) }
            Text("Your membership card is created on this device. It has your name, a membership number made just for you, and the date you joined. It is not a payment card.")
                .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center).padding(.horizontal, 28)
            Button { creating = true } label: {
                Label("Create your membership", systemImage: "sparkles").frame(maxWidth: .infinity).padding(.vertical, 6)
            }
            .buttonStyle(.borderedProminent).tint(CardPalette.bronze).padding(.horizontal, 28)
        }
    }

    private func actions(_ m: Membership) -> some View {
        HStack(spacing: 0) {
            action(revealed ? "eye.slash" : "faceid", revealed ? "Hide" : "Details") { Task { await toggleReveal() } }
            action("arrow.triangle.2.circlepath", "Flip") {
                withAnimation(.spring(response: 0.6, dampingFraction: 0.82)) { flipped.toggle() }
            }
            action("wallet.pass", "Wallet") { walletSheet = true }
            ShareLink(item: "I'm a LYRA \(m.tier.title) member since \(m.memberSince(calendar: .current)).") {
                actionLabel("square.and.arrow.up", "Share")
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 12)
    }

    private func action(_ symbol: String, _ title: String, _ run: @escaping () -> Void) -> some View {
        Button(action: run) { actionLabel(symbol, title) }.buttonStyle(.plain)
    }

    private func actionLabel(_ symbol: String, _ title: String) -> some View {
        VStack(spacing: 7) {
            Image(systemName: symbol).font(.system(size: 18, weight: .medium)).foregroundStyle(CardPalette.champagne)
                .frame(width: 54, height: 54)
                .background(Circle().fill(CardPalette.graphite).overlay(Circle().stroke(CardPalette.bronze.opacity(0.45), lineWidth: 0.8)))
            Text(title).font(.caption).foregroundStyle(.primary)
        }
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
    }

    private func status(_ m: Membership) -> some View {
        card("Membership") {
            line("Status", m.revoked ? "Wallet pass voided" : "Active", accent: m.revoked ? Theme.amber : Theme.positive)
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
                        Button("Show with \(DeviceAuth.biometryName)") { Task { await toggleReveal() } }.font(.callout)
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
        .surface()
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
                    Button("Prepare pass for signing") { prepare() }.disabled(identity == nil)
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
