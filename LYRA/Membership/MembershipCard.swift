import CoreImage.CIFilterBuiltins
import LYRAKit
import SwiftUI

// The LYRA membership card, as in the owner's reference: black pebbled leather, a stitched edge, champagne metal
// lettering and an embroidered LYRA star. Everything is drawn once: nothing animates while the card is idle. Dragging tilts it
// in 3D with lighting that follows the tilt; a tap or a long swipe flips it.

enum CardPalette {
    static let graphite = Color(red: 0.071, green: 0.071, blue: 0.078)
    static let leather = Color(red: 0.105, green: 0.100, blue: 0.108)
    static let bronze = Color(red: 0.690, green: 0.553, blue: 0.341)
    static let champagne = Color(red: 0.910, green: 0.839, blue: 0.698)
    static let deepBronze = Color(red: 0.420, green: 0.318, blue: 0.188)
    static var metal: LinearGradient {
        LinearGradient(colors: [champagne, bronze, champagne.opacity(0.95), deepBronze, champagne],
                       startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

/// Leather grain and monogram, drawn with a fixed seed so the texture is identical on every render.
private struct LeatherSurface: View {
    var monogram = true

    var body: some View {
        Canvas(rendersAsynchronously: true) { ctx, size in
            ctx.fill(Path(CGRect(origin: .zero, size: size)),
                     with: .linearGradient(Gradient(colors: [CardPalette.leather, CardPalette.graphite, Color(white: 0.04)]),
                                           startPoint: .zero, endPoint: CGPoint(x: size.width, y: size.height)))
            var seed: UInt64 = 0x4C59_5241                          // "LYRA"
            func rnd() -> Double { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return Double(seed >> 11) / Double(1 << 53) }
            // Pebbled grain: many tiny soft cells, light and dark.
            for _ in 0..<Int(size.width * size.height / 9) {
                let r = 0.6 + rnd() * 1.6
                let p = CGRect(x: rnd() * size.width, y: rnd() * size.height, width: r * 1.4, height: r)
                ctx.fill(Path(ellipseIn: p), with: .color(rnd() > 0.5 ? .white.opacity(0.035) : .black.opacity(0.22)))
            }
            guard monogram else { return }
            // Jacquard lattice: diamonds, with a four-point star (Lyra, the constellation) and an L alternating.
            let step: CGFloat = 26
            var row = 0
            for y in stride(from: -step, through: size.height + step, by: step * 0.8) {
                var col = 0
                for x in stride(from: (row % 2 == 0 ? 0 : step / 2) - step, through: size.width + step, by: step) {
                    let c = CGPoint(x: x, y: y)
                    var d = Path()
                    d.move(to: CGPoint(x: c.x, y: c.y - step * 0.42)); d.addLine(to: CGPoint(x: c.x + step * 0.5, y: c.y))
                    d.addLine(to: CGPoint(x: c.x, y: c.y + step * 0.42)); d.addLine(to: CGPoint(x: c.x - step * 0.5, y: c.y)); d.closeSubpath()
                    ctx.stroke(d, with: .color(CardPalette.bronze.opacity(0.05)), lineWidth: 0.6)
                    if (row + col) % 2 == 0 {
                        ctx.fill(Self.star(at: c, radius: 4.2), with: .color(CardPalette.bronze.opacity(0.085)))
                    } else {
                        var l = Path()
                        l.move(to: CGPoint(x: c.x - 2, y: c.y - 4.5)); l.addLine(to: CGPoint(x: c.x - 2, y: c.y + 4))
                        l.addLine(to: CGPoint(x: c.x + 3, y: c.y + 4))
                        ctx.stroke(l, with: .color(CardPalette.bronze.opacity(0.075)), lineWidth: 1)
                    }
                    col += 1
                }
                row += 1
            }
        }
    }

    static func star(at c: CGPoint, radius r: CGFloat) -> Path {
        var p = Path()
        for i in 0..<8 {
            let a = Double(i) * .pi / 4 - .pi / 2
            let len = i % 2 == 0 ? r : r * 0.32
            let pt = CGPoint(x: c.x + cos(a) * len, y: c.y + sin(a) * len)
            i == 0 ? p.move(to: pt) : p.addLine(to: pt)
        }
        p.closeSubpath()
        return p
    }
}

private struct Stitching: View {
    let corner: CGFloat
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: corner - 7).inset(by: 7.6)
                .stroke(.black.opacity(0.55), style: StrokeStyle(lineWidth: 1.1, dash: [5, 3.5]))
            RoundedRectangle(cornerRadius: corner - 7).inset(by: 7)
                .stroke(CardPalette.champagne.opacity(0.42), style: StrokeStyle(lineWidth: 0.9, lineCap: .round, dash: [5, 3.5]))
        }
    }
}

