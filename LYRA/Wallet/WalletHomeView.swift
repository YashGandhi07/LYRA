import LYRAKit
import PhotosUI
import SwiftUI

// Wallet tab and Wallet Studio from the final design. The cardholder pictures are the owner's private imported
// images (never bundled or committed); cards are encrypted on this device and open only after Face ID.

struct WalletHomeView: View {
    @Environment(TalkModel.self) private var talk
    @Environment(CallModel.self) private var call
    @State private var holder = CardholderStore.shared
    @State private var membership = MembershipStore.shared
    @State private var selected: DeckCard?
    @State private var editing: DeckCard?
    @State private var adding = false
    @State private var details = false
    @State private var detailCard: DeckCard?
    @State private var walletSheet = false

    var body: some View {
        StonePage {
            StoneTitle(text: "Wallet")
            CardholderView(selected: $selected, onEdit: { editing = $0 })
                .zIndex(1)
            HStack(spacing: 12) {
                StoneSecondaryButton(title: "Card details", symbol: "info.circle", outlined: true) {
                    if let c = selected { detailCard = c } else { details = true }   // the card that's out, else Membership
                }
                Button { adding = true } label: {
                    Label("Add card", systemImage: "plus").font(.system(size: 16)).foregroundStyle(.white)
                        .frame(maxWidth: .infinity, minHeight: 44).background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.accent))
                }
                .buttonStyle(.plain)
                .disabled(holder.allCards.count >= CardholderState.maxCards)
            }
            StoneCard {
                NavigationLink { WalletStudioDesignsScreen() } label: {
                    HStack(spacing: 14) {
                        Group {
                            if let img = holder.image(holder.design) { Image(decorative: img, scale: 1).resizable().scaledToFill() } else { Theme.control }
                        }
                        .frame(width: 52, height: 34).clipShape(RoundedRectangle(cornerRadius: 4))
                        Text("Wallet Studio").font(.system(size: 16))
                        Spacer()
                        Image(systemName: "chevron.right").font(.system(size: 14, weight: .medium))
                    }
                    .foregroundStyle(Theme.ink).padding(.horizontal, 14).padding(.vertical, 9)
                }
                .buttonStyle(.plain)
                StoneDivider()
                NavigationLink { PaymentsScreen() } label: { StoneRow(symbol: "list.bullet.rectangle", title: "Payments") }.buttonStyle(.plain)
                StoneDivider()
                NavigationLink { WalletStudioView().screenBackground() } label: { StoneRow(symbol: "graduationcap", title: "Manage cards") }.buttonStyle(.plain)
                StoneDivider()
                Button {
                    if membership.membership != nil { walletSheet = true } else { details = true }
                } label: { StoneRow(symbol: "wallet.bifold", title: "Open Apple Wallet") }.buttonStyle(.plain)
            }
        }
        .sheet(item: $editing) { c in NavigationStack { CardEditorView(card: c) } }
        .sheet(isPresented: $adding) { NavigationStack { CardEditorView(card: nil) } }
        .navigationDestination(isPresented: $details) { MembershipView() }
        .navigationDestination(item: $detailCard) { c in
            switch c.kind {
            case .account: AccountView().screenBackground().navigationTitle("Account")
            case .security: SecurityPrivacyView(talk: talk, call: call).screenBackground().navigationTitle("Security & privacy")
            case let k where !k.isBuiltIn: CardDetailView(cardID: c.id)
            default: MembershipView()
            }
        }
        .sheet(isPresented: $walletSheet) { if let m = membership.membership { WalletSheet(membership: m) } }
    }
}

