import LYRAKit
import SwiftUI

// The whole visual identity lives in this file, following the owner's latest approved reference (kept privately,
// "LYRA's Refined On-Device AI Experience", Dec 2026): warm obsidian black for Home and the Assistant, ivory for
// Insights and You, champagne for accents and the voice waveform, forest green for data, serif titles, a thin
// four-point star beside a widely tracked "LYRA", flat surfaces with hairline separators. No glows, no spheres,
// no decorative gradients. Screens only use the names below.
//
// Each colour has a dark value (the obsidian screens) and a light value (the ivory screens). Which one a screen
// gets is decided per tab in RootView, as in the reference, not by the system appearance.

enum Theme {
    // Champagne: accents, the active tab, the waveform, the primary button.
    // Final approved design (20 Dec 2026): stone grounds, forest-green accents, charcoal type, always light.
    static let accent = Color(red: 0.204, green: 0.286, blue: 0.173)                                   // #34492C forest
    static let accentSoft = accent
    static let champagne = Color(red: 0.204, green: 0.286, blue: 0.173)   // final design: accents are forest #34492C
    static let accentDeep = champagne
    static let violet = accent
    // Forest green: charts, rings, the selected segment.
    static let forest = accent
    static let forestBar = Color.adaptive(light: (0.326, 0.380, 0.329), dark: (0.420, 0.490, 0.430))   // #536154
    // Muted teal: the newest reference's charts, heatmap and completion ring.
    static let teal = Color.adaptive(light: (0.251, 0.486, 0.404), dark: (0.400, 0.640, 0.560))       // #407C67
    static let tealSoft = Color.adaptive(light: (0.808, 0.863, 0.820), dark: (0.180, 0.260, 0.230))   // #CEDCD1
    /// Heatmap steps, empty to most focused.
    static let heat: [Color] = [Color(red: 0.847, green: 0.886, blue: 0.843), Color(red: 0.616, green: 0.776, blue: 0.698),
                                Color(red: 0.322, green: 0.576, blue: 0.490), Color(red: 0.204, green: 0.467, blue: 0.388)]
    static let positive = accent
    static let silver = Color.adaptive(light: (0.557, 0.541, 0.514), dark: (0.631, 0.620, 0.596))      // warm grey
    static let pink = accent
    static let amber = Color.adaptive(light: (0.560, 0.430, 0.240), dark: (0.800, 0.690, 0.520))       // warnings
    static let urgent = Color.adaptive(light: (0.620, 0.255, 0.204), dark: (0.851, 0.545, 0.478))      // errors only
    // Text.
    static let ink = Color(red: 0.133, green: 0.129, blue: 0.118)                                      // #22211E charcoal
    static let muted = Color(red: 0.420, green: 0.408, blue: 0.388)                                    // #6B6863
    // Grounds.
    static let background = Color(red: 0.965, green: 0.945, blue: 0.918)                               // #F6F1EA stone
    static let backgroundLow = background
    static let card = Color(red: 0.933, green: 0.910, blue: 0.878)                                     // #EEE8E0
    static let cardRaised = card
    static let control = Color(red: 0.906, green: 0.882, blue: 0.851)                                  // #E7E1D9
    /// The soft panel behind the cardholder on You.
    static let panel = card
    static let cardBorder = Color(red: 0.878, green: 0.855, blue: 0.820)                               // #E0DAD1 hairlines
    static let lavender = control                                                                       // selected fills
    static let iconWell = control
    static let userBubble = control
    static let shadow = Color.black

    /// Always-black ground for the Assistant, calls and the launch screen.
    static let night = background                                                                      // no dark screens
    static let nightLow = night

    static let corner: CGFloat = 18
    static let spacing: CGFloat = 14

    /// Kept for call sites: the primary fill is flat champagne, not a gradient.
    static var buttonGradient: LinearGradient { LinearGradient(colors: [accent, accent], startPoint: .top, endPoint: .bottom) }
    static var iridescent: LinearGradient { buttonGradient }
    static var waveGradient: LinearGradient { buttonGradient }

    /// Chart series colours, from the reference's nutrition bar: forest, champagne, stone, then two quieter tones.
    static let series: [Color] = [teal, Color(red: 0.675, green: 0.600, blue: 0.494), Color(red: 0.812, green: 0.800, blue: 0.780), silver, amber]

