import SwiftUI

// The whole visual identity lives in this file. It follows the owner's approved design reference (kept privately):
// a near-black slate background, raised dark cards, a periwinkle-violet accent, the four-point LYRA sparkle with a
// letter-spaced wordmark, and a glass voice orb with a light ribbon. Screens only use these names.
// Colours were sampled from the reference image; each has a light-mode counterpart.

enum Theme {
    static let accent = Color.adaptive(light: (0.38, 0.35, 0.80), dark: (0.56, 0.53, 0.94))      // violet (#8F87F0)
    static let accentSoft = Color.adaptive(light: (0.48, 0.44, 0.84), dark: (0.66, 0.63, 0.96))  // icons (#A8A0F5)
    static let accentDeep = Color.adaptive(light: (0.33, 0.31, 0.72), dark: (0.40, 0.38, 0.76))  // gradient end
    static let violet = accentSoft
    static let background = Color.adaptive(light: (0.95, 0.95, 0.97), dark: (0.067, 0.071, 0.094))   // #111218
    static let backgroundLow = Color.adaptive(light: (0.93, 0.93, 0.96), dark: (0.055, 0.063, 0.086))
    static let card = Color.adaptive(light: (1, 1, 1), dark: (0.150, 0.157, 0.192))            // #262831
    static let cardRaised = Color.adaptive(light: (0.98, 0.98, 1), dark: (0.180, 0.184, 0.224))  // tiles
    static let cardBorder = Color.adaptive(light: (0.87, 0.87, 0.91), dark: (0.24, 0.25, 0.30))
    static let iconWell = Color.adaptive(light: (0.92, 0.91, 0.98), dark: (0.23, 0.23, 0.32))    // rounded icon square
    static let userBubble = Color.adaptive(light: (0.86, 0.86, 0.95), dark: (0.24, 0.25, 0.34))
    static let urgent = Color.adaptive(light: (0.75, 0.33, 0.25), dark: (0.93, 0.55, 0.45))
    static let positive = Color.adaptive(light: (0.22, 0.55, 0.42), dark: (0.50, 0.80, 0.66))

    static let corner: CGFloat = 18
    static let spacing: CGFloat = 12

    static var buttonGradient: LinearGradient {
        LinearGradient(colors: [accent, accentDeep], startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

extension Color {
    static func adaptive(light: (Double, Double, Double), dark: (Double, Double, Double)) -> Color {
        #if os(iOS)
        Color(uiColor: UIColor { t in
            let c = t.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: c.0, green: c.1, blue: c.2, alpha: 1)
        })
        #else
        Color(nsColor: NSColor(name: nil) { a in
            let c = a.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
            return NSColor(red: c.0, green: c.1, blue: c.2, alpha: 1)
        })
        #endif
    }
}

// MARK: - Brand

/// The four-point LYRA sparkle.
struct SparkleShape: Shape {
    func path(in r: CGRect) -> Path {
        let c = CGPoint(x: r.midX, y: r.midY), w = r.width / 2, h = r.height / 2, k: CGFloat = 0.16
        var p = Path()
        p.move(to: CGPoint(x: c.x, y: c.y - h))
        p.addQuadCurve(to: CGPoint(x: c.x + w, y: c.y), control: CGPoint(x: c.x + w * k, y: c.y - h * k))
        p.addQuadCurve(to: CGPoint(x: c.x, y: c.y + h), control: CGPoint(x: c.x + w * k, y: c.y + h * k))
        p.addQuadCurve(to: CGPoint(x: c.x - w, y: c.y), control: CGPoint(x: c.x - w * k, y: c.y + h * k))
        p.addQuadCurve(to: CGPoint(x: c.x, y: c.y - h), control: CGPoint(x: c.x - w * k, y: c.y - h * k))
        p.closeSubpath()
        return p
    }
}

struct LYRASparkle: View {
    var size: CGFloat = 20
    var body: some View {
        SparkleShape()
            .fill(LinearGradient(colors: [.white, Theme.accentSoft, Theme.accentDeep], startPoint: .topLeading, endPoint: .bottomTrailing))
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

/// Sparkle + letter-spaced "LYRA", as in the design's header.
struct LYRAWordmark: View {
    var size: CGFloat = 17
    var body: some View {
        HStack(spacing: size * 0.45) {
            LYRASparkle(size: size * 1.05)
            Text("LYRA").font(.system(size: size, weight: .regular)).tracking(size * 0.32)
        }
        .accessibilityElement()
        .accessibilityLabel("LYRA")
    }
}

/// Kept for screens that showed the earlier mark.
struct LYRAMark: View {
    var size: CGFloat = 56
    var body: some View { LYRASparkle(size: size) }
}

// MARK: - Surfaces

/// A rounded card with an optional header row.
struct Card<Content: View>: View {
    var title: String?
    var symbol: String?
    var badge: String?
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let title {
                HStack(spacing: 8) {
                    if let symbol { Image(systemName: symbol).foregroundStyle(Theme.accentSoft) }
                    Text(title).font(.headline)
                    Spacer()
                    if let badge { Badge(text: badge) }
                }
            }
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .surface()
    }
}

struct Surface: ViewModifier {
    var raised = false
    func body(content: Content) -> some View {
        content
            .background(raised ? Theme.cardRaised : Theme.card, in: RoundedRectangle(cornerRadius: Theme.corner, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Theme.corner, style: .continuous).strokeBorder(Theme.cardBorder.opacity(0.6), lineWidth: 0.5))
    }
}

extension View {
    func surface(raised: Bool = false) -> some View { modifier(Surface(raised: raised)) }
}

/// Rounded square holding a symbol, as in the design's list rows.
struct IconWell: View {
    var symbol: String
    var size: CGFloat = 44
    var filled = false
    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.42, weight: .regular))
            .foregroundStyle(filled ? .white : Theme.accentSoft)
            .frame(width: size, height: size)
            .background(filled ? AnyShapeStyle(Theme.buttonGradient) : AnyShapeStyle(Theme.iconWell),
                        in: RoundedRectangle(cornerRadius: size * 0.28, style: .continuous))
            .accessibilityHidden(true)
    }
}

