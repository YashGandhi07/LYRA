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
            let picture = holder.holderImage(design)
            // Transparent pictures (LYRA's designs, lifted imports) sit straight on the page with their own shadow;
            // an opaque picture keeps its rounded frame.
            let transparent = picture.map { ![.none, .noneSkipFirst, .noneSkipLast].contains($0.alphaInfo) } ?? false
            let shape = RoundedRectangle(cornerRadius: transparent ? 0 : 20, style: .continuous)
            ZStack(alignment: .topLeading) {
                photo(picture, W, H)
                    .clipShape(shape)
                    .shadow(color: .black.opacity(transparent ? 0.26 : 0), radius: 9, x: 0, y: 7)
                    .onTapGesture { putBack() }
                    .accessibilityHidden(true)
                // Back to front: each card, the contact shadow where it enters its slot, then that slot's leather
                // (the whole picture, cut at the lip), so every card is covered by its own slot.
                ForEach(Array(cards.enumerated()), id: \.element.id) { i, card in
                    let isSel = selected?.id == card.id
                    let lifted = isSel && phase != .resting
                    let lip = g.lip(index: i, of: cards.count) * H
                    let shadowH = max(5, H * 0.016)
                    cardView(card, width: cw, height: ch, presented: isSel && phase == .presented)
                        .frame(width: cw, height: ch)
                        .shadow(color: .black.opacity(lifted ? 0.36 : 0.0), radius: lifted ? 14 : 0, y: lifted ? 9 : 0)
                        .scaleEffect(isSel && phase == .presented ? 1.04 : 1)
                        .offset(x: g.cardLeft * W + (isSel ? drag.width : 0), y: y(card, i, cards.count, g, H, ch))
                        .zIndex(isSel && (phase == .presented || phase == .clearFront) ? 1000 : Double(i * 3 + 1))
                        .onTapGesture { tap(card) }
                        .gesture(isSel && phase == .presented ? presentedDrag(cards) : nil)
                        .contextMenu { if interactive { menu(card) } }
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(label(card, selected: isSel))
                        .accessibilityHint(isSel ? "Double-tap to flip. Swipe down to put it back." : "Double-tap to pull it out.")
                        .accessibilityAddTraits(.isButton)
                        .accessibilityAction(named: "Put back") { putBack() }
                        .accessibilityAction(named: "Move to front") { holder.bring(card.id, toFront: true) }
                    // Contact shadow: the slot's lip shades the card just above it.
                    LinearGradient(colors: [.clear, .black.opacity(0.38)], startPoint: .top, endPoint: .bottom)
                        .frame(width: cw, height: shadowH)
                        .offset(x: g.cardLeft * W, y: lip - shadowH)
                        .opacity(isSel && phase != .resting ? 0 : 1)
                        .zIndex(Double(i * 3 + 2)).allowsHitTesting(false)
                    slotFront(picture, W, H, lip: lip, shape: shape)
                        .zIndex(Double(i * 3 + 3))
                }
                if cards.isEmpty { slotFront(picture, W, H, lip: g.pocketLine * H, shape: shape).zIndex(1) }
            }
            .frame(width: W, height: H, alignment: .topLeading)
        }
        .aspectRatio(g.aspect, contentMode: .fit)
        .allowsHitTesting(interactive)
        .sensoryFeedback(.impact(weight: .medium, intensity: 0.7), trigger: phase == .presented)
        .sensoryFeedback(.impact(weight: .light), trigger: flipped)
        .sensoryFeedback(.impact(weight: .light, intensity: 0.5), trigger: selected == nil)   // seated back in its slot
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

    /// One slot's leather: the picture below the lip, over the card in that slot.
    private func slotFront(_ picture: CGImage?, _ W: CGFloat, _ H: CGFloat, lip: CGFloat, shape: RoundedRectangle) -> some View {
        photo(picture, W, H)
            .mask(alignment: .top) { VStack(spacing: 0) { Color.clear.frame(height: lip); Color.black } }
            .clipShape(shape)
            .contentShape(Rectangle().offset(y: lip))
            .onTapGesture { putBack() }
            .accessibilityHidden(true)
    }

    private func y(_ card: DeckCard, _ i: Int, _ n: Int, _ g: HolderGeometry, _ H: CGFloat, _ ch: CGFloat) -> CGFloat {
        guard selected?.id == card.id else { return g.cardTop(index: i, of: n) * H }
        switch phase {
        case .resting: return g.cardTop(index: i, of: n) * H
        case .clearBehind, .clearFront: return g.clearTop(index: i, of: n) * H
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

    private func face(_ c: DeckCard, width: CGFloat) -> some View { DeckCardFace(card: c, width: width) }

    private func back(_ c: DeckCard, width: CGFloat) -> some View { DeckCardBack(card: c, width: width, revealed: noteOpen == c.id) }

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
        if showingBack, !c.isBuiltIn, c.hasPrivateDetails, noteOpen != c.id {
            Task {
                if await DeviceAuth.confirm("View the details on \(c.title)") == .allowed { noteOpen = c.id; turnCard() }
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
            // Fine material grain (one shared tile).
            Image(decorative: CardGrain.tile, scale: 2).resizable(resizingMode: .tile).opacity(0.5).blendMode(.overlay)
            LinearGradient(colors: [.white.opacity(0.09), .white.opacity(0.0)], startPoint: .top, endPoint: .init(x: 0.5, y: 0.3))
            // Edges: a lit top bevel and a darker lower edge, as on a real card's thickness.
            shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.28), .white.opacity(0.04), .black.opacity(0.45)], startPoint: .top, endPoint: .bottom), lineWidth: 0.9)
        }
        .clipShape(shape)
        .background(shape.fill(.black.opacity(0.55)).offset(y: max(1, width * 0.004)))   // the card's thickness
        .allowsHitTesting(false)
    }
}

