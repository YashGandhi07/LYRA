import LYRAKit
import PassKit
import SwiftUI

/// The front of any card, used in the holder, the detail screen and the editor preview.
struct DeckCardFace: View {
    let card: DeckCard
    let width: CGFloat
    @Environment(AppSettings.self) private var settings
    @State private var holder = CardholderStore.shared
    @State private var store = MembershipStore.shared
    @State private var lock = AppLock.shared

    var body: some View {
        switch card.kind {
        case .membership:
            if let m = store.membership { CardFront(membership: m, revealed: false) } else { CardPlaceholder(name: settings.displayName) }
        case .account:
            PlainCard(colour: card.colour, label: "ACCOUNT", title: settings.displayName.isEmpty ? "Add your name" : settings.displayName,
                      detail: "Your LYRA account", symbol: "person.crop.circle", width: width, texture: card.texture)
        case .security:
            PlainCard(colour: card.colour, label: "SECURITY", title: lock.enabled ? "\(DeviceAuth.biometryName) lock on" : "App lock off",
                      detail: "On-device AI · nothing sent to a cloud AI", symbol: "faceid", width: width, texture: card.texture)
        default:
            if let img = holder.face(card) {
                let shape = RoundedRectangle(cornerRadius: width * 0.055, style: .continuous)
                shape.fill(.black)
                    .overlay { Image(decorative: img, scale: 1).resizable().scaledToFill() }
                    .clipShape(shape)
                    .overlay(alignment: .bottomLeading) {
                        Text(card.title).font(.system(size: width * 0.05, weight: .semibold)).foregroundStyle(.white)
                            .shadow(color: .black.opacity(0.6), radius: 3).padding(width * 0.06)
                    }
            } else {
                PlainCard(colour: card.colour, label: card.bandLabel, title: card.title, detail: detail, symbol: symbol, width: width, texture: card.texture)
            }
        }
    }

    private var detail: String {
        switch card.kind {
        case .payment: return [card.issuer, card.last4 == nil ? nil : "•••• ••••"].compactMap { $0 }.joined(separator: "  ")
        default: return card.issuer ?? (card.kind == .personal ? "Personal card" : card.kind.name)
        }
    }

    private var symbol: String {
        switch card.kind {
        case .payment: "creditcard"; case .student: "graduationcap"; case .club: "person.2"
        case .loyalty: "star.circle"; case .gift: "gift"; default: "sparkle"
        }
    }
}

/// The back of a card. Private details (last four, card number, note) show only when `revealed` (after Face ID).
struct DeckCardBack: View {
    let card: DeckCard
    let width: CGFloat
    var revealed: Bool
    @State private var store = MembershipStore.shared

    var body: some View {
        switch card.kind {
        case .membership:
            if let m = store.membership { CardBack(membership: m, revealed: false) }
            else { PlainCard(colour: card.colour, label: "MEMBERSHIP", title: "No card yet", detail: "Create it in Membership", symbol: "sparkle", width: width) }
        case .account:
            PlainCard(colour: card.colour, label: "ACCOUNT", title: store.membership.map { "Member since \($0.memberSince(calendar: .current))" } ?? "No membership yet",
                      detail: "Card details opens your account", symbol: "info.circle", width: width, texture: card.texture)
        case .security:
            PlainCard(colour: card.colour, label: "SECURITY", title: store.locked ? "Membership card locked" : "Membership card unlocked",
                      detail: "Card details opens Security & privacy", symbol: store.locked ? "lock.fill" : "lock.open", width: width, texture: card.texture)
        default:
            if !card.hasPrivateDetails {
                PlainCard(colour: card.colour, label: card.bandLabel, title: card.isPayment ? "Card profile" : "No details", detail: "Add details in Card details", symbol: "note.text", width: width, texture: card.texture)
            } else if revealed {
                PlainCard(colour: card.colour, label: card.bandLabel, title: privateLine, detail: card.note, symbol: "lock.open", width: width, wrapsTitle: true, texture: card.texture)
            } else {
                PlainCard(colour: card.colour, label: card.bandLabel, title: "Details hidden", detail: "\(DeviceAuth.biometryName) to view", symbol: "lock.fill", width: width, texture: card.texture)
            }
        }
    }

    private var privateLine: String {
        if let l = card.last4 { return "•••• \(l)" }
        if let id = card.identifier { return id }
        return card.note
    }
}

/// Surface finishes, drawn from small tiles made once.
struct CardTextureOverlay: View {
    let texture: CardTexture
    var body: some View {
        switch texture {
        case .matte: Color.clear
        case .leather: Image(decorative: CardTiles.leather, scale: 2).resizable(resizingMode: .tile).blendMode(.overlay).opacity(0.9)
        case .linen: Image(decorative: CardTiles.linen, scale: 2).resizable(resizingMode: .tile).blendMode(.overlay).opacity(0.7)
        case .brushed:
            ZStack {
                Image(decorative: CardTiles.brushed, scale: 2).resizable(resizingMode: .tile).blendMode(.overlay)
                LinearGradient(colors: [.white.opacity(0.18), .clear, .white.opacity(0.10), .clear], startPoint: .topLeading, endPoint: .bottomTrailing).blendMode(.overlay)
            }
        }
    }
}