/// Small capsule label, e.g. "Sample data", "New" or an urgency.
struct Badge: View {
    var text: String
    var tint: Color = .secondary
    var filled = false
    var body: some View {
        Text(text).font(.caption2.weight(.semibold))
            .padding(.horizontal, 8).padding(.vertical, 3)
            .foregroundStyle(filled ? .white : tint)
            .background(filled ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(tint.opacity(0.14)), in: Capsule())
            .accessibilityLabel(text)
    }
}

/// Pill filter bar (Sentinel's All / Jobs / Interviews / Updates).
struct PillPicker<T: Hashable & Identifiable>: View {
    var options: [T]
    var title: (T) -> String
    @Binding var selection: T
    var body: some View {
        HStack(spacing: 4) {
            ForEach(options) { o in
                Button { selection = o } label: {
                    Text(title(o)).font(.subheadline.weight(selection == o ? .semibold : .regular))
                        .frame(maxWidth: .infinity).padding(.vertical, 8)
                        .foregroundStyle(selection == o ? Color.white : Color.primary.opacity(0.85))
                        .background(selection == o ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(Color.clear), in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selection == o ? .isSelected : [])
            }
        }
        .padding(4)
        .background(Theme.card, in: Capsule())
    }
}

/// Full-width gradient button ("Get Started").
struct PrimaryButton: View {
    var title: String
    var chevron = true
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack {
                Spacer()
                Text(title).font(.headline)
                Spacer()
            }
            .overlay(alignment: .trailing) { if chevron { Image(systemName: "chevron.right").font(.subheadline.weight(.semibold)).padding(.trailing, 18) } }
            .padding(.vertical, 15)
            .foregroundStyle(.white)
            .background(Theme.buttonGradient, in: Capsule())
            .shadow(color: Theme.accent.opacity(0.35), radius: 14, y: 4)
        }
        .buttonStyle(.plain)
    }
}

/// Screen background used by every tab: near-black with a faint violet lift at the top.
struct ScreenBackground: ViewModifier {
    func body(content: Content) -> some View {
        content
            .scrollContentBackground(.hidden)
            .background {
                ZStack {
                    LinearGradient(colors: [Theme.background, Theme.backgroundLow], startPoint: .top, endPoint: .bottom)
                    RadialGradient(colors: [Theme.accent.opacity(0.10), .clear], center: .top, startRadius: 0, endRadius: 420)
                }
                .ignoresSafeArea()
            }
    }
}

extension View {
    func screenBackground() -> some View { modifier(ScreenBackground()) }

