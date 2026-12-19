import LYRAKit
import SwiftUI

// The owner's optional personal theme for You: a leather cardholder with LYRA's own cards in its pocket. Original
// artwork drawn in code: black pebbled leather, a stitched pocket, and a woven lower panel in an abstract basket
// weave. No lettering or monogram on the holder, and no third-party marks. The cards are LYRA's: the membership
// card, an account card and a security card. None of them is a payment or third-party card.
//
// Each card can be pulled out of the pocket, flipped and put back. Nothing animates at rest; motion happens only
// while the user interacts, and Reduce Motion replaces the flip and slide with a fade.

enum HolderCard: Int, CaseIterable, Identifiable {
    case membership, account, security
    var id: Int { rawValue }
    var title: String { switch self { case .membership: "Membership card"; case .account: "Account card"; case .security: "Security card" } }
    /// The card's leather colour, from the reference: black, olive, taupe.
    var colour: Color {
        switch self {
        case .membership: Color(red: 0.098, green: 0.110, blue: 0.122)
        case .account: Color(red: 0.290, green: 0.275, blue: 0.235)
        case .security: Color(red: 0.424, green: 0.361, blue: 0.325)
        }
    }
}

struct CardholderView: View {
    @Binding var selected: HolderCard?
    @Environment(AppSettings.self) private var settings
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var store = MembershipStore.shared
    @State private var lock = AppLock.shared
    @State private var flipped = false
    @State private var drag: CGFloat = 0
    @State private var turn: Double = 0

    var body: some View {
        GeometryReader { g in
            let w = min(g.size.width * 0.78, 300), h = w * 0.84
            let cardW = w * 0.84, cardH = cardW / 1.586
            let holderTop = g.size.height - h
            ZStack(alignment: .topLeading) {
                // Back panel of the holder, visible at the sides above the pocket.
                HolderLeather(seed: 7).frame(width: w, height: h * 0.87)
                    .clipShape(UnevenRoundedRectangle(topLeadingRadius: w * 0.05, bottomLeadingRadius: w * 0.07, bottomTrailingRadius: w * 0.07, topTrailingRadius: w * 0.05, style: .continuous))
                    .offset(x: (g.size.width - w) / 2, y: holderTop + h * 0.13)
                // The cards, back to front. A pulled card rises out above the pocket.
                ForEach(HolderCard.allCases) { c in
                    let resting = holderTop + h * (-0.17 + 0.10 * Double(c.rawValue))
                    let pulled = holderTop + h * 0.30 - cardH - 10 + max(0, drag)
                    face(c, width: cardW)
                        .frame(width: cardW, height: cardH)
                        .shadow(color: .black.opacity(selected == c ? 0.35 : 0.2), radius: selected == c ? 10 : 3, y: selected == c ? 6 : 1)
                        .opacity(selected != nil && selected != c ? 0.75 : 1)
                        .offset(x: (g.size.width - cardW) / 2, y: selected == c ? pulled : resting)
                        .onTapGesture { tap(c) }
                        .gesture(selected == c ? returnDrag : nil)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(c.title + (selected == c ? (flipped ? ", back, pulled out" : ", pulled out") : ", in the pocket"))
                        .accessibilityHint(selected == c ? "Double-tap to flip. Swipe down to put it back." : "Double-tap to pull it out.")
                        .accessibilityAddTraits(.isButton)
                        .accessibilityAction(named: "Put back") { putBack() }
                }
                // The pocket front and the woven panel, over the cards.
                HolderFront(width: w, height: h)
                    .offset(x: (g.size.width - w) / 2, y: holderTop + h * 0.30)
                    .allowsHitTesting(selected != nil)
                    .onTapGesture { putBack() }
                    .accessibilityHidden(true)
            }
        }
        .sensoryFeedback(.impact(weight: .medium, intensity: 0.8), trigger: selected)
        .sensoryFeedback(.impact(weight: .light), trigger: flipped)
        .onDisappear { selected = nil; flipped = false }
    }

    // MARK: Cards

    @ViewBuilder private func face(_ c: HolderCard, width: CGFloat) -> some View {
        let showBack = selected == c && flipped
        ZStack {
            front(c, width: width).opacity(showBack ? 0 : 1)
            back(c, width: width).opacity(showBack ? 1 : 0)
        }
        // Two-stage turn: edge-on at 90°, the face swaps out of sight, then the other side turns in. Never mirrored.
        .rotation3DEffect(.degrees(selected == c ? turn : 0), axis: (0, 1, 0), perspective: 0.5)
    }