    // Type: serif for screen titles and the greeting, SF for everything else.
    /// Serif at the reference's sizes, tied to a text style so it grows with Dynamic Type.
    static func serif(_ size: CGFloat) -> Font {
        let style: Font.TextStyle = size >= 30 ? .largeTitle : size >= 24 ? .title : size >= 20 ? .title2 : .title3
        return .system(style, design: .serif, weight: .regular)
    }
    static let screenTitle = serif(34)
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

// MARK: - Looks

/// The four looks from the approved personalisation reference. They change only the dark grounds (Home, the
/// Assistant, calls); Editorial puts Home on ivory instead. Champagne accents, type and the ivory screens stay as they are.
enum LYRALook: String, CaseIterable, Identifiable {
    case executive, editorial, midnight, forest
    var id: String { rawValue }
    var name: String { rawValue.capitalized }
    static let key = "look"
    static var current: LYRALook { LYRALook(rawValue: UserDefaults.standard.string(forKey: key) ?? "") ?? .executive }

    enum Ground { case background, card, control, border }
    /// Dark values per ground. Executive is LYRA's obsidian; Midnight and Forest follow the reference's tiles.
    func dark(_ g: Ground) -> (Double, Double, Double) {
        switch (self, g) {
        case (.midnight, .background): (0.071, 0.086, 0.129)      // #121621
        case (.midnight, .card): (0.106, 0.125, 0.176)            // #1B202D
        case (.midnight, .control): (0.145, 0.165, 0.220)
        case (.midnight, .border): (0.165, 0.184, 0.239)
        case (.forest, .background): (0.059, 0.110, 0.090)        // #0F1C17
        case (.forest, .card): (0.090, 0.149, 0.125)              // #172620
        case (.forest, .control): (0.122, 0.188, 0.161)
        case (.forest, .border): (0.141, 0.208, 0.180)
        case (_, .background): (0.063, 0.071, 0.063)              // #101210
        case (_, .card): (0.098, 0.102, 0.094)
        case (_, .control): (0.137, 0.141, 0.137)                 // #232423
        case (_, .border): (0.149, 0.153, 0.145)
        }
    }
}

extension Color {
    /// A ground that follows the chosen look when dark. With light nil it is always the dark value (night screens).
    static func ground(_ g: LYRALook.Ground, light: (Double, Double, Double)?) -> Color {
        #if os(iOS)
        Color(uiColor: UIColor { t in
            let c = (light == nil || t.userInterfaceStyle == .dark) ? LYRALook.current.dark(g) : light!
            return UIColor(red: c.0, green: c.1, blue: c.2, alpha: 1)
        })
        #else
        Color(nsColor: NSColor(name: nil) { a in
            let c = (light == nil || a.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua) ? LYRALook.current.dark(g) : light!
            return NSColor(red: c.0, green: c.1, blue: c.2, alpha: 1)
        })
        #endif
    }
}

// MARK: - Brand

/// LYRA's four-point star: concave sides, the long arms vertical. The same shape is the wordmark's star, the app
/// icon and the embroidered star on the membership card.
struct LYRAStar: Shape {
    /// How far the sides curve in: 0 is a diamond, 1 meets in the centre.
    var pinch: CGFloat = 0.78
    func path(in r: CGRect) -> Path {
        let c = CGPoint(x: r.midX, y: r.midY)
        let top = CGPoint(x: c.x, y: r.minY), bottom = CGPoint(x: c.x, y: r.maxY)
        let left = CGPoint(x: c.x - r.width * 0.36, y: c.y), right = CGPoint(x: c.x + r.width * 0.36, y: c.y)
        func ctrl(_ a: CGPoint, _ b: CGPoint) -> CGPoint {
            let m = CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
            return CGPoint(x: m.x + (c.x - m.x) * pinch, y: m.y + (c.y - m.y) * pinch)
        }
        var p = Path()
        p.move(to: top)
        p.addQuadCurve(to: right, control: ctrl(top, right))
        p.addQuadCurve(to: bottom, control: ctrl(right, bottom))
        p.addQuadCurve(to: left, control: ctrl(bottom, left))
        p.addQuadCurve(to: top, control: ctrl(left, top))
        p.closeSubpath()
        return p
    }
}

/// The star alone, in the current foreground colour.
struct LYRAStarMark: View {
    var size: CGFloat = 22
    var body: some View {
        LYRAStar().frame(width: size * 0.9, height: size).accessibilityHidden(true)
    }
}

/// Kept for existing call sites.
struct OrbMark: View {
    var size: CGFloat = 28
    var glow = false
    var body: some View { LYRAStarMark(size: size).foregroundStyle(Theme.accent) }
}

struct LYRAMark: View {
    var size: CGFloat = 56
    var body: some View { LYRAStarMark(size: size) }
}

/// The star beside a light, widely tracked "LYRA", as in the reference's top-left corner.
struct LYRAWordmark: View {
    var size: CGFloat = 17
    var stacked = false
    var body: some View {
        Group {
            if stacked {
                VStack(spacing: size * 0.9) {
                    LYRAStarMark(size: size * 3.2)
                    Text("LYRA").font(.system(size: size, weight: .light)).tracking(size * 0.55)
                }
            } else {
                HStack(spacing: size * 0.7) {
                    LYRAStarMark(size: size * 1.45)
                    Text("LYRA").font(.system(size: size, weight: .light)).tracking(size * 0.55)
                }
            }
        }
        .accessibilityElement()
        .accessibilityLabel("LYRA")
    }
}

/// The screen header from the reference: wordmark on the left, one action on the right.
struct LYRAHeaderBar<Trailing: View>: View {
    @ViewBuilder var trailing: Trailing
    var body: some View {
        HStack {
            LYRAWordmark().foregroundStyle(Theme.ink)
            Spacer()
            trailing.foregroundStyle(Theme.ink)
        }
        .frame(height: 44)
    }
}

/// A plain header icon button (bell, ellipsis, calendar, gear).
struct HeaderIconButton: View {
    var symbol: String
    var label: String
    var dot = false
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 19, weight: .light))
                .frame(width: 44, height: 44)
                .overlay(alignment: .topTrailing) {
                    if dot { Circle().fill(Theme.accent).frame(width: 7, height: 7).offset(x: -9, y: 10) }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

// MARK: - Surfaces

/// A flat card with an optional header row.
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
                    if let symbol { Image(systemName: symbol).foregroundStyle(Theme.accent).accessibilityHidden(true) }
                    Text(title).font(.headline).foregroundStyle(Theme.ink)
                    Spacer()
                    if let badge { Badge(text: badge) }
                    if chevron { Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Theme.muted) }
                }
            }
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .surface()
    }
}

