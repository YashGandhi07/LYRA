import LYRAKit
import SwiftUI

// The whole visual identity lives in this file. It follows the owner's approved design reference (kept privately):
// warm cream surfaces, soft pink and lavender, deep plum for text and night screens, a sunrise/sunset sky on Home,
// frosted-glass cards, the flowing LYRA wave mark, and a luminous plum orb for voice. Screens only use these names.
// Every colour has a light and a dark value.

enum Theme {
    static let accent = Color.adaptive(light: (0.50, 0.34, 0.82), dark: (0.72, 0.58, 0.96))       // purple #8057D1
    static let accentSoft = Color.adaptive(light: (0.55, 0.40, 0.85), dark: (0.80, 0.69, 0.98))   // icons
    static let accentDeep = Color.adaptive(light: (0.38, 0.23, 0.68), dark: (0.53, 0.37, 0.86))   // gradient end
    static let violet = accentSoft
    static let pink = Color.adaptive(light: (0.92, 0.55, 0.74), dark: (0.95, 0.64, 0.82))
    static let lavender = Color.adaptive(light: (0.88, 0.83, 0.98), dark: (0.33, 0.25, 0.46))
    static let ink = Color.adaptive(light: (0.20, 0.12, 0.27), dark: (0.97, 0.94, 0.99))           // plum text
    static let background = Color.adaptive(light: (0.985, 0.955, 0.945), dark: (0.105, 0.072, 0.125))   // cream / plum
    static let backgroundLow = Color.adaptive(light: (0.965, 0.925, 0.945), dark: (0.075, 0.052, 0.092))
    static let card = Color.adaptive(light: (1.0, 0.985, 0.985), dark: (0.175, 0.125, 0.205))
    static let cardRaised = Color.adaptive(light: (1.0, 0.975, 0.98), dark: (0.215, 0.155, 0.25))
    static let cardBorder = Color.adaptive(light: (1.0, 1.0, 1.0), dark: (0.33, 0.25, 0.40))
    static let iconWell = Color.adaptive(light: (0.945, 0.91, 0.99), dark: (0.28, 0.21, 0.37))
    static let userBubble = Color.adaptive(light: (0.89, 0.84, 0.99), dark: (0.34, 0.25, 0.48))
    static let urgent = Color.adaptive(light: (0.80, 0.30, 0.36), dark: (0.96, 0.52, 0.56))
    static let positive = Color.adaptive(light: (0.22, 0.55, 0.42), dark: (0.50, 0.80, 0.66))
    static let shadow = Color.adaptive(light: (0.42, 0.25, 0.45), dark: (0, 0, 0))

    /// The always-dark plum used behind the voice screen and LYRA alarms.
    static let night = Color(red: 0.13, green: 0.085, blue: 0.16)
    static let nightLow = Color(red: 0.07, green: 0.045, blue: 0.09)

    static let corner: CGFloat = 22
    static let spacing: CGFloat = 14

    static var buttonGradient: LinearGradient {
        LinearGradient(colors: [accent, accentDeep], startPoint: .topLeading, endPoint: .bottomTrailing)
    }
    static var waveGradient: LinearGradient {
        LinearGradient(colors: [pink, accentSoft, lavender], startPoint: .leading, endPoint: .trailing)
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

/// The LYRA wave: one flowing, tapered ribbon.
struct WaveShape: Shape {
    func path(in r: CGRect) -> Path {
        let w = r.width, h = r.height
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.minY + h * 0.62))
        p.addCurve(to: CGPoint(x: r.minX + w, y: r.minY + h * 0.18),
                   control1: CGPoint(x: r.minX + w * 0.32, y: r.minY - h * 0.05),
                   control2: CGPoint(x: r.minX + w * 0.62, y: r.minY + h * 1.05))
        p.addCurve(to: CGPoint(x: r.minX, y: r.minY + h * 0.62),
                   control1: CGPoint(x: r.minX + w * 0.60, y: r.minY + h * 0.70),
                   control2: CGPoint(x: r.minX + w * 0.34, y: r.minY + h * 0.22))
        p.closeSubpath()
        return p
    }
}

struct LYRAWave: View {
    var width: CGFloat = 64
    var body: some View {
        WaveShape()
            .fill(LinearGradient(colors: [Theme.pink.opacity(0.95), Theme.accentSoft, Theme.lavender.opacity(0.8)],
                                 startPoint: .leading, endPoint: .trailing))
            .frame(width: width, height: width * 0.32)
            .shadow(color: Theme.pink.opacity(0.35), radius: width * 0.08)
            .accessibilityHidden(true)
    }
}

