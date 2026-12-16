import LYRAKit
import SwiftUI

// The whole visual identity lives in this file, following the owner's design reference (kept privately):
// graphite and obsidian backgrounds, midnight-navy surfaces, muted lavender accents with silver and teal
// reflections, a realistic planet on Home, scenic landscapes in the briefing, and an iridescent glass orb that is
// also the app icon and the launch mark. Screens only use the names below. Dark is the primary appearance; every
// colour also has a light value (silver surfaces, navy text) for people who choose Light in Settings.

enum Theme {
    static let accent = Color.adaptive(light: (0.42, 0.37, 0.78), dark: (0.70, 0.66, 0.98))        // muted lavender
    static let accentSoft = Color.adaptive(light: (0.48, 0.43, 0.82), dark: (0.76, 0.73, 0.99))    // icons
    static let accentDeep = Color.adaptive(light: (0.30, 0.26, 0.62), dark: (0.52, 0.47, 0.86))    // gradient end
    static let violet = accentSoft
    static let teal = Color.adaptive(light: (0.10, 0.52, 0.54), dark: (0.42, 0.82, 0.82))
    static let silver = Color.adaptive(light: (0.45, 0.47, 0.55), dark: (0.80, 0.82, 0.88))
    /// Used sparingly: a muted rose for the occasional highlight, never as a theme colour.
    static let pink = Color.adaptive(light: (0.72, 0.42, 0.58), dark: (0.86, 0.66, 0.80))
    static let amber = Color.adaptive(light: (0.70, 0.46, 0.10), dark: (0.96, 0.76, 0.46))
    static let lavender = Color.adaptive(light: (0.88, 0.87, 0.97), dark: (0.21, 0.21, 0.33))       // selected fills
    static let ink = Color.adaptive(light: (0.09, 0.10, 0.16), dark: (0.95, 0.95, 0.98))
    static let background = Color.adaptive(light: (0.955, 0.958, 0.972), dark: (0.043, 0.045, 0.058))   // obsidian
    static let backgroundLow = Color.adaptive(light: (0.925, 0.930, 0.950), dark: (0.022, 0.024, 0.032))
    static let card = Color.adaptive(light: (1.0, 1.0, 1.0), dark: (0.078, 0.086, 0.118))           // midnight navy
    static let cardRaised = Color.adaptive(light: (0.985, 0.985, 0.995), dark: (0.100, 0.110, 0.150))
    static let cardBorder = Color.adaptive(light: (0.86, 0.87, 0.92), dark: (0.30, 0.32, 0.44))
    static let iconWell = Color.adaptive(light: (0.92, 0.92, 0.98), dark: (0.15, 0.16, 0.23))
    static let userBubble = Color.adaptive(light: (0.86, 0.85, 0.97), dark: (0.23, 0.22, 0.36))
    static let urgent = Color.adaptive(light: (0.78, 0.26, 0.32), dark: (0.96, 0.52, 0.56))
    static let positive = Color.adaptive(light: (0.12, 0.52, 0.42), dark: (0.46, 0.82, 0.68))
    static let shadow = Color.adaptive(light: (0.25, 0.27, 0.40), dark: (0, 0, 0))

    /// Always-dark graphite behind the voice screen, LYRA alarms and the Home planet.
    static let night = Color(red: 0.050, green: 0.053, blue: 0.072)
    static let nightLow = Color(red: 0.018, green: 0.020, blue: 0.028)

    static let corner: CGFloat = 22
    static let spacing: CGFloat = 14

    static var buttonGradient: LinearGradient {
        LinearGradient(colors: [accent, accentDeep], startPoint: .topLeading, endPoint: .bottomTrailing)
    }
    /// Lavender to teal to silver: the orb's reflections, used for rings, charts and the wave.
    static var iridescent: LinearGradient {
        LinearGradient(colors: [accentSoft, teal, silver], startPoint: .leading, endPoint: .trailing)
    }
    static var waveGradient: LinearGradient { iridescent }