struct StarMark: Shape {
    func path(in r: CGRect) -> Path { LeatherSurface.star(at: CGPoint(x: r.midX, y: r.midY), radius: min(r.width, r.height) / 2) }
}

/// The front, as in the reference: black pebbled leather with a stitched edge, "LYRA" in champagne metal, a large
/// embroidered star, and "Member" over the cardholder's name. The membership number lives on the back.
struct CardFront: View {
    let membership: Membership
    let revealed: Bool
    var body: some View {
        GeometryReader { g in
            let corner = g.size.width * 0.055, w = g.size.width, h = g.size.height
            ZStack(alignment: .topLeading) {
                LeatherSurface(monogram: false)
                Stitching(corner: corner)
                // Kept below the top band, so a card standing in a holder shows only "LYRA" above the pocket.
                EmbroideredStar()
                    .frame(width: w * 0.38, height: h * 0.56)
                    .rotationEffect(.degrees(-12))
                    .position(x: w * 0.75, y: h * 0.72)
                    .mask(alignment: .top) { VStack(spacing: 0) { Color.clear.frame(height: h * 0.34); Color.black } }   // its long rays too
                Text("LYRA").font(.system(size: w * 0.056, weight: .regular, design: .serif)).tracking(w * 0.045)
                    .foregroundStyle(CardPalette.metal)
                    .shadow(color: .black.opacity(0.8), radius: 0, x: 0.6, y: 1.2)
                    .shadow(color: .white.opacity(0.18), radius: 0, x: -0.3, y: -0.5)
                    .padding(.leading, w * 0.07).padding(.top, h * 0.03)
                VStack(alignment: .leading, spacing: h * 0.025) {
                    Text("Member").font(.system(size: w * 0.032, weight: .regular)).foregroundStyle(CardPalette.champagne.opacity(0.78))
                    Text(membership.name.uppercased()).font(.system(size: w * 0.038, weight: .medium)).tracking(w * 0.006)
                        .foregroundStyle(CardPalette.champagne.opacity(0.95)).lineLimit(1).minimumScaleFactor(0.6)
                }
                .padding(.leading, w * 0.10)
                .frame(maxHeight: .infinity, alignment: .bottom)
                .padding(.bottom, h * 0.14)
            }
            .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: corner, style: .continuous).stroke(
                LinearGradient(colors: [.white.opacity(0.16), .clear, .black.opacity(0.6)], startPoint: .top, endPoint: .bottom), lineWidth: 1))
        }
        .aspectRatio(1.586, contentMode: .fit)
    }
}