/// Kept for existing call sites: the brand mark is now the wave.
struct LYRASparkle: View {
    var size: CGFloat = 20
    var body: some View { LYRAWave(width: size * 1.8) }
}

struct LYRAMark: View {
    var size: CGFloat = 56
    var body: some View { LYRAWave(width: size * 1.4) }
}

/// The wave above a light, softly tracked "LYRA".
struct LYRAWordmark: View {
    var size: CGFloat = 17
    var stacked = false
    var body: some View {
        Group {
            if stacked {
                VStack(spacing: size * 0.25) {
                    LYRAWave(width: size * 3.2)
                    Text("LYRA").font(.system(size: size, weight: .light)).tracking(size * 0.14)
                }
            } else {
                HStack(spacing: size * 0.4) {
                    LYRAWave(width: size * 1.6)
                    Text("LYRA").font(.system(size: size, weight: .regular)).tracking(size * 0.22)
                }
            }
        }
        .accessibilityElement()
        .accessibilityLabel("LYRA")
    }
}

// MARK: - Surfaces

/// A frosted card with an optional header row.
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
                    Text(title).font(.headline).foregroundStyle(Theme.ink)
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

/// Frosted glass: the material, a warm tint, a bright top edge and a soft plum shadow.
struct Surface: ViewModifier {
    var raised = false
    var corner: CGFloat = Theme.corner
    @Environment(\.colorScheme) private var scheme
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: corner, style: .continuous)
        content
            .background {
                shape.fill(.ultraThinMaterial)
                    .overlay(shape.fill((raised ? Theme.cardRaised : Theme.card).opacity(scheme == .dark ? 0.72 : 0.62)))
            }
            .overlay(shape.strokeBorder(LinearGradient(colors: [Theme.cardBorder.opacity(scheme == .dark ? 0.5 : 0.95),
                                                                Theme.cardBorder.opacity(0.15)],
                                                       startPoint: .top, endPoint: .bottom), lineWidth: 0.8))
            .shadow(color: Theme.shadow.opacity(scheme == .dark ? 0.35 : 0.10), radius: raised ? 16 : 12, y: raised ? 8 : 5)
    }
}

extension View {
    func surface(raised: Bool = false, corner: CGFloat = Theme.corner) -> some View {
        modifier(Surface(raised: raised, corner: corner))
    }
}

/// Rounded square holding a symbol, as in the design's list rows.
struct IconWell: View {
    var symbol: String
    var size: CGFloat = 44
    var filled = false
    var tint: Color = Theme.accentSoft
    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.42, weight: .regular))
            .foregroundStyle(filled ? .white : tint)
            .frame(width: size, height: size)
            .background(filled ? AnyShapeStyle(Theme.buttonGradient) : AnyShapeStyle(Theme.iconWell),
                        in: RoundedRectangle(cornerRadius: size * 0.30, style: .continuous))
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

/// Pill filter bar (All / Work / Study / Personal, or Sentinel's filters).
struct PillPicker<T: Hashable & Identifiable>: View {
    var options: [T]
    var title: (T) -> String
    @Binding var selection: T
    var body: some View {
        HStack(spacing: 4) {
            ForEach(options) { o in
                Button { withAnimation(.snappy(duration: 0.25)) { selection = o } } label: {
                    Text(title(o)).font(.subheadline.weight(selection == o ? .semibold : .regular))
                        .lineLimit(1).minimumScaleFactor(0.8)
                        .frame(maxWidth: .infinity).padding(.vertical, 8)
                        .foregroundStyle(selection == o ? Theme.accentDeep : Theme.ink.opacity(0.85))
                        .background {
                            if selection == o {
                                Capsule().fill(Theme.lavender)
                                    .overlay(Capsule().strokeBorder(Theme.accentSoft.opacity(0.5), lineWidth: 0.8))
                            }
                        }
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selection == o ? .isSelected : [])
            }
        }
        .padding(4)
        .surface(corner: 22)
        .sensoryFeedback(.selection, trigger: selection)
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
            .shadow(color: Theme.accent.opacity(0.35), radius: 14, y: 6)
        }
        .buttonStyle(.plain)
    }
}