    /// Chart series colours: distinct in both appearances and readable on navy.
    static let series: [Color] = [accent, teal, silver, amber, pink]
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

/// A short sound-wave line, used under the voice status.
struct WaveShape: Shape {
    var phase: Double = 0
    var amplitude: Double = 1
    func path(in r: CGRect) -> Path {
        var p = Path()
        let steps = 60
        for i in 0...steps {
            let x = Double(i) / Double(steps)
            let env = sin(Double.pi * x)
            let y = r.midY - sin(x * .pi * 4 + phase) * env * r.height * 0.42 * amplitude
            let pt = CGPoint(x: r.minX + x * r.width, y: y)
            if i == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
        }
        return p
    }
}

struct LYRAWave: View {
    var width: CGFloat = 64
    var body: some View {
        WaveShape()
            .stroke(Theme.iridescent, style: StrokeStyle(lineWidth: max(width / 90, 1.5), lineCap: .round))
            .frame(width: width, height: width * 0.16)
            .opacity(0.8)
            .accessibilityHidden(true)
    }
}

/// The still orb image: LYRA's mark, the same sphere as the app icon.
struct OrbMark: View {
    var size: CGFloat = 28
    var glow = true
    var body: some View {
        Image("Orb").resizable().interpolation(.high).scaledToFit()
            .frame(width: size, height: size)
            .shadow(color: Theme.accent.opacity(glow ? 0.45 : 0), radius: size * 0.3)
            .accessibilityHidden(true)
    }
}

/// Kept for existing call sites: the brand mark is the orb.
struct LYRASparkle: View {
    var size: CGFloat = 20
    var body: some View { OrbMark(size: size) }
}

struct LYRAMark: View {
    var size: CGFloat = 56
    var body: some View { OrbMark(size: size) }
}

/// The orb beside a light, softly tracked "LYRA".
struct LYRAWordmark: View {
    var size: CGFloat = 17
    var stacked = false
    var body: some View {
        Group {
            if stacked {
                VStack(spacing: size * 0.5) {
                    OrbMark(size: size * 4)
                    Text("LYRA").font(.system(size: size, weight: .light)).tracking(size * 0.3)
                }
            } else {
                HStack(spacing: size * 0.45) {
                    OrbMark(size: size * 1.25, glow: false)
                    Text("LYRA").font(.system(size: size, weight: .medium)).tracking(size * 0.24)
                }
            }
        }
        .accessibilityElement()
        .accessibilityLabel("LYRA")
    }
}

// MARK: - Surfaces

/// A navy card with an optional header row. `action` adds a chevron; the whole card is then a button target
/// in the caller.
struct Card<Content: View>: View {
    var title: String?
    var symbol: String?
    var badge: String?
    var chevron = false
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let title {
                HStack(spacing: 8) {
                    if let symbol { Image(systemName: symbol).foregroundStyle(Theme.accentSoft).accessibilityHidden(true) }
                    Text(title).font(.headline).foregroundStyle(Theme.ink)
                    Spacer()
                    if let badge { Badge(text: badge) }
                    if chevron { Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary) }
                }
            }
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .surface()
    }
}

/// Midnight-navy glass: a faint top highlight and a hairline border that catches light like the orb's rim.
struct Surface: ViewModifier {
    var raised = false
    var corner: CGFloat = Theme.corner
    @Environment(\.colorScheme) private var scheme
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: corner, style: .continuous)
        content
            .background {
                shape.fill(raised ? Theme.cardRaised : Theme.card)
                    .overlay(shape.fill(LinearGradient(colors: [Color.white.opacity(scheme == .dark ? 0.045 : 0.6), .clear],
                                                       startPoint: .top, endPoint: .center)))
            }
            .overlay(shape.strokeBorder(LinearGradient(colors: [Theme.cardBorder.opacity(scheme == .dark ? 0.55 : 1),
                                                                Theme.cardBorder.opacity(scheme == .dark ? 0.12 : 0.5)],
                                                       startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 0.7))
            .shadow(color: Theme.shadow.opacity(scheme == .dark ? 0.45 : 0.08), radius: raised ? 16 : 10, y: raised ? 8 : 4)
    }
}