/// LYRA's star embroidered in champagne thread: each arm is two satin-stitched halves whose stitches run at
/// different angles, so the light catches them differently, with a raised edge and a shadow on the leather.
/// Drawn once (fixed layout); nothing animates.
struct EmbroideredStar: View {
    var body: some View {
        Canvas(rendersAsynchronously: true) { ctx, size in
            let rect = CGRect(origin: .zero, size: size)
            let star = LYRAStar(pinch: 0.86).path(in: rect)
            let c = CGPoint(x: rect.midX, y: rect.midY)
            // Raised shadow on the leather.
            ctx.fill(star.offsetBy(dx: 1.5, dy: 2.5), with: .color(.black.opacity(0.6)))
            let tips = [CGPoint(x: c.x, y: rect.minY), CGPoint(x: c.x + rect.width * 0.36, y: c.y),
                        CGPoint(x: c.x, y: rect.maxY), CGPoint(x: c.x - rect.width * 0.36, y: c.y)]
            let tones: [Double] = [0.92, 0.62, 0.78, 0.50, 0.70, 0.45, 0.85, 0.58]
            for (i, tip) in tips.enumerated() {
                let next = tips[(i + 1) % 4], prev = tips[(i + 3) % 4]
                for (k, side) in [prev, next].enumerated() {
                    // A wedge from the centre to the tip, bounded by the star itself.
                    var wedge = Path()
                    wedge.move(to: c); wedge.addLine(to: tip)
                    wedge.addLine(to: CGPoint(x: (tip.x + side.x) / 2 + (side.x - c.x) * 0.2, y: (tip.y + side.y) / 2 + (side.y - c.y) * 0.2))
                    wedge.closeSubpath()
                    var layer = ctx
                    layer.clip(to: star)
                    layer.clip(to: wedge)
                    let tone = tones[i * 2 + k]
                    layer.fill(Path(rect), with: .color(Color(red: 0.62 * tone + 0.16, green: 0.53 * tone + 0.14, blue: 0.40 * tone + 0.10)))
                    // Satin stitches: fine parallel threads, alternately light and dark.
                    let angle = atan2(tip.y - c.y, tip.x - c.x) + (k == 0 ? 0.55 : -0.55)
                    let dx = cos(angle + .pi / 2), dy = sin(angle + .pi / 2)
                    let span = max(size.width, size.height) * 1.5
                    var light = Path(), dark = Path()
                    var n = 0
                    for t in stride(from: -span, through: span, by: 1.6) {
                        let o = CGPoint(x: c.x + dx * t, y: c.y + dy * t)
                        let a = CGPoint(x: o.x - cos(angle) * span, y: o.y - sin(angle) * span)
                        let b = CGPoint(x: o.x + cos(angle) * span, y: o.y + sin(angle) * span)
                        if n % 2 == 0 { light.move(to: a); light.addLine(to: b) } else { dark.move(to: a); dark.addLine(to: b) }
                        n += 1
                    }
                    layer.stroke(light, with: .color(.white.opacity(0.16)), lineWidth: 0.7)
                    layer.stroke(dark, with: .color(.black.opacity(0.22)), lineWidth: 0.7)
                }
            }
            // Raised couched edge.
            ctx.stroke(star, with: .color(Color(red: 0.36, green: 0.29, blue: 0.21)), lineWidth: 1.6)
            ctx.stroke(star.offsetBy(dx: -0.5, dy: -0.6), with: .color(.white.opacity(0.12)), lineWidth: 0.6)
        }
        .accessibilityHidden(true)
    }
}

struct CardBack: View {
    let membership: Membership
    let revealed: Bool
    var body: some View {
        GeometryReader { g in
            let corner = g.size.width * 0.055
            ZStack {
                LeatherSurface(monogram: false)
                Text("LYRA").font(.system(size: g.size.width * 0.05, weight: .regular, design: .serif)).tracking(g.size.width * 0.035)
                    .foregroundStyle(CardPalette.metal)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .padding(.leading, g.size.width * 0.075).padding(.top, g.size.height * 0.13)
                Stitching(corner: corner)
                HStack(alignment: .bottom, spacing: g.size.width * 0.05) {
                    VStack(alignment: .leading, spacing: 6) {
                        detail("MEMBERSHIP", revealed ? membership.id.description : "Hidden. Unlock to view")
                        detail("MEMBER SINCE", membership.createdAt.formatted(date: .long, time: .omitted))
                        Text("Identifies your LYRA membership. Not a payment card.")
                            .font(.system(size: g.size.width * 0.024)).foregroundStyle(CardPalette.champagne.opacity(0.55))
                    }
                    Spacer()
                    if revealed, let qr = QRImage.make(membership.id.description) {
                        Image(decorative: qr, scale: 1).interpolation(.none).resizable()
                            .frame(width: g.size.width * 0.2, height: g.size.width * 0.2)
                            .padding(5).background(CardPalette.champagne, in: RoundedRectangle(cornerRadius: 6))
                    } else {
                        RoundedRectangle(cornerRadius: 6).fill(CardPalette.bronze.opacity(0.15))
                            .frame(width: g.size.width * 0.2 + 10, height: g.size.width * 0.2 + 10)
                            .overlay(Image(systemName: "lock.fill").foregroundStyle(CardPalette.bronze))
                    }
                }
                .padding(g.size.width * 0.075)
                .frame(maxHeight: .infinity, alignment: .bottom)
            }
            .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
        }
        .aspectRatio(1.586, contentMode: .fit)
    }