/// A round glass button for toolbars on the sky and on dark screens.
struct GlassCircleButton: View {
    var symbol: String
    var label: String
    var dot = false
    var dark = false
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(dark ? Color.white.opacity(0.9) : Theme.ink)
                .frame(width: 42, height: 42)
                .background(dark ? AnyShapeStyle(Color.white.opacity(0.08)) : AnyShapeStyle(.ultraThinMaterial), in: Circle())
                .overlay(Circle().strokeBorder(Color.white.opacity(dark ? 0.12 : 0.6), lineWidth: 0.8))
                .overlay(alignment: .topTrailing) {
                    if dot { Circle().fill(Theme.pink).frame(width: 9, height: 9).offset(x: -6, y: 6) }
                }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

/// Cream background with faint pink and lavender light, used by every light screen. Static: no animation.
struct ScreenBackground: ViewModifier {
    func body(content: Content) -> some View {
        content
            .scrollContentBackground(.hidden)
            .background { CreamBackground().ignoresSafeArea() }
    }
}

struct CreamBackground: View {
    var body: some View {
        ZStack {
            LinearGradient(colors: [Theme.background, Theme.backgroundLow], startPoint: .top, endPoint: .bottom)
            RadialGradient(colors: [Theme.pink.opacity(0.16), .clear], center: .topTrailing, startRadius: 0, endRadius: 380)
            RadialGradient(colors: [Theme.lavender.opacity(0.30), .clear], center: .bottomLeading, startRadius: 0, endRadius: 420)
        }
    }
}

/// The always-dark plum behind the voice screen and the answered alarm, with a soft violet glow in the middle.
struct NightBackground: View {
    var body: some View {
        ZStack {
            LinearGradient(colors: [Theme.night, Theme.nightLow], startPoint: .top, endPoint: .bottom)
            RadialGradient(colors: [Theme.accent.opacity(0.35), .clear], center: .center, startRadius: 0, endRadius: 360)
        }
    }
}

extension View {
    func screenBackground() -> some View { modifier(ScreenBackground()) }

    /// Inline navigation with the wave wordmark in the centre.
    func lyraHeader() -> some View {
        self
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar { ToolbarItem(placement: .principal) { LYRAWordmark().foregroundStyle(Theme.ink) } }
    }

    /// A screen title in the design's style: large plum title with an optional subtitle.
    func titled(_ title: String, subtitle: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.largeTitle.weight(.bold)).foregroundStyle(Theme.ink)
                if let subtitle { Text(subtitle).font(.subheadline).foregroundStyle(.secondary) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            self
        }
    }
}

// MARK: - Sky

/// The Home sky: sunrise, daylight, sunset or night, chosen from the clock. Drawn once per phase (a static Canvas,
/// no animation), with layered mountains and mist that fade into the cream page.
struct SkyView: View {
    var phase: DayPhase
    @Environment(\.colorScheme) private var scheme

    private var stops: [Color] {
        switch phase {
        case .dawn: [rgb(0.66, 0.62, 0.86), rgb(0.93, 0.74, 0.82), rgb(0.99, 0.84, 0.72)]
        case .day: [rgb(0.70, 0.76, 0.95), rgb(0.88, 0.84, 0.97), rgb(0.99, 0.92, 0.89)]
        case .dusk: [rgb(0.42, 0.32, 0.60), rgb(0.88, 0.52, 0.62), rgb(0.99, 0.70, 0.54)]
        case .night: [rgb(0.08, 0.06, 0.16), rgb(0.20, 0.13, 0.30), rgb(0.36, 0.22, 0.38)]
        }
    }

    private func rgb(_ r: Double, _ g: Double, _ b: Double) -> Color { Color(red: r, green: g, blue: b) }