/// A flat surface one step off the ground, with a hairline edge. No gradient, no glow.
struct Surface: ViewModifier {
    var raised = false
    var corner: CGFloat = Theme.corner
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: corner, style: .continuous)
        content
            .background(shape.fill(Theme.card))
            .overlay(shape.strokeBorder(Theme.cardBorder, lineWidth: 0.75))
    }
}

extension View {
    func surface(raised: Bool = false, corner: CGFloat = Theme.corner) -> some View {
        modifier(Surface(raised: raised, corner: corner))
    }
}

/// A full-width hairline, as between the reference's sections.
struct Hairline: View {
    var body: some View { Rectangle().fill(Theme.cardBorder).frame(height: 0.75).accessibilityHidden(true) }
}

/// A line-weight symbol, as the reference draws its icons. `filled` keeps the old champagne well for call sites.
struct IconWell: View {
    var symbol: String
    var size: CGFloat = 44
    var filled = false
    var tint: Color = Theme.accent
    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.46, weight: .light))
            .foregroundStyle(filled ? Theme.night : tint)
            .frame(width: size, height: size)
            .background { if filled { Circle().fill(Theme.champagne) } }
            .accessibilityHidden(true)
    }
}

/// Small capsule label, e.g. "Sample data", "Needs Shortcuts" or an urgency.
struct Badge: View {
    var text: String
    var tint: Color = Theme.muted
    var filled = false
    var body: some View {
        Text(text).font(.caption2.weight(.semibold))
            .padding(.horizontal, 8).padding(.vertical, 3)
            .foregroundStyle(filled ? Theme.night : tint)
            .background(filled ? AnyShapeStyle(Theme.champagne) : AnyShapeStyle(tint.opacity(0.14)), in: Capsule())
            .accessibilityLabel(text)
    }
}

/// The reference's segmented control (Week / Month / Year): a stone track, the selected segment in forest green.
struct PillPicker<T: Hashable & Identifiable>: View {
    var options: [T]
    var title: (T) -> String
    @Binding var selection: T
    var body: some View {
        HStack(spacing: 0) {
            ForEach(options) { o in
                Button { withAnimation(.snappy(duration: 0.22)) { selection = o } } label: {
                    Text(title(o)).font(.subheadline)
                        .lineLimit(1).minimumScaleFactor(0.8)
                        .frame(maxWidth: .infinity, minHeight: 34)
                        .foregroundStyle(selection == o ? Color(red: 0.95, green: 0.93, blue: 0.89) : Theme.ink)
                        .background {
                            if selection == o { RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Theme.forest) }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selection == o ? .isSelected : [])
            }
        }
        .padding(2)
        .background(Theme.control, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .sensoryFeedback(.selection, trigger: selection)
    }
}

/// Full-width champagne button ("Get Started").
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
            .foregroundStyle(Theme.night)
            .background(Theme.champagne, in: Capsule())
        }
        .buttonStyle(.plain)
    }
}