/// A small tile of soft noise, made once, for the cards' material grain.
enum CardGrain {
    static let tile: CGImage = {
        let n = 96
        var px = [UInt8](repeating: 0, count: n * n * 4)
        var seed: UInt64 = 0x9E37_79B9_7F4A_7C15
        for i in 0..<(n * n) {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            let v = UInt8(118 + Int(seed >> 58) % 20)
            px[i * 4] = v; px[i * 4 + 1] = v; px[i * 4 + 2] = v; px[i * 4 + 3] = 255
        }
        let ctx = CGContext(data: &px, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        return ctx.makeImage()!
    }()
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
    var texture: CardTexture? = nil
    var body: some View {
        let (r, g, b) = colour.rgb
        let shape = RoundedRectangle(cornerRadius: width * 0.055, style: .continuous)
        let ink = colour == .stone ? Color(red: 0.16, green: 0.15, blue: 0.13) : CardPalette.champagne
        shape.fill(Color(red: r, green: g, blue: b))
            .overlay { CardTextureOverlay(texture: texture ?? .matte).clipShape(shape) }
            .overlay { LinearGradient(colors: [.white.opacity(0.05), .black.opacity(0.18)], startPoint: .top, endPoint: .bottom).clipShape(shape) }
            // The label sits in the top band, the only part showing while the card stands in a slot.
            .overlay(alignment: .topLeading) {
                Text(label).font(.system(size: width * 0.034, weight: .medium)).tracking(1.6).foregroundStyle(ink.opacity(0.85))
                    .padding(.leading, width * 0.07).padding(.top, width * 0.02)
            }
            .overlay(alignment: .bottomLeading) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.system(size: width * (wrapsTitle ? 0.045 : 0.06), weight: .medium)).foregroundStyle(ink)
                        .lineLimit(wrapsTitle ? 4 : 1).minimumScaleFactor(0.7)
                    if !detail.isEmpty {
                        Text(detail).font(.system(size: width * 0.04)).foregroundStyle(ink.opacity(0.7)).lineLimit(1).minimumScaleFactor(0.7)
                    }
                }
                .padding(.horizontal, width * 0.07).padding(.bottom, width * 0.065)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.trailing, width * 0.12)
            }
            .overlay(alignment: .bottomTrailing) {
                Image(systemName: symbol).font(.system(size: width * 0.06, weight: .light)).foregroundStyle(ink.opacity(0.75)).padding(width * 0.07)
            }
    }
}