    var body: some View {
        Canvas { ctx, size in
            let w = size.width, h = size.height
            ctx.fill(Path(CGRect(origin: .zero, size: size)),
                     with: .linearGradient(Gradient(colors: stops), startPoint: .zero, endPoint: CGPoint(x: 0, y: h * 0.62)))

            // Sun or moon.
            let sun: (CGPoint, CGFloat, Color) = switch phase {
            case .dawn: (CGPoint(x: w * 0.80, y: h * 0.50), 15, rgb(1, 0.95, 0.82))
            case .day: (CGPoint(x: w * 0.78, y: h * 0.22), 18, rgb(1, 0.98, 0.92))
            case .dusk: (CGPoint(x: w * 0.22, y: h * 0.52), 17, rgb(1, 0.85, 0.66))
            case .night: (CGPoint(x: w * 0.80, y: h * 0.20), 11, rgb(0.97, 0.95, 1))
            }
            let glow = Path(ellipseIn: CGRect(x: sun.0.x - sun.1 * 7, y: sun.0.y - sun.1 * 7, width: sun.1 * 14, height: sun.1 * 14))
            ctx.fill(glow, with: .radialGradient(Gradient(colors: [sun.2.opacity(0.55), sun.2.opacity(0)]),
                                                 center: sun.0, startRadius: 0, endRadius: sun.1 * 7))
            ctx.fill(Path(ellipseIn: CGRect(x: sun.0.x - sun.1, y: sun.0.y - sun.1, width: sun.1 * 2, height: sun.1 * 2)),
                     with: .color(sun.2))
            if phase == .night {
                for i in 0..<28 {
                    let x = Double((i * 73) % 100) / 100 * w, y = Double((i * 37) % 45) / 100 * h
                    let r = 0.6 + Double(i % 3) * 0.4
                    ctx.fill(Path(ellipseIn: CGRect(x: x, y: y, width: r * 2, height: r * 2)), with: .color(.white.opacity(0.55)))
                }
            }

            // Three mountain ridges, far to near.
            let ridges: [(base: Double, amp: Double, color: Color)] = [
                (0.52, 0.06, rgb(0.55, 0.42, 0.62).opacity(0.55)),
                (0.60, 0.07, rgb(0.36, 0.25, 0.45).opacity(0.75)),
                (0.70, 0.06, rgb(0.22, 0.15, 0.30).opacity(0.90)),
            ]
            for (i, r) in ridges.enumerated() {
                var p = Path()
                p.move(to: CGPoint(x: 0, y: h))
                for s in 0...60 {
                    let x = Double(s) / 60
                    let y = r.base - r.amp * (0.6 * sin(x * 7.1 + Double(i) * 1.7) + 0.4 * sin(x * 15.3 + Double(i) * 0.6))
                    p.addLine(to: CGPoint(x: x * w, y: y * h))
                }
                p.addLine(to: CGPoint(x: w, y: h))
                p.closeSubpath()
                ctx.fill(p, with: .color(r.color))
            }
        }
        .overlay {
            // Mist, then the page colour, so the sky melts into the content below.
            LinearGradient(stops: [.init(color: .clear, location: 0.45),
                                   .init(color: Theme.background.opacity(0.35), location: 0.70),
                                   .init(color: Theme.background, location: 1)],
                           startPoint: .top, endPoint: .bottom)
        }
        .overlay { if scheme == .dark && phase != .night { Theme.night.opacity(0.30) } }
        .accessibilityHidden(true)
    }

    /// Text on the sky is plum in daylight and white once the sky is dark.
    var prefersLightText: Bool { phase == .dusk || phase == .night || scheme == .dark }
}

// MARK: - Voice orb

/// The voice orb: a luminous sphere of interlaced pink and violet loops. It moves only while something is happening:
/// with the real microphone level while listening, with each spoken word while LYRA speaks, gently while thinking.
/// It is still when idle, muted, with Reduce Motion, or when the app isn't active, so it costs nothing at rest.
struct VoiceOrb: View {
    var state: OrbState
    var level: Float                // 0…1, from the microphone while listening
    var lastWord: Date? = nil       // when LYRA last started a word (speaking)
    var size: CGFloat = 240
    var label: String? = "LYRA"

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var phase

    enum OrbState: Equatable { case idle, listening, thinking, speaking, muted }

    private var animating: Bool { !reduceMotion && phase == .active && state != .idle && state != .muted }