    private func detail(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(label).font(.system(size: 8, weight: .semibold)).tracking(1.5).foregroundStyle(CardPalette.bronze)
            Text(value).font(.system(size: 12, design: .monospaced)).foregroundStyle(CardPalette.champagne)
        }
    }
}

enum QRImage {
    static func make(_ text: String) -> CGImage? {
        let f = CIFilter.qrCodeGenerator()
        f.message = Data(text.utf8); f.correctionLevel = "M"
        guard let out = f.outputImage?.transformed(by: CGAffineTransform(scaleX: 8, y: 8)) else { return nil }
        return CIContext().createCGImage(out, from: out.extent)
    }
}

/// The interactive card. State changes only while a finger is on it or during a flip; at rest nothing renders.
struct MembershipCardView: View {
    let membership: Membership
    var revealed = false
    var locked = false
    @Binding var flipped: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var tilt: CGSize = .zero
    @State private var appeared = false
    @State private var flipCount = 0

    private var lowPower: Bool { ProcessInfo.processInfo.isLowPowerModeEnabled }
    private var richMotion: Bool { !reduceMotion && !lowPower }

    var body: some View {
        let angle = flipped ? 180.0 : 0.0
        ZStack {
            CardFront(membership: membership, revealed: revealed)
                .opacity(showingBack(angle) ? 0 : 1)
            CardBack(membership: membership, revealed: revealed)
                .rotation3DEffect(.degrees(reduceMotion ? 0 : 180), axis: (0, 1, 0))
                .opacity(showingBack(angle) ? 1 : 0)
        }
        .overlay { if richMotion && !locked { sheen.allowsHitTesting(false) } }
        .overlay {
            if locked {
                ZStack {
                    RoundedRectangle(cornerRadius: 18, style: .continuous).fill(.black.opacity(0.45))
                    Label("Locked", systemImage: "lock.fill").font(.caption.weight(.semibold)).foregroundStyle(.white)
                        .padding(.horizontal, 12).padding(.vertical, 6).background(.ultraThinMaterial, in: Capsule())
                }
                .scaleEffect(x: flipped && !reduceMotion ? -1 : 1)        // readable on the back too
                .transition(.opacity)
            }
        }
        .saturation(locked ? 0.35 : 1)
        .rotation3DEffect(.degrees(reduceMotion ? 0 : angle + Double(tilt.width)), axis: (0, 1, 0), perspective: 0.45)
        .rotation3DEffect(.degrees(Double(-tilt.height)), axis: (1, 0, 0), perspective: 0.45)
        .shadow(color: .black.opacity(0.55), radius: 22 + abs(tilt.width) * 0.6, x: -tilt.width * 0.9, y: 16 + tilt.height * 0.8)
        .shadow(color: CardPalette.bronze.opacity(0.10), radius: 40, y: 10)
        .scaleEffect(appeared ? 1 : 0.92)
        .offset(y: appeared ? 0 : 40)
        .opacity(appeared ? 1 : 0)
        .rotation3DEffect(.degrees(appeared || !richMotion ? 0 : 28), axis: (1, 0, 0), perspective: 0.5)
        .gesture(drag)
        .onTapGesture { flip() }
        .sensoryFeedback(.impact(weight: .medium, intensity: 0.7), trigger: flipCount)
        .onAppear {
            withAnimation(reduceMotion ? .easeOut(duration: 0.25) : .spring(response: 0.75, dampingFraction: 0.78).delay(0.05)) { appeared = true }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("LYRA \(membership.tier.edition) membership card for \(membership.name), member since \(membership.memberSince(calendar: .current)). \(locked ? "Locked. " : "")\(flipped ? "Back" : "Front") side.")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(named: "Flip card") { flip() }
    }

    private func showingBack(_ angle: Double) -> Bool {
        let a = (angle + Double(tilt.width)).truncatingRemainder(dividingBy: 360)
        return abs(a) > 90 && abs(a) < 270
    }

    /// Light across the leather and metal that moves with the tilt (computed only when the tilt changes).
    private var sheen: some View {
        GeometryReader { g in
            let x = 0.5 + tilt.width / 40, y = 0.3 + tilt.height / 40
            LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .white.opacity(0.13), location: 0.5), .init(color: .clear, location: 1)],
                           startPoint: UnitPoint(x: x - 0.6, y: y - 0.6), endPoint: UnitPoint(x: x + 0.6, y: y + 0.6))
                .blendMode(.screen)
                .clipShape(RoundedRectangle(cornerRadius: g.size.width * 0.055, style: .continuous))
        }
    }

    private var drag: some Gesture {
        DragGesture(minimumDistance: 4)
            .onChanged { v in
                guard !reduceMotion else { return }
                let w = max(-14, min(14, v.translation.width / 9)), h = max(-10, min(10, v.translation.height / 11))
                tilt = CGSize(width: w, height: h)
            }
            .onEnded { v in
                let swiped = abs(v.translation.width) > 110 || abs(v.predictedEndTranslation.width) > 240
                withAnimation(.spring(response: 0.5, dampingFraction: 0.7)) { tilt = .zero }
                if swiped { flip() }
            }
    }

    private func flip() {
        withAnimation(reduceMotion ? .easeInOut(duration: 0.2) : .spring(response: 0.6, dampingFraction: 0.82)) { flipped.toggle() }
        flipCount += 1
    }
}

