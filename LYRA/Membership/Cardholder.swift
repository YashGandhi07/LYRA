import LYRAKit
import SwiftUI

// The cardholder on You: a photographed holder (LYRA's original designs, or the owner's private imported artwork)
// with live cards standing in its pocket. The picture is drawn twice: once behind the cards and once, cut at the
// pocket lip, in front of them, so the cards really sit inside the pocket.
//
// Pulling a card out is two moves, as with a real holder: it slides up from behind the lip until it clears the
// pocket, then comes forward and settles in front. Putting it back reverses that. Tap a presented card to flip it,
// swipe sideways for the next card, swipe down (or tap the holder) to put it back. Nothing moves at rest; with
// Reduce Motion the moves become fades.

struct CardholderView: View {
    @Binding var selected: DeckCard?
    /// For previews in Wallet Studio: a design being adjusted, drawn without interaction.
    var previewDesign: HolderDesign?
    var onEdit: ((DeckCard) -> Void)?

    @Environment(AppSettings.self) private var settings
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var holder = CardholderStore.shared
    @State private var store = MembershipStore.shared
    @State private var lock = AppLock.shared
    @State private var phase: Phase = .resting
    @State private var flipped = false
    @State private var turn: Double = 0
    @State private var drag: CGSize = .zero
    @State private var noteOpen: String?
    @State private var busy = false

    enum Phase { case resting, clearBehind, clearFront, presented }

    private var interactive: Bool { previewDesign == nil }

    var body: some View {
        let design = previewDesign ?? holder.design
        let g = design.geometry
        let cards = holder.cards
        GeometryReader { geo in
            let W = geo.size.width, H = W / g.aspect
            let cw = g.cardWidth * W, ch = g.cardHeight * H
            let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
            ZStack(alignment: .topLeading) {
                photo(holder.backImage(design), W, H)
                    .clipShape(shape)
                    .onTapGesture { putBack() }
                    .accessibilityHidden(true)
                ForEach(Array(cards.enumerated()), id: \.element.id) { i, card in
                    let isSel = selected?.id == card.id
                    let lifted = isSel && phase != .resting
                    cardView(card, width: cw, height: ch, presented: isSel && phase == .presented)
                        .frame(width: cw, height: ch)
                        .shadow(color: .black.opacity(lifted ? 0.38 : 0.22), radius: lifted ? 14 : 2.5, y: lifted ? 8 : 1)
                        .scaleEffect(isSel && phase == .presented ? 1.04 : 1)
                        .offset(x: g.cardLeft * W + (isSel ? drag.width : 0), y: y(card, i, cards.count, g, H, ch))
                        .zIndex(isSel && (phase == .presented || phase == .clearFront) ? 100 : Double(i))
                        .onTapGesture { tap(card) }
                        .gesture(isSel && phase == .presented ? presentedDrag(cards) : nil)
                        .contextMenu { if interactive { menu(card) } }
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(label(card, selected: isSel))
                        .accessibilityHint(isSel ? "Double-tap to flip." : "Double-tap to pull it out.")
                        .accessibilityAddTraits(.isButton)
                        .accessibilityAction(named: "Put back") { putBack() }
                        .accessibilityAction(named: "Move to front") { holder.bring(card.id, toFront: true) }
                }
                // Occlusion where the cards go into the pocket.
                LinearGradient(colors: [.clear, .black.opacity(0.32)], startPoint: .top, endPoint: .bottom)
                    .frame(width: cw, height: max(6, H * 0.018))
                    .offset(x: g.cardLeft * W, y: g.pocketLine * H - max(6, H * 0.018))
                    .zIndex(60).allowsHitTesting(false)
                photo(holder.image(design), W, H)
                    .mask(alignment: .top) { VStack(spacing: 0) { Color.clear.frame(height: g.pocketLine * H); Color.black } }
                    .clipShape(shape)
                    .contentShape(Rectangle().offset(y: g.pocketLine * H))
                    .onTapGesture { putBack() }
                    .zIndex(70)
                    .accessibilityHidden(true)
            }
            .frame(width: W, height: H, alignment: .topLeading)
        }
        .aspectRatio(g.aspect, contentMode: .fit)
        .allowsHitTesting(interactive)
        .sensoryFeedback(.impact(weight: .medium, intensity: 0.7), trigger: phase == .presented)
        .sensoryFeedback(.impact(weight: .light), trigger: flipped)
        .onChange(of: selected?.id) { _, id in if id == nil { phase = .resting; flipped = false; drag = .zero } }
        .onAppear { if selected != nil { phase = .presented } }   // a card chosen before the view appeared (screenshots)
        .onDisappear { selected = nil; phase = .resting; flipped = false; noteOpen = nil }
    }

    // MARK: Layout

    @ViewBuilder private func photo(_ img: CGImage?, _ W: CGFloat, _ H: CGFloat) -> some View {
        if let img {
            Image(decorative: img, scale: 1).resizable().interpolation(.high).frame(width: W, height: H)
        } else {
            Rectangle().fill(Theme.panel).frame(width: W, height: H)
        }
    }