    /// The design's header: centred LYRA wordmark.
    func lyraHeader() -> some View {
        self
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar { ToolbarItem(placement: .principal) { LYRAWordmark() } }
    }
}

// MARK: - Voice orb

/// The voice orb: a glass sphere with a light ribbon through it. The ribbon moves only while something is
/// happening (listening, thinking, speaking), follows the real microphone level while listening, and is still when
/// idle, when the app isn't active, or with Reduce Motion, so it costs nothing at rest.
struct VoiceOrb: View {
    var state: OrbState
    var level: Float                // 0…1, from the microphone while listening
    var size: CGFloat = 240

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var phase

    enum OrbState: Equatable { case idle, listening, thinking, speaking, muted }

    private var animating: Bool { !reduceMotion && phase == .active && state != .idle && state != .muted }

    private var amplitude: Double {
        switch state {
        case .listening: 0.35 + Double(level) * 0.9
        case .speaking: 0.75
        case .thinking: 0.45
        case .idle: 0.55
        case .muted: 0.2
        }
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !animating)) { context in
            let t = animating ? context.date.timeIntervalSinceReferenceDate : 0
            ZStack {
                // Sphere
                Circle()
                    .fill(RadialGradient(colors: [Color(red: 0.12, green: 0.14, blue: 0.21), Color(red: 0.16, green: 0.19, blue: 0.30),
                                                  Color(red: 0.30, green: 0.36, blue: 0.58)],
                                         center: .center, startRadius: 0, endRadius: size * 0.5))
                    .overlay(Circle().strokeBorder(LinearGradient(colors: [Color.white.opacity(0.35), Theme.accent.opacity(0.25), .clear],
                                                                  startPoint: .top, endPoint: .bottom), lineWidth: 1))
                    .shadow(color: Theme.accent.opacity(0.35), radius: size * 0.16)
                    .frame(width: size, height: size)
                // Ribbon
                Canvas { ctx, sz in
                    for layer in 0..<3 {
                        ctx.opacity = 0.55 - Double(layer) * 0.12
                        ctx.fill(Self.ribbon(in: sz, layer: layer, time: t, amplitude: amplitude),
                                 with: .linearGradient(Self.ribbonGradient, startPoint: .zero, endPoint: CGPoint(x: sz.width, y: 0)))
                    }
                }
                .frame(width: size * 1.45, height: size * 0.75)
                .blur(radius: 1.2)
                .opacity(state == .muted ? 0.4 : 1)
            }
            .frame(width: size * 1.45, height: size)
        }
        .accessibilityElement()
        .accessibilityLabel(Self.label(state))
    }

    static let ribbonGradient = Gradient(colors: [
        Color(red: 0.55, green: 0.65, blue: 0.95).opacity(0.1), Color(red: 0.70, green: 0.78, blue: 1.0),
        Color(red: 0.62, green: 0.50, blue: 0.95), Color(red: 0.55, green: 0.45, blue: 0.90).opacity(0.1)])

    /// One band of the light ribbon: a sine wave, thin at both ends, whose height follows `amplitude`.
    static func ribbon(in size: CGSize, layer: Int, time: Double, amplitude: Double) -> Path {
        let l = Double(layer), w = Double(size.width), h = Double(size.height), mid = h / 2
        let steps = 80
        var upper: [CGPoint] = [], lower: [CGPoint] = []
        upper.reserveCapacity(steps + 1); lower.reserveCapacity(steps + 1)
        for i in 0...steps {
            let x = Double(i) / Double(steps)
            let envelope = sin(Double.pi * x)
            let phase = x * Double.pi * 3 + time * (1.6 + l * 0.4) + l * 0.9
            let y = mid - sin(phase) * envelope * h * 0.16 * amplitude
            let thickness = envelope * h * (0.05 + 0.03 * (2 - l)) * (0.6 + amplitude * 0.5)
            upper.append(CGPoint(x: x * w, y: y - thickness))
            lower.append(CGPoint(x: x * w, y: y + thickness))
        }
        var p = Path()
        p.addLines(upper)
        for pt in lower.reversed() { p.addLine(to: pt) }
        p.closeSubpath()
        return p
    }

    static func label(_ s: OrbState) -> String {
        switch s {
        case .idle: "LYRA is ready"
        case .listening: "Listening"
        case .thinking: "Thinking"
        case .speaking: "Speaking"
        case .muted: "Voice muted"
        }
    }
}