    @ViewBuilder private func front(_ c: HolderCard, width: CGFloat) -> some View {
        switch c {
        case .membership:
            if let m = store.membership { CardFront(membership: m, revealed: false) } else { CardPlaceholder(name: settings.displayName) }
        case .account:
            PlainCard(colour: c.colour, label: "ACCOUNT", title: settings.displayName.isEmpty ? "Add your name" : settings.displayName,
                      detail: "Local account on this iPhone", symbol: "person.crop.circle", width: width)
        case .security:
            PlainCard(colour: c.colour, label: "SECURITY", title: lock.enabled ? "Face ID lock on" : "Face ID lock off",
                      detail: "On-device AI · nothing sent to a cloud AI", symbol: "faceid", width: width)
        }
    }

    @ViewBuilder private func back(_ c: HolderCard, width: CGFloat) -> some View {
        switch c {
        case .membership:
            // The number stays hidden here; revealing it needs Face ID in Membership.
            if let m = store.membership { CardBack(membership: m, revealed: false) }
            else { PlainCard(colour: c.colour, label: "MEMBERSHIP", title: "No card yet", detail: "Create it in Membership", symbol: "sparkle", width: width) }
        case .account:
            PlainCard(colour: c.colour, label: "ACCOUNT", title: store.membership.map { "Member since \($0.memberSince(calendar: .current))" } ?? "No membership yet",
                      detail: "Card details opens your account", symbol: "info.circle", width: width)
        case .security:
            PlainCard(colour: c.colour, label: "SECURITY", title: store.locked ? "Card locked" : "Card unlocked",
                      detail: "Card details opens Security & privacy", symbol: store.locked ? "lock.fill" : "lock.open", width: width)
        }
    }

    // MARK: Interaction

    private var motion: Animation { reduceMotion ? .easeInOut(duration: 0.2) : .spring(response: 0.55, dampingFraction: 0.82) }

    private func tap(_ c: HolderCard) {
        if selected == c { flip() }
        else { withAnimation(motion) { flipped = false; turn = 0; selected = c } }
    }

    private func flip() {
        guard !reduceMotion else { withAnimation(.easeInOut(duration: 0.2)) { flipped.toggle() }; return }
        withAnimation(.easeIn(duration: 0.16)) { turn = 90 } completion: {
            flipped.toggle()
            turn = -90
            withAnimation(.easeOut(duration: 0.22)) { turn = 0 }
        }
    }

    private func putBack() {
        guard selected != nil else { return }
        withAnimation(motion) { flipped = false; selected = nil; drag = 0 }
    }

    private var returnDrag: some Gesture {
        DragGesture(minimumDistance: 8)
            .onChanged { v in drag = max(0, v.translation.height) }
            .onEnded { v in if v.translation.height > 60 || v.predictedEndTranslation.height > 140 { putBack() } else { withAnimation(motion) { drag = 0 } } }
    }
}

/// A plain leather card for the account and security cards: a small label, a title, one line of detail.
private struct PlainCard: View {
    var colour: Color
    var label: String
    var title: String
    var detail: String
    var symbol: String
    var width: CGFloat
    var body: some View {
        RoundedRectangle(cornerRadius: width * 0.055, style: .continuous)
            .fill(colour)
            .overlay { HolderLeather(seed: 3, strength: 0.6).clipShape(RoundedRectangle(cornerRadius: width * 0.055, style: .continuous)).opacity(0.5) }
            .overlay(alignment: .bottomLeading) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(label).font(.system(size: width * 0.04, weight: .medium)).tracking(1.5).foregroundStyle(CardPalette.champagne.opacity(0.75))
                    Text(title).font(.system(size: width * 0.06, weight: .medium)).foregroundStyle(CardPalette.champagne).lineLimit(1).minimumScaleFactor(0.7)
                    Text(detail).font(.system(size: width * 0.042)).foregroundStyle(CardPalette.champagne.opacity(0.7)).lineLimit(1).minimumScaleFactor(0.7)
                }
                .padding(width * 0.07)
            }
            .overlay(alignment: .topTrailing) {
                Image(systemName: symbol).font(.system(size: width * 0.07, weight: .light)).foregroundStyle(CardPalette.champagne.opacity(0.8)).padding(width * 0.07)
            }
            .overlay(RoundedRectangle(cornerRadius: width * 0.055, style: .continuous).stroke(.white.opacity(0.08), lineWidth: 0.8))
    }
}