    private func y(_ card: DeckCard, _ i: Int, _ n: Int, _ g: HolderGeometry, _ H: CGFloat, _ ch: CGFloat) -> CGFloat {
        guard selected?.id == card.id else { return g.cardTop(index: i, of: n) * H }
        switch phase {
        case .resting: return g.cardTop(index: i, of: n) * H
        case .clearBehind, .clearFront: return g.clearTop * H
        case .presented: return (H - ch) / 2 + H * 0.05 + max(0, drag.height)
        }
    }

    // MARK: Cards

    @ViewBuilder private func cardView(_ c: DeckCard, width: CGFloat, height: CGFloat, presented: Bool) -> some View {
        let showBack = presented && flipped
        ZStack {
            face(c, width: width).opacity(showBack ? 0 : 1)
            back(c, width: width).opacity(showBack ? 1 : 0)
        }
        .overlay { CardSheen(width: width) }
        .rotation3DEffect(.degrees(presented ? turn : 0), axis: (0, 1, 0), perspective: 0.5)
    }

    @ViewBuilder private func face(_ c: DeckCard, width: CGFloat) -> some View {
        switch c.kind {
        case .membership:
            if let m = store.membership { CardFront(membership: m, revealed: false) } else { CardPlaceholder(name: settings.displayName) }
        case .account:
            PlainCard(colour: c.colour, label: "ACCOUNT", title: settings.displayName.isEmpty ? "Add your name" : settings.displayName,
                      detail: "Your LYRA account", symbol: "person.crop.circle", width: width)
        case .security:
            PlainCard(colour: c.colour, label: "SECURITY", title: lock.enabled ? "\(DeviceAuth.biometryName) lock on" : "App lock off",
                      detail: "On-device AI · nothing sent to a cloud AI", symbol: "faceid", width: width)
        case .personal:
            if let img = holder.face(c) {
                RoundedRectangle(cornerRadius: width * 0.055, style: .continuous).fill(.black)
                    .overlay { Image(decorative: img, scale: 1).resizable().scaledToFill() }
                    .clipShape(RoundedRectangle(cornerRadius: width * 0.055, style: .continuous))
                    .overlay(alignment: .bottomLeading) {
                        Text(c.title).font(.system(size: width * 0.05, weight: .semibold)).foregroundStyle(.white)
                            .shadow(color: .black.opacity(0.6), radius: 3).padding(width * 0.06)
                    }
            } else {
                PlainCard(colour: c.colour, label: c.subtitle.isEmpty ? "PERSONAL" : c.subtitle.uppercased(), title: c.title,
                          detail: "Personal card · not a payment card", symbol: "sparkle", width: width)
            }
        }
    }

    @ViewBuilder private func back(_ c: DeckCard, width: CGFloat) -> some View {
        switch c.kind {
        case .membership:
            // The number stays hidden here; revealing it needs Face ID in Membership.
            if let m = store.membership { CardBack(membership: m, revealed: false) }
            else { PlainCard(colour: c.colour, label: "MEMBERSHIP", title: "No card yet", detail: "Create it in Membership", symbol: "sparkle", width: width) }
        case .account:
            PlainCard(colour: c.colour, label: "ACCOUNT", title: store.membership.map { "Member since \($0.memberSince(calendar: .current))" } ?? "No membership yet",
                      detail: "Card details opens your account", symbol: "info.circle", width: width)
        case .security:
            PlainCard(colour: c.colour, label: "SECURITY", title: store.locked ? "Membership card locked" : "Membership card unlocked",
                      detail: "Card details opens Security & privacy", symbol: store.locked ? "lock.fill" : "lock.open", width: width)
        case .personal:
            if c.note.isEmpty {
                PlainCard(colour: c.colour, label: "NOTE", title: "No note", detail: "Add one in Wallet Studio", symbol: "note.text", width: width)
            } else if noteOpen == c.id {
                PlainCard(colour: c.colour, label: "PRIVATE NOTE", title: c.note, detail: "", symbol: "lock.open", width: width, wrapsTitle: true)
            } else {
                PlainCard(colour: c.colour, label: "PRIVATE NOTE", title: "Hidden", detail: "\(DeviceAuth.biometryName) to view", symbol: "lock.fill", width: width)
            }
        }
    }

    @ViewBuilder private func menu(_ c: DeckCard) -> some View {
        Button { holder.bring(c.id, toFront: true) } label: { Label("Move to front", systemImage: "square.3.layers.3d.top.filled") }
        Button { holder.bring(c.id, toFront: false) } label: { Label("Move to back", systemImage: "square.3.layers.3d.bottom.filled") }
        if let onEdit { Button { onEdit(c) } label: { Label("Customize card", systemImage: "paintbrush") } }
    }

    private func label(_ c: DeckCard, selected: Bool) -> String {
        let name = "\(c.title) card"
        if !selected { return name + ", in the holder" }
        return name + (flipped ? ", back, pulled out" : ", pulled out")
    }

    // MARK: Interaction

    private func tap(_ c: DeckCard) {
        guard interactive, !busy else { return }
        if selected?.id == c.id { if phase == .presented { flip(c) } }
        else if selected != nil { putBack() }
        else { pull(c) }
    }