/// Before a membership exists: the same leather, star and lettering, inviting the user to create their card.
/// No name or number is shown until the user creates it.
struct CardPlaceholder: View {
    var name: String
    var body: some View {
        GeometryReader { g in
            let corner = g.size.width * 0.055, w = g.size.width, h = g.size.height
            ZStack(alignment: .topLeading) {
                LeatherSurface(monogram: false)
                Stitching(corner: corner)
                EmbroideredStar().frame(width: w * 0.38, height: h * 0.56).rotationEffect(.degrees(-12)).position(x: w * 0.75, y: h * 0.72)
                    .mask(alignment: .top) { VStack(spacing: 0) { Color.clear.frame(height: h * 0.34); Color.black } }   // clear of the top band, as on CardFront
                Text("LYRA").font(.system(size: w * 0.056, weight: .regular, design: .serif)).tracking(w * 0.045)
                    .foregroundStyle(CardPalette.metal).padding(.leading, w * 0.07).padding(.top, h * 0.03)
                VStack(alignment: .leading, spacing: h * 0.025) {
                    Text("Create your card").font(.system(size: w * 0.038, weight: .medium)).foregroundStyle(CardPalette.champagne)
                    Text(name.isEmpty ? "Tap to begin" : "For \(name)").font(.system(size: w * 0.032)).foregroundStyle(CardPalette.champagne.opacity(0.7))
                }
                .padding(.leading, w * 0.10).frame(maxHeight: .infinity, alignment: .bottom).padding(.bottom, h * 0.14)
            }
            .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
        }
        .aspectRatio(1.586, contentMode: .fit)
    }
}