/// The pocket front (pebbled leather with a stitched top edge) and the woven lower panel, with stitched edges.
private struct HolderFront: View {
    var width: CGFloat
    var height: CGFloat
    var body: some View {
        let pocketH = height * 0.26, wovenH = height * 0.44
        VStack(spacing: 0) {
            HolderLeather(seed: 11).frame(height: pocketH)
                .overlay(alignment: .top) { StitchLine().padding(.top, 5) }
                .overlay(alignment: .top) { Rectangle().fill(.white.opacity(0.08)).frame(height: 0.8) }
            WovenPanel().frame(height: wovenH)
                .overlay(alignment: .top) { Rectangle().fill(.black.opacity(0.5)).frame(height: 1.2) }
        }
        .frame(width: width)
        .clipShape(UnevenRoundedRectangle(topLeadingRadius: 3, bottomLeadingRadius: width * 0.07, bottomTrailingRadius: width * 0.07, topTrailingRadius: 3, style: .continuous))
        .overlay {
            UnevenRoundedRectangle(topLeadingRadius: 3, bottomLeadingRadius: width * 0.07, bottomTrailingRadius: width * 0.07, topTrailingRadius: 3, style: .continuous)
                .inset(by: 4).stroke(.black.opacity(0.55), style: StrokeStyle(lineWidth: 1, dash: [3.5, 2.5]))
        }
        .shadow(color: .black.opacity(0.35), radius: 8, y: 6)
    }
}

private struct StitchLine: View {
    var body: some View {
        GeometryReader { g in
            Path { p in p.move(to: CGPoint(x: 8, y: 0)); p.addLine(to: CGPoint(x: g.size.width - 8, y: 0)) }
                .stroke(Color(white: 0.06), style: StrokeStyle(lineWidth: 1.1, dash: [3.5, 2.5]))
        }
        .frame(height: 1.2)
    }
}

/// Black pebbled leather: a fixed seed, so the grain is identical on every render. Drawn once.
struct HolderLeather: View {
    var seed: UInt64 = 1
    var strength: Double = 1
    var body: some View {
        Canvas(rendersAsynchronously: true) { ctx, size in
            ctx.fill(Path(CGRect(origin: .zero, size: size)),
                     with: .linearGradient(Gradient(colors: [Color(white: 0.11), Color(white: 0.06)]), startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
            var s = seed &* 0x9E37_79B9_7F4A_7C15
            func rnd() -> Double { s = s &* 6364136223846793005 &+ 1442695040888963407; return Double(s >> 11) / Double(1 << 53) }
            for _ in 0..<Int(size.width * size.height / 7) {
                let r = 1.0 + rnd() * 2.4
                let rect = CGRect(x: rnd() * size.width, y: rnd() * size.height, width: r * 1.3, height: r)
                ctx.fill(Path(ellipseIn: rect), with: .color(rnd() > 0.45 ? .white.opacity(0.045 * strength) : .black.opacity(0.35 * strength)))
            }
        }
    }
}

/// The woven lower panel: an original two-colour basket weave (sand ground, slate-and-charcoal threads), with fine
/// vertical ribs. Abstract: no letters, logos or monogram.
private struct WovenPanel: View {
    var body: some View {
        Canvas(rendersAsynchronously: true) { ctx, size in
            let sand = Color(red: 0.70, green: 0.62, blue: 0.51), sandLight = Color(red: 0.82, green: 0.75, blue: 0.62)
            let charcoal = Color(red: 0.16, green: 0.16, blue: 0.17), slate = Color(red: 0.36, green: 0.42, blue: 0.50)
            ctx.fill(Path(CGRect(origin: .zero, size: size)),
                     with: .linearGradient(Gradient(colors: [sandLight, sand]), startPoint: .zero, endPoint: CGPoint(x: size.width, y: size.height)))
            // Basket weave: alternating 2x2 blocks of horizontal and vertical charcoal threads.
            let cell: CGFloat = 9
            var row = 0
            for y in stride(from: 0, to: size.height, by: cell) {
                var col = 0
                for x in stride(from: 0, to: size.width, by: cell) {
                    let horizontal = (row + col) % 2 == 0
                    for k in 0..<3 {
                        let o = CGFloat(k) * cell / 3 + cell / 6
                        var p = Path()
                        if horizontal { p.move(to: CGPoint(x: x + 1, y: y + o)); p.addLine(to: CGPoint(x: x + cell - 1, y: y + o)) }
                        else { p.move(to: CGPoint(x: x + o, y: y + 1)); p.addLine(to: CGPoint(x: x + o, y: y + cell - 1)) }
                        ctx.stroke(p, with: .color(charcoal.opacity(0.72)), style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
                        ctx.stroke(p.offsetBy(dx: -0.5, dy: -0.5), with: .color(slate.opacity(0.55)), lineWidth: 0.7)
                    }
                    col += 1
                }
                row += 1
            }
            // Fine vertical ribs of the ground fabric.
            var ribs = Path()
            for x in stride(from: 0, to: size.width, by: 1.6) { ribs.move(to: CGPoint(x: x, y: 0)); ribs.addLine(to: CGPoint(x: x, y: size.height)) }
            ctx.stroke(ribs, with: .color(.white.opacity(0.06)), lineWidth: 0.5)
        }
    }
}
