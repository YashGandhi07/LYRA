import CoreImage.CIFilterBuiltins
import LYRAKit
import SwiftUI

// The LYRA membership card: original artwork (black leather grain, a LYRA star-and-L jacquard monogram, stitching,
// champagne and bronze metal). Everything is drawn once: nothing animates while the card is idle. Dragging tilts it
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
            for _ in 0..<Int(size.width * size.height / 14) {
                let r = 0.6 + rnd() * 1.6
                let p = CGRect(x: rnd() * size.width, y: rnd() * size.height, width: r * 1.4, height: r)
                ctx.fill(Path(ellipseIn: p), with: .color(rnd() > 0.5 ? .white.opacity(0.025) : .black.opacity(0.18)))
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

struct CardFront: View {
    let membership: Membership
    let revealed: Bool
    var body: some View {
        GeometryReader { g in
            let corner = g.size.width * 0.055
            ZStack {
                LeatherSurface()
                Stitching(corner: corner)
                VStack(alignment: .leading, spacing: 0) {
                    HStack(alignment: .firstTextBaseline) {
                        Text("LYRA").font(.system(size: g.size.width * 0.072, weight: .light, design: .serif)).tracking(g.size.width * 0.022)
                            .foregroundStyle(CardPalette.metal)
                            .shadow(color: .black.opacity(0.6), radius: 0.5, y: 1)
                        Spacer()
                        Text(membership.tier.edition.uppercased()).font(.system(size: g.size.width * 0.026, weight: .medium)).tracking(1.6)
                            .foregroundStyle(CardPalette.champagne.opacity(0.85))
                            .padding(.horizontal, 8).padding(.vertical, 4)
                            .overlay(Capsule().stroke(CardPalette.bronze.opacity(0.6), lineWidth: 0.7))
                    }
                    Spacer()
                    StarMark().fill(CardPalette.metal).frame(width: g.size.width * 0.075, height: g.size.width * 0.075)
                        .shadow(color: .black.opacity(0.7), radius: 1, y: 1)
                    Spacer()
                    HStack(alignment: .bottom) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(membership.name.uppercased()).font(.system(size: g.size.width * 0.045, weight: .regular, design: .serif)).tracking(1.8)
                                .foregroundStyle(CardPalette.champagne).lineLimit(1).minimumScaleFactor(0.6)
                            Text("MEMBER SINCE \(membership.createdAt.formatted(.dateTime.month(.abbreviated).year()).uppercased())")
                                .font(.system(size: g.size.width * 0.026, weight: .medium)).tracking(1.4)
                                .foregroundStyle(CardPalette.bronze)
                        }
                        Spacer()
                        Text(revealed ? membership.id.description : "LYR-•••••-•••••-\(membership.id.raw.suffix(1))")
                            .font(.system(size: g.size.width * 0.026, weight: .medium, design: .monospaced))
                            .foregroundStyle(CardPalette.champagne.opacity(0.7))
                    }
                }
                .padding(g.size.width * 0.075)
            }
            .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: corner, style: .continuous).stroke(
                LinearGradient(colors: [.white.opacity(0.18), .clear, .black.opacity(0.6)], startPoint: .top, endPoint: .bottom), lineWidth: 1))
        }
        .aspectRatio(1.586, contentMode: .fit)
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
                VStack(spacing: 0) {
                    LeatherSurface().frame(height: g.size.height * 0.2).overlay(Rectangle().stroke(CardPalette.bronze.opacity(0.25), lineWidth: 0.6))
                        .padding(.top, g.size.height * 0.12)
                    Spacer()
                }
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
        .overlay { if richMotion { sheen.allowsHitTesting(false) } }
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
        .accessibilityLabel("LYRA \(membership.tier.edition) membership card for \(membership.name), member since \(membership.memberSince(calendar: .current)). \(flipped ? "Back" : "Front") side.")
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