    private func pull(_ c: DeckCard) {
        flipped = false; turn = 0; noteOpen = nil
        if reduceMotion { withAnimation(.easeInOut(duration: 0.2)) { selected = c; phase = .presented }; return }
        busy = true
        selected = c; phase = .resting
        withAnimation(.easeOut(duration: 0.26)) { phase = .clearBehind } completion: {
            phase = .clearFront
            withAnimation(.spring(response: 0.42, dampingFraction: 0.84)) { phase = .presented } completion: { busy = false }
        }
    }

    private func putBack() {
        guard interactive, selected != nil, !busy else { return }
        noteOpen = nil
        if reduceMotion {
            withAnimation(.easeInOut(duration: 0.2)) { flipped = false; phase = .resting; drag = .zero } completion: { selected = nil }
            return
        }
        busy = true
        withAnimation(.easeIn(duration: 0.22)) { flipped = false; turn = 0; drag = .zero; phase = .clearFront } completion: {
            phase = .clearBehind
            withAnimation(.spring(response: 0.38, dampingFraction: 0.9)) { phase = .resting } completion: { selected = nil; busy = false }
        }
    }

    private func flip(_ c: DeckCard) {
        let showingBack = !flipped
        if showingBack, c.kind == .personal, !c.note.isEmpty, noteOpen != c.id {
            Task {
                if await DeviceAuth.confirm("View the private note on \(c.title)") == .allowed { noteOpen = c.id; turnCard() }
            }
            return
        }
        if !showingBack { noteOpen = nil }
        turnCard()
    }

    /// Edge-on at 90°, swap faces out of sight, turn the other side in: never mirrored.
    private func turnCard() {
        guard !reduceMotion else { withAnimation(.easeInOut(duration: 0.2)) { flipped.toggle() }; return }
        withAnimation(.easeIn(duration: 0.15)) { turn = 90 } completion: {
            flipped.toggle(); turn = -90
            withAnimation(.easeOut(duration: 0.22)) { turn = 0 }
        }
    }

    private func presentedDrag(_ cards: [DeckCard]) -> some Gesture {
        DragGesture(minimumDistance: 10)
            .onChanged { v in drag = CGSize(width: v.translation.width * 0.6, height: max(0, v.translation.height)) }
            .onEnded { v in
                let dx = v.translation.width, dy = v.translation.height
                if dy > 70 || v.predictedEndTranslation.height > 160 { putBack(); return }
                if abs(dx) > 70, let cur = selected, let i = cards.firstIndex(where: { $0.id == cur.id }), cards.count > 1 {
                    let next = cards[(i + (dx < 0 ? 1 : cards.count - 1)) % cards.count]
                    flipped = false; turn = 0; noteOpen = nil
                    withAnimation(.spring(response: 0.4, dampingFraction: 0.86)) { drag = .zero; selected = next; phase = .presented }
                    return
                }
                withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) { drag = .zero }
            }
    }
}

/// The soft light a studio key puts on a matte card: a faint highlight along the top edge, fading down.
private struct CardSheen: View {
    var width: CGFloat
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: width * 0.055, style: .continuous)
        ZStack {
            LinearGradient(colors: [.white.opacity(0.10), .white.opacity(0.0)], startPoint: .top, endPoint: .init(x: 0.5, y: 0.35))
            shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.22), .white.opacity(0.03)], startPoint: .top, endPoint: .bottom), lineWidth: 0.7)
        }
        .clipShape(shape)
        .allowsHitTesting(false)
    }
}

/// A plain leather card: a small label, a title, one line of detail.
struct PlainCard: View {
    var colour: CardColour
    var label: String
    var title: String
    var detail: String
    var symbol: String
    var width: CGFloat
    var wrapsTitle = false
    var body: some View {
        let (r, g, b) = colour.rgb
        let shape = RoundedRectangle(cornerRadius: width * 0.055, style: .continuous)
        let ink = colour == .stone ? Color(red: 0.16, green: 0.15, blue: 0.13) : CardPalette.champagne
        shape.fill(Color(red: r, green: g, blue: b))
            .overlay { LinearGradient(colors: [.white.opacity(0.05), .black.opacity(0.18)], startPoint: .top, endPoint: .bottom).clipShape(shape) }
            .overlay(alignment: .bottomLeading) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(label).font(.system(size: width * 0.038, weight: .medium)).tracking(1.4).foregroundStyle(ink.opacity(0.75))
                    Text(title).font(.system(size: width * (wrapsTitle ? 0.045 : 0.06), weight: .medium)).foregroundStyle(ink)
                        .lineLimit(wrapsTitle ? 4 : 1).minimumScaleFactor(0.7)
                    if !detail.isEmpty {
                        Text(detail).font(.system(size: width * 0.04)).foregroundStyle(ink.opacity(0.7)).lineLimit(1).minimumScaleFactor(0.7)
                    }
                }
                .padding(width * 0.07)
            }
            .overlay(alignment: .topTrailing) {
                Image(systemName: symbol).font(.system(size: width * 0.065, weight: .light)).foregroundStyle(ink.opacity(0.8)).padding(width * 0.07)
            }
    }
}