enum CardTiles {
    private static func tile(_ n: Int, _ f: (Int, Int, inout UInt64) -> UInt8) -> CGImage {
        var px = [UInt8](repeating: 255, count: n * n * 4)
        var seed: UInt64 = 0x2545_F491_4F6C_DD1D
        for y in 0..<n { for x in 0..<n { let v = f(x, y, &seed); let i = (y * n + x) * 4; px[i] = v; px[i + 1] = v; px[i + 2] = v } }
        let ctx = CGContext(data: &px, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        return ctx.makeImage()!
    }
    private static func next(_ s: inout UInt64) -> Int { s = s &* 6364136223846793005 &+ 1442695040888963407; return Int(s >> 56) }

    /// Pebbled: soft cells from a coarse random field.
    static let leather: CGImage = {
        var field = [Int](repeating: 0, count: 16 * 16); var s: UInt64 = 7
        for i in field.indices { field[i] = next(&s) }
        return tile(128) { x, y, seed in
            let cx = x / 8, cy = y / 8, fx = x % 8, fy = y % 8
            let edge = min(min(fx, 7 - fx), min(fy, 7 - fy))
            let base = 110 + field[(cy % 16) * 16 + cx % 16] / 12 + edge * 6
            return UInt8(min(200, base + next(&seed) % 8))
        }
    }()
    static let linen: CGImage = tile(64) { x, y, seed in UInt8(118 + ((x % 3 == 0) ? 14 : 0) + ((y % 3 == 0) ? 12 : 0) + next(&seed) % 10) }
    static let brushed: CGImage = {
        var rows = [Int](repeating: 0, count: 128); var s: UInt64 = 3
        for i in rows.indices { rows[i] = next(&s) % 30 }
        return tile(128) { _, y, seed in UInt8(112 + rows[y] + next(&seed) % 4) }
    }()
}

/// One card, with its details behind Face ID, editing, ordering and deletion. Payment card profiles say plainly
/// that they can't pay and point to Apple Wallet.
struct CardDetailView: View {
    let cardID: String
    @State private var holder = CardholderStore.shared
    @State private var revealed = false
    @State private var editing = false
    @State private var confirmDelete = false
    @State private var problem: String?
    @Environment(\.dismiss) private var dismiss

    private var card: DeckCard? { holder.allCards.first { $0.id == cardID } }

    var body: some View {
        if let card {
            List {
                Section {
                    DeckCardFace(card: card, width: 320).frame(height: 320 / HolderGeometry.cardAspect)
                        .frame(maxWidth: .infinity).listRowBackground(Color.clear)
                        .accessibilityLabel("\(card.title), \(card.kind.name)")
                }
                Section("Card") {
                    LabeledContent("Type", value: card.kind.name)
                    if let i = card.issuer { LabeledContent(card.isPayment ? "Bank" : "Issuer", value: i) }
                    if let n = card.network { LabeledContent("Network", value: n.name) }
                    if let f = card.funding { LabeledContent("Card type", value: f.name) }
                    if card.hasPrivateDetails {
                        if revealed {
                            if let l = card.last4 { LabeledContent("Last four", value: l) }
                            if let id = card.identifier { LabeledContent("Number", value: id).textSelection(.enabled) }
                            if !card.note.isEmpty { LabeledContent("Note", value: card.note) }
                            Button("Hide details") { revealed = false }
                        } else {
                            Button { Task { revealed = await DeviceAuth.confirm("View the details on \(card.title)") == .allowed } } label: {
                                Label("Show details with \(DeviceAuth.biometryName)", systemImage: "faceid")
                            }
                        }
                    }
                }
                if card.isPayment {
                    Section {
                        Button { PKPassLibrary().openPaymentSetup() } label: { Label("Open Apple Wallet", systemImage: "wallet.pass") }
                    } header: { Text("Paying") } footer: {
                        Text("This is a card profile, not a payment card. LYRA keeps only the bank, network, type, nickname and last four digits, encrypted on this device, and can't make payments. To pay with this card, add it to Apple Wallet.")
                    }
                } else if !card.isBuiltIn {
                    Section { EmptyView() } footer: {
                        Text("Stored encrypted on this device only. Not sent to LYRA's account server or used by the assistant.")
                    }
                }
                Section {
                    if !card.isBuiltIn { Button("Edit card") { editing = true } }
                    Button("Move to front") { holder.bring(card.id, toFront: true) }
                    if !card.isBuiltIn { Button("Delete card", role: .destructive) { confirmDelete = true } }
                }
            }
            .navigationTitle(card.title)
            .onDisappear { revealed = false }
            .sheet(isPresented: $editing) { NavigationStack { CardEditorView(card: card) } }
            .confirmationDialog("Delete \(card.title)?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Delete card", role: .destructive) { problem = holder.delete(card.id); if problem == nil { dismiss() } }
            } message: { Text("The card and its picture are deleted from this device.") }
            .alert("Card", isPresented: .init(get: { problem != nil }, set: { if !$0 { problem = nil } })) { Button("OK", role: .cancel) {} } message: { Text(problem ?? "") }
        } else {
            ContentUnavailableView("Card deleted", systemImage: "creditcard")
        }
    }
}