extension View {
    func surface(raised: Bool = false, corner: CGFloat = Theme.corner) -> some View {
        modifier(Surface(raised: raised, corner: corner))
    }
}

/// Rounded square holding a symbol.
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
            .background(filled ? AnyShapeStyle(Theme.buttonGradient) : AnyShapeStyle(tint.opacity(0.14)),
                        in: RoundedRectangle(cornerRadius: size * 0.30, style: .continuous))
            .accessibilityHidden(true)
    }
}

/// Small capsule label, e.g. "Sample data", "Needs Shortcuts" or an urgency.
struct Badge: View {
    var text: String
    var tint: Color = .secondary
    var filled = false
    var body: some View {
        Text(text).font(.caption2.weight(.semibold))
            .padding(.horizontal, 8).padding(.vertical, 3)
            .foregroundStyle(filled ? .white : tint)
            .background(filled ? AnyShapeStyle(Theme.accentDeep) : AnyShapeStyle(tint.opacity(0.14)), in: Capsule())
            .accessibilityLabel(text)
    }
}

/// Segmented pill bar (Today / 7D / 30D / 90D, Sentinel's filters).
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
                        .frame(maxWidth: .infinity, minHeight: 36)
                        .foregroundStyle(selection == o ? Theme.ink : Theme.ink.opacity(0.65))
                        .background {
                            if selection == o {
                                Capsule().fill(Theme.lavender)
                                    .overlay(Capsule().strokeBorder(Theme.accentSoft.opacity(0.45), lineWidth: 0.7))
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selection == o ? .isSelected : [])
            }
        }
        .padding(4)
        .surface(corner: 24)
        .sensoryFeedback(.selection, trigger: selection)
    }
}

/// Full-width lavender button ("Get Started").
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
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.18), lineWidth: 0.7))
            .shadow(color: Theme.accent.opacity(0.30), radius: 14, y: 6)
        }
        .buttonStyle(.plain)
    }
}

/// A round glass button for toolbars on dark imagery.
struct GlassCircleButton: View {
    var symbol: String
    var label: String
    var dot = false
    var dark = true
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(dark ? Color.white.opacity(0.92) : Theme.ink)
                .frame(width: 44, height: 44)
                .background(dark ? AnyShapeStyle(Color.white.opacity(0.08)) : AnyShapeStyle(.ultraThinMaterial), in: Circle())
                .overlay(Circle().strokeBorder(Color.white.opacity(dark ? 0.14 : 0.6), lineWidth: 0.7))
                .overlay(alignment: .topTrailing) {
                    if dot { Circle().fill(Theme.accentSoft).frame(width: 9, height: 9).offset(x: -6, y: 6) }
                }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

/// The page background: graphite, with faint lavender and teal light. Static: no animation.
struct ScreenBackground: ViewModifier {
    func body(content: Content) -> some View {
        content
            .scrollContentBackground(.hidden)
            .background { CreamBackground().ignoresSafeArea() }
    }
}

/// Named for its history; it is now the graphite page background.
struct CreamBackground: View {
    var body: some View {
        ZStack {
            LinearGradient(colors: [Theme.background, Theme.backgroundLow], startPoint: .top, endPoint: .bottom)
            RadialGradient(colors: [Theme.accent.opacity(0.10), .clear], center: .topTrailing, startRadius: 0, endRadius: 420)
            RadialGradient(colors: [Theme.teal.opacity(0.05), .clear], center: .bottomLeading, startRadius: 0, endRadius: 420)
        }
    }
}

/// The always-dark graphite behind the voice screen and the answered alarm, with a soft lavender glow.
struct NightBackground: View {
    var body: some View {
        ZStack {
            LinearGradient(colors: [Theme.night, Theme.nightLow], startPoint: .top, endPoint: .bottom)
            RadialGradient(colors: [Color(red: 0.42, green: 0.40, blue: 0.75).opacity(0.28), .clear],
                           center: .center, startRadius: 0, endRadius: 380)
        }
    }
}

extension View {
    func screenBackground() -> some View { modifier(ScreenBackground()) }