/// Choose the cardholder design; nothing changes until "Apply design", and switching never touches saved cards.
struct WalletStudioDesignsScreen: View {
    @State private var holder = CardholderStore.shared
    @State private var choice: String?
    @State private var importItem: PhotosPickerItem?
    @State private var problem: String?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        StonePage(back: true) {
            StoneTitle(text: "Wallet Studio", subtitle: "Choose a wallet design for your cards.")
            ForEach(holder.state.designs) { d in
                let on = (choice ?? holder.design.id) == d.id
                Button { choice = d.id } label: {
                    ZStack(alignment: .topTrailing) {
                        Group {
                            if let img = holder.holderImage(d) ?? holder.image(d) { Image(decorative: img, scale: 1).resizable().scaledToFit() }
                            else { Theme.control }
                        }
                        .frame(maxWidth: .infinity).frame(height: 150).padding(18)
                        Image(systemName: on ? "checkmark.circle.fill" : "circle").font(.system(size: 28, weight: .light))
                            .foregroundStyle(on ? Theme.accent : Theme.ink.opacity(0.35)).padding(12)
                    }
                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(on ? Theme.background : Theme.card))
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(on ? Theme.ink.opacity(0.25) : .clear))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(d.name + (on ? ", selected" : ""))
            }
            Label("Switching does not change saved cards.", systemImage: "info.circle").font(.system(size: 15)).foregroundStyle(Theme.ink)
                .frame(maxWidth: .infinity)
            StonePrimaryButton(title: "Apply design") { if let c = choice { holder.select(c) }; dismiss() }
            PhotosPicker(selection: $importItem, matching: .images) {
                Text("Import your own").font(.system(size: 17, design: .serif)).underline().foregroundStyle(Theme.ink).frame(maxWidth: .infinity)
            }
            if let problem { Text(problem).font(.callout).foregroundStyle(Theme.urgent) }
        }
        .onChange(of: importItem) { _, item in
            guard let item else { return }
            Task {
                let data = try? await item.loadTransferable(type: Data.self); importItem = nil
                if let data { problem = holder.importDesign(data); if problem == nil { choice = holder.design.id } } else { problem = "That picture couldn't be opened." }
            }
        }
    }
}

// MARK: - LYRA

/// The assistant's home: greeting, the voice waveform, the microphone, typing, today's briefing and past chats.
struct AssistantHomeView: View {
    @Bindable var talk: TalkModel
    @Bindable var briefing: BriefingModel
    @Environment(AppSettings.self) private var settings
    @Environment(AppRouter.self) private var router
    @State private var draft = ""
    @State private var chatOpen = false

    var body: some View {
        StonePage {
            Text("Ready when\nyou are\(firstName.isEmpty ? "" : ", \(firstName)").")
                .font(.system(size: 38, weight: .regular, design: .serif)).multilineTextAlignment(.center).foregroundStyle(Theme.ink)
                .frame(maxWidth: .infinity).padding(.top, 18)
            WaveformBars().frame(height: 80).padding(.vertical, 10)
            Button { router.openVoice(listen: true) } label: {
                Image(systemName: "mic").font(.system(size: 38, weight: .light)).foregroundStyle(.white)
                    .frame(width: 104, height: 104).background(Circle().fill(Theme.accent.opacity(0.85)))
            }
            .buttonStyle(.plain).frame(maxWidth: .infinity)
            .accessibilityLabel("Talk to LYRA")
            HStack(spacing: 12) {
                Image(systemName: "pencil").foregroundStyle(Theme.ink)
                TextField("Type a message…", text: $draft).onSubmit(sendTyped).submitLabel(.send)
            }
            .padding(.horizontal, 16).frame(height: 46)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.card))
            .padding(.top, 14)
            StoneCard {
                NavigationLink { BriefingView(model: briefing) } label: { StoneRow(symbol: "calendar", title: "Daily briefing") }.buttonStyle(.plain)
                StoneDivider()
                Button { chatOpen = true } label: { StoneRow(symbol: "clock.arrow.circlepath", title: "Recent conversations") }.buttonStyle(.plain)
            }
            if let why = talk.availabilityMessage { Label(why, systemImage: "exclamationmark.triangle").font(.footnote).foregroundStyle(Theme.amber) }
        }
        .navigationDestination(isPresented: $chatOpen) { ConversationScreen(model: talk, presented: false) }
    }
    private var firstName: String { settings.displayName.split(separator: " ").first.map(String.init) ?? "" }
    private func sendTyped() {
        let t = draft.trimmingCharacters(in: .whitespacesAndNewlines); guard !t.isEmpty else { return }
        draft = ""; chatOpen = true
        Task { await talk.send(t) }
    }
}

/// The design's voice waveform: thin forest-green bars, tallest in the middle. Decorative, so it's still and hidden
/// from VoiceOver (the live level shows on the voice screen while LYRA listens or speaks).
struct WaveformBars: View {
    var body: some View {
        GeometryReader { g in
            let n = 41, w = g.size.width / CGFloat(n)
            HStack(alignment: .center, spacing: 0) {
                ForEach(0..<n, id: \.self) { i in
                    let x = Double(i - n / 2) / Double(n / 2)
                    let h = max(0.06, exp(-x * x * 3.2) * (0.55 + 0.45 * abs(sin(Double(i) * 1.7))))
                    Capsule().fill(Theme.accent.opacity(0.8)).frame(width: max(1.5, w * 0.35), height: g.size.height * h).frame(width: w)
                }
            }
            .frame(maxHeight: .infinity)
        }
        .accessibilityHidden(true)
    }
}

extension DeckCard: @retroactive Hashable { public func hash(into h: inout Hasher) { h.combine(id) } }