    private func amplitude(at now: Date) -> Double {
        switch state {
        case .listening: return 0.35 + min(Double(level) * 1.6, 1.0)
        case .speaking:
            let since = lastWord.map { now.timeIntervalSince($0) } ?? 1
            return 0.45 + 0.75 * exp(-max(since, 0) * 5)
        case .thinking: return 0.45
        case .idle: return 0.3
        case .muted: return 0.15
        }
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !animating)) { context in
            let t = animating ? context.date.timeIntervalSinceReferenceDate : 0
            let amp = amplitude(at: context.date)
            ZStack {
                Circle()
                    .fill(RadialGradient(colors: [Color(red: 0.20, green: 0.11, blue: 0.24), Color(red: 0.15, green: 0.08, blue: 0.19),
                                                  Color(red: 0.42, green: 0.22, blue: 0.55).opacity(0.6)],
                                         center: .center, startRadius: 0, endRadius: size * 0.5))
                    .frame(width: size * 0.92, height: size * 0.92)
                    .shadow(color: Color(red: 0.78, green: 0.45, blue: 0.85).opacity(0.45), radius: size * 0.14)
                Canvas { ctx, sz in
                    var glow = ctx
                    glow.addFilter(.blur(radius: 6))
                    for i in 0..<7 {
                        let p = Self.loop(in: sz, index: i, time: t, amplitude: amp)
                        let shade = Self.loopGradient
                        glow.opacity = 0.35
                        glow.stroke(p, with: .linearGradient(shade, startPoint: .zero, endPoint: CGPoint(x: sz.width, y: sz.height)), lineWidth: 3)
                        ctx.opacity = 0.75
                        ctx.stroke(p, with: .linearGradient(shade, startPoint: .zero, endPoint: CGPoint(x: sz.width, y: sz.height)), lineWidth: 1.2)
                    }
                }
                .frame(width: size, height: size)
                .opacity(state == .muted ? 0.45 : 1)
                if let label {
                    Text(label).font(.system(size: size * 0.15, weight: .light)).tracking(size * 0.02).foregroundStyle(.white.opacity(0.92))
                }
            }
            .frame(width: size, height: size)
        }
        .accessibilityElement()
        .accessibilityLabel(Self.label(state))
    }

    static let loopGradient = Gradient(colors: [Color(red: 0.98, green: 0.62, blue: 0.86), Color(red: 0.76, green: 0.50, blue: 0.98),
                                                Color(red: 0.95, green: 0.78, blue: 0.98)])

    /// One closed, gently wobbling loop around the centre.
    static func loop(in size: CGSize, index: Int, time: Double, amplitude: Double) -> Path {
        let c = CGPoint(x: size.width / 2, y: size.height / 2)
        let base = Double(min(size.width, size.height)) * 0.40
        let k = Double(index)
        var p = Path()
        let steps = 96
        for s in 0...steps {
            let a = Double(s) / Double(steps) * 2 * .pi
            let wobble = 0.055 * sin(3 * a + time * (0.9 + k * 0.13) + k * 1.3) + 0.035 * sin(5 * a - time * (1.3 + k * 0.07) + k * 0.7)
            let r = base * (0.90 + wobble * (0.6 + amplitude) + 0.012 * k)
            let pt = CGPoint(x: c.x + cos(a + k * 0.45) * r, y: c.y + sin(a + k * 0.45) * r * (0.94 + 0.012 * k))
            if s == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
        }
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

/// The glowing pink ribbon under the orb and on alarm screens. Moves with the orb's state; still at rest.
struct VoiceRibbon: View {
    var active: Bool
    var amplitude: Double = 0.7
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var phase

    var body: some View {
        let animating = active && !reduceMotion && phase == .active
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !animating)) { context in
            let t = animating ? context.date.timeIntervalSinceReferenceDate : 0
            Canvas { ctx, sz in
                for layer in 0..<3 {
                    ctx.opacity = 0.6 - Double(layer) * 0.15
                    ctx.fill(Self.ribbon(in: sz, layer: layer, time: t, amplitude: amplitude),
                             with: .linearGradient(Self.gradient, startPoint: .zero, endPoint: CGPoint(x: sz.width, y: 0)))
                }
            }
            .blur(radius: 1.5)
        }
        .accessibilityHidden(true)
    }

    static let gradient = Gradient(colors: [Color(red: 0.85, green: 0.45, blue: 0.85).opacity(0.0), Color(red: 0.98, green: 0.62, blue: 0.86),
                                            Color(red: 0.80, green: 0.55, blue: 0.98), Color(red: 0.70, green: 0.45, blue: 0.95).opacity(0.0)])

    /// One band of the ribbon: a sine wave, thin at both ends, whose height follows `amplitude`.
    static func ribbon(in size: CGSize, layer: Int, time: Double, amplitude: Double) -> Path {
        let l = Double(layer), w = Double(size.width), h = Double(size.height), mid = h / 2
        let steps = 80
        var upper: [CGPoint] = [], lower: [CGPoint] = []
        upper.reserveCapacity(steps + 1); lower.reserveCapacity(steps + 1)
        for i in 0...steps {
            let x = Double(i) / Double(steps)
            let envelope = sin(Double.pi * x)
            let phase = x * Double.pi * 2.5 + time * (1.4 + l * 0.4) + l * 0.9
            let y = mid - sin(phase) * envelope * h * 0.22 * amplitude
            let thickness = envelope * h * (0.03 + 0.02 * (2 - l)) * (0.6 + amplitude * 0.5)
            upper.append(CGPoint(x: x * w, y: y - thickness))
            lower.append(CGPoint(x: x * w, y: y + thickness))
        }
        var p = Path()
        p.addLines(upper)
        for pt in lower.reversed() { p.addLine(to: pt) }
        p.closeSubpath()
        return p
    }
}