    /// Inline navigation with the orb wordmark in the centre.
    func lyraHeader() -> some View {
        self
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar { ToolbarItem(placement: .principal) { LYRAWordmark().foregroundStyle(Theme.ink) } }
    }

    /// A screen title: large title with an optional subtitle.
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

// MARK: - Planet sky (Home)

/// Home's backdrop: deep space with a planet whose lit edge follows the time of day: a warm dawn glow, a cool
/// daylight blue, a violet dusk or a silver night. Static: drawn once per phase, no animation.
struct SkyView: View {
    var phase: DayPhase

    private var tint: (glow: Color, base: Color, rotation: Double) {
        switch phase {
        case .dawn: (Color(red: 1.0, green: 0.72, blue: 0.50), Color(red: 0.10, green: 0.09, blue: 0.16), -8)
        case .day: (Color(red: 0.55, green: 0.72, blue: 1.0), Color(red: 0.07, green: 0.10, blue: 0.18), 0)
        case .dusk: (Color(red: 0.80, green: 0.55, blue: 0.95), Color(red: 0.10, green: 0.07, blue: 0.17), 8)
        case .night: (Color(red: 0.70, green: 0.74, blue: 1.0), Color(red: 0.03, green: 0.035, blue: 0.055), 0)
        }
    }

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            ZStack(alignment: .topLeading) {
                LinearGradient(colors: [tint.base, Theme.night], startPoint: .top, endPoint: .bottom)
                Canvas { ctx, size in
                    for i in 0..<60 {
                        let x = Double((i * 73 + 11) % 100) / 100 * size.width
                        let y = Double((i * 37 + 5) % 70) / 100 * size.height
                        let r = 0.4 + Double(i % 4) * 0.25
                        ctx.fill(Path(ellipseIn: CGRect(x: x, y: y, width: r * 2, height: r * 2)),
                                 with: .color(.white.opacity(0.18 + Double(i % 5) * 0.08)))
                    }
                }
                RadialGradient(colors: [tint.glow.opacity(0.22), .clear], center: UnitPoint(x: 0.55, y: 0.45),
                               startRadius: 0, endRadius: w * 0.8)
                Image("Planet").resizable().interpolation(.high).scaledToFit()
                    .frame(width: w * 1.15)
                    .colorMultiply(tint.glow.mix(with: .white, by: 0.55))
                    .rotationEffect(.degrees(tint.rotation))
                    .offset(x: w * 0.28, y: -h * 0.04)
            }
            .frame(width: w, height: h)
            .clipped()
        }
        .overlay {
            LinearGradient(stops: [.init(color: .clear, location: 0.55),
                                   .init(color: Theme.background.opacity(0.6), location: 0.82),
                                   .init(color: Theme.background, location: 1)],
                           startPoint: .top, endPoint: .bottom)
        }
        .accessibilityHidden(true)
    }

    /// Text on the planet is always light.
    var prefersLightText: Bool { true }
}

// MARK: - Landscapes (Daily Briefing)

/// A scenic header for the time of day: sunrise, daylight, sunset or night mountains.
struct LandscapeView: View {
    var phase: DayPhase
    var name: String {
        switch phase { case .dawn: "Landscape-sunrise"; case .day: "Landscape-day"; case .dusk: "Landscape-sunset"; case .night: "Landscape-night" }
    }
    var body: some View {
        // The image fills whatever frame the caller gives, without its own width pushing the layout wider.
        Color.clear
            .overlay { Image(name).resizable().interpolation(.high).scaledToFill() }
            .overlay {
                LinearGradient(stops: [.init(color: .black.opacity(0.25), location: 0), .init(color: .clear, location: 0.35),
                                       .init(color: Theme.background.opacity(0.7), location: 0.85),
                                       .init(color: Theme.background, location: 1)],
                               startPoint: .top, endPoint: .bottom)
            }
            .clipped()
            .accessibilityHidden(true)
    }
}