/// A round control on the dark screens (mute, keyboard): graphite circle, light line icon.
struct GlassCircleButton: View {
    var symbol: String
    var label: String
    var dot = false
    var dark = true
    var size: CGFloat = 44
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size * 0.36, weight: .light))
                .foregroundStyle(Theme.ink)
                .frame(width: size, height: size)
                .background(Theme.control, in: Circle())
                .overlay(alignment: .topTrailing) {
                    if dot { Circle().fill(Theme.accent).frame(width: 8, height: 8).offset(x: -size * 0.12, y: size * 0.12) }
                }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

/// The page ground: flat obsidian or ivory, whichever the screen's appearance is.
struct ScreenBackground: ViewModifier {
    func body(content: Content) -> some View {
        content
            .scrollContentBackground(.hidden)
            .listRowBackground(Theme.card)
            .background { Theme.background.ignoresSafeArea() }
            #if os(iOS)
            .navigationBarTitleDisplayMode(.large)
            #endif
    }
}

/// Kept for call sites: the flat page ground.
struct CreamBackground: View {
    var body: some View { Theme.background }
}

/// Kept for call sites: the flat black ground of the Assistant and calls.
struct NightBackground: View {
    var body: some View { Theme.night }
}

extension View {
    func screenBackground() -> some View { modifier(ScreenBackground()) }

    /// Inline navigation with the wordmark in the centre (pushed and presented pages).
    func lyraHeader() -> some View {
        self
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar { ToolbarItem(placement: .principal) { LYRAWordmark(size: 15).foregroundStyle(Theme.ink) } }
    }

    /// A screen title: the reference's serif title with an optional subtitle.
    func titled(_ title: String, subtitle: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(Theme.screenTitle).foregroundStyle(Theme.ink)
                if let subtitle { Text(subtitle).font(.subheadline).foregroundStyle(Theme.muted) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            self
        }
    }
}

// MARK: - City photograph (Home, Daily Briefing)

/// The Toronto skyline photograph, graded for the time of day: cool and soft in the morning, clear in the
/// afternoon, the photograph's own gold at sunset, dark blue at night. One photograph, four grades (until separate
/// photographs for each time of day are licensed). Static: it changes only when the time of day does.
struct CityPhoto: View {
    var phase: DayPhase = .dusk
    /// Which part of the photo stays in view when the frame is narrower than the photo (portrait screens).
    var focus: UnitPoint = .center
    var body: some View {
        // The image fills whatever frame the caller gives, without its own width pushing the layout wider.
        Color.clear
            .overlay {
                GeometryReader { g in
                    Image("Toronto").resizable().interpolation(.high).scaledToFill()
                        .colorMultiply(grade.tint)
                        .saturation(grade.saturation)
                        .brightness(grade.brightness)
                        .frame(width: g.size.width, height: g.size.height, alignment: Alignment(horizontal: focus.x < 0.4 ? .leading : focus.x > 0.6 ? .trailing : .center, vertical: .center))
                }
            }
            .overlay { if phase == .night { LinearGradient(colors: [Color(red: 0.02, green: 0.04, blue: 0.10).opacity(0.55), .clear], startPoint: .top, endPoint: .bottom) } }
            .clipped()
            .animation(.easeInOut(duration: 0.8), value: phase)
            .accessibilityLabel("Toronto skyline, \(phase.label)")
    }

    private var grade: (tint: Color, saturation: Double, brightness: Double) {
        switch phase {
        case .dawn: (Color(red: 0.96, green: 0.93, blue: 0.98), 0.85, 0.03)
        case .day: (Color(red: 0.93, green: 0.97, blue: 1.0), 0.9, 0.06)
        case .dusk: (Color(red: 1.0, green: 0.88, blue: 0.76), 1.1, -0.04)
        case .night: (Color(red: 0.55, green: 0.62, blue: 0.85), 0.7, -0.22)
        }
    }
}

extension DayPhase {
    var label: String { switch self { case .dawn: "morning"; case .day: "afternoon"; case .dusk: "evening"; case .night: "night" } }
}

/// Kept for the briefing page: the city photograph with a fade into the page.
struct LandscapeView: View {
    var phase: DayPhase
    var body: some View {
        CityPhoto(phase: phase)
            .overlay {
                LinearGradient(stops: [.init(color: .clear, location: 0.55), .init(color: Theme.background, location: 1)],
                               startPoint: .top, endPoint: .bottom)
            }
    }
}