// MARK: - Voice orb

/// The voice orb: the iridescent sphere, alive only while something is happening. Listening: it swells with the
/// real microphone level. Speaking: it pulses with each spoken word. Thinking: it turns slowly with a shimmer.
/// Idle, muted, with Reduce Motion, or when the app isn't active it is completely still, so it costs nothing.
struct VoiceOrb: View {
    var state: OrbState
    var level: Float                // 0…1, from the microphone while listening
    var lastWord: Date? = nil       // when LYRA last started a word (speaking)
    var size: CGFloat = 240
    var label: String? = nil

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var phase

    enum OrbState: Equatable { case idle, listening, thinking, speaking, muted }

    private var animating: Bool { !reduceMotion && phase == .active && state != .idle && state != .muted }

    /// How "energetic" the orb is right now, 0…1.
    func energy(at now: Date) -> Double {
        switch state {
        case .listening: min(Double(level) * 1.8, 1)
        case .speaking:
            0.25 + 0.75 * exp(-max(lastWord.map { now.timeIntervalSince($0) } ?? 1, 0) * 5)
        case .thinking: 0.3
        case .idle, .muted: 0
        }
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !animating)) { context in
            let t = animating ? context.date.timeIntervalSinceReferenceDate : 0
            let e = animating ? energy(at: context.date) : 0
            let spin = state == .thinking ? 40.0 : 14.0
            ZStack {
                // Halo: lavender and teal light that breathes with the voice.
                Circle()
                    .fill(RadialGradient(colors: [Theme.accent.opacity(0.35 + e * 0.3), Color(red: 0.42, green: 0.82, blue: 0.82).opacity(0.10), .clear],
                                         center: .center, startRadius: size * 0.30, endRadius: size * (0.62 + e * 0.12)))
                    .frame(width: size * 1.5, height: size * 1.5)
                // A thin iridescent ring that turns while thinking.
                Circle()
                    .strokeBorder(AngularGradient(colors: [Theme.accentSoft, Color(red: 0.42, green: 0.82, blue: 0.82), .white.opacity(0.7), Theme.accentSoft],
                                                  center: .center, angle: .degrees(t * spin * 2)),
                                  lineWidth: 1.2)
                    .frame(width: size * 1.04, height: size * 1.04)
                    .opacity(state == .idle || state == .muted ? 0.25 : 0.65)
                Image("Orb").resizable().interpolation(.high).scaledToFit()
                    .frame(width: size, height: size)
                    .hueRotation(.degrees(sin(t * 0.7) * 14 + e * 12))
                    .rotationEffect(.degrees(t * spin))
                    .scaleEffect(1 + e * 0.07 + (animating ? sin(t * 1.6) * 0.008 : 0))
                    .saturation(state == .muted ? 0.3 : 1)
                    .opacity(state == .muted ? 0.6 : 1)
                    .shadow(color: Theme.accent.opacity(0.45), radius: size * 0.12)
                if let label {
                    Text(label).font(.system(size: size * 0.13, weight: .light)).tracking(size * 0.02).foregroundStyle(.white.opacity(0.92))
                }
            }
            .frame(width: size, height: size)
        }
        .accessibilityElement()
        .accessibilityLabel(Self.label(state))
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

/// The glowing ribbon under the orb and on alarm screens. Moves with the orb's state; still at rest.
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

    static let gradient = Gradient(colors: [Color(red: 0.62, green: 0.58, blue: 0.95).opacity(0.0), Color(red: 0.72, green: 0.68, blue: 0.98),
                                            Color(red: 0.42, green: 0.82, blue: 0.82), Color(red: 0.80, green: 0.82, blue: 0.90).opacity(0.0)])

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