// MARK: - Voice waveform

/// The reference's horizontal champagne waveform: dozens of fine lines that fold over one another like silk.
/// It moves only while something is happening and follows the real sound: the microphone level while listening,
/// and while LYRA speaks, the loudness of Nicole's audio at the moment it is played (or, with Apple's voice, a
/// pulse at each spoken word). Idle, muted, with Reduce Motion, in Low Power Mode or when the app isn't active it
/// is drawn once and stays still, so it costs nothing.
struct VoiceWave: View {
    var state: OrbState
    var level: Float                       // 0…1, the microphone while listening
    var lastWord: Date? = nil              // when Apple's voice last started a word (speaking)
    var speechLevel: (() -> Float?)? = nil // Nicole's playback loudness, polled each frame while speaking
    var size: CGFloat = 240
    var label: String? = nil
    var lines = 36

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var phase

    enum OrbState: Equatable { case idle, listening, thinking, speaking, muted }

    private var animating: Bool {
        !reduceMotion && phase == .active && state != .idle && state != .muted && !ProcessInfo.processInfo.isLowPowerModeEnabled
    }

    /// How much the waveform swells right now, 0…1.
    func energy(at now: Date) -> Double {
        switch state {
        case .listening: return min(Double(level) * 1.8, 1)
        case .speaking:
            if let l = speechLevel?() { return min(Double(l) * 2.2, 1) }
            return 0.25 + 0.75 * exp(-max(lastWord.map { now.timeIntervalSince($0) } ?? 1, 0) * 5)
        case .thinking: return 0.2
        case .idle, .muted: return 0
        }
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !animating)) { context in
            let t = animating ? context.date.timeIntervalSinceReferenceDate : 0
            let e = animating ? energy(at: context.date) : 0
            Canvas { ctx, sz in
                for i in 0..<lines {
                    let f = Double(i) / Double(max(lines - 1, 1))
                    ctx.stroke(Self.strand(in: sz, fraction: f, time: t, energy: e, still: state == .muted),
                               with: .linearGradient(Self.gradient, startPoint: .zero, endPoint: CGPoint(x: sz.width, y: 0)),
                               lineWidth: max(0.5, sz.height / 260))
                }
            }
            .overlay { if let label { Text(label).font(Theme.serif(size * 0.12)).foregroundStyle(Theme.ink) } }
        }
        .frame(height: size * 0.5)
        .opacity(state == .muted ? 0.45 : 1)
        .accessibilityElement()
        .accessibilityLabel(Self.label(state))
    }

    static let gradient = Gradient(stops: [
        .init(color: Color(red: 0.204, green: 0.286, blue: 0.173).opacity(0.2), location: 0),     // forest, as in the design
        .init(color: Color(red: 0.204, green: 0.286, blue: 0.173).opacity(0.85), location: 0.45),
        .init(color: Color(red: 0.204, green: 0.286, blue: 0.173), location: 0.8),
        .init(color: Color(red: 0.204, green: 0.286, blue: 0.173).opacity(0.3), location: 1),
    ])

    /// One strand. At rest the strands make the reference's shape: low on the left, rising to a crest near the
    /// right, the strands crossing over one another mid-way like a twisted ribbon. `energy` deepens the fold and
    /// `time` slides it along.
    static func strand(in size: CGSize, fraction f: Double, time: Double, energy: Double, still: Bool) -> Path {
        let w = Double(size.width), h = Double(size.height)
        let steps = 72
        let drift = still ? 0 : time * (0.9 + energy * 1.6)
        let swell = 0.10 + energy * 0.14
        var p = Path()
        for s in 0...steps {
            let x = Double(s) / Double(steps)
            let base = 0.74 - 0.50 * sin(Double.pi * x / 1.6)                                  // low left, crest near 0.8
            let twist = (f - 0.5) * 0.80 * sin(Double.pi * (x - 0.55) / 1.1) * (1 - 0.45 * x)     // strands cross mid-way
            let fold = sin(2 * Double.pi * (x * 0.8 + f * 0.1) + drift) * swell * (0.3 + 0.7 * sin(Double.pi * x))
            let y = (base + twist + fold) * h
            let pt = CGPoint(x: x * w, y: y)
            s == 0 ? p.move(to: pt) : p.addLine(to: pt)
        }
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

/// A compact waveform for small places (the briefing's play row, the "thinking" line).
struct LYRAWave: View {
    var width: CGFloat = 64
    var active = false
    var body: some View {
        VoiceWave(state: active ? .thinking : .idle, level: 0, size: width, lines: 14)
            .frame(width: width)
            .accessibilityHidden(true)
    }
}
