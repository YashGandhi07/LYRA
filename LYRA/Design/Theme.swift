import SwiftUI

// The whole visual identity lives in this file: colours, card style, badges and the voice orb. Screens only use
// these names, so matching the approved reference means changing this file, not every screen.
//
// Palette (from the written brief): deep black and charcoal, muted blue and soft violet accents, white/grey
// text, system fonts and SF Symbols. Every colour has a light-mode counterpart.

enum Theme {
    static let accent = Color.adaptive(light: (0.27, 0.36, 0.66), dark: (0.55, 0.64, 0.90))     // muted blue
    static let violet = Color.adaptive(light: (0.45, 0.36, 0.68), dark: (0.66, 0.58, 0.88))     // soft violet
    static let background = Color.adaptive(light: (0.96, 0.96, 0.97), dark: (0.03, 0.03, 0.04))
    static let card = Color.adaptive(light: (1, 1, 1), dark: (0.10, 0.10, 0.12))
    static let cardBorder = Color.adaptive(light: (0.88, 0.88, 0.90), dark: (0.17, 0.17, 0.20))
    static let urgent = Color.adaptive(light: (0.75, 0.33, 0.25), dark: (0.93, 0.55, 0.45))
    static let positive = Color.adaptive(light: (0.22, 0.55, 0.42), dark: (0.50, 0.80, 0.66))

    static let corner: CGFloat = 18
    static let spacing: CGFloat = 14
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
                    if let symbol { Image(systemName: symbol).foregroundStyle(Theme.accent) }
                    Text(title).font(.headline)
                    Spacer()
                    if let badge { Badge(text: badge) }
                }
            }
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.corner, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Theme.corner, style: .continuous).strokeBorder(Theme.cardBorder, lineWidth: 0.5))
    }
}

/// Small capsule label, e.g. "Sample data" or an urgency.
struct Badge: View {
    var text: String
    var tint: Color = .secondary
    var body: some View {
        Text(text).font(.caption2.weight(.semibold))
            .padding(.horizontal, 8).padding(.vertical, 3)
            .foregroundStyle(tint)
            .background(tint.opacity(0.12), in: Capsule())
            .accessibilityLabel(text)
    }
}

/// Screen background used by every tab.
struct ScreenBackground: ViewModifier {
    func body(content: Content) -> some View {
        content.scrollContentBackground(.hidden).background(Theme.background.ignoresSafeArea())
    }
}

extension View {
    func screenBackground() -> some View { modifier(ScreenBackground()) }
}

/// The voice orb. It moves only while something is happening (listening, thinking, speaking), follows the real
/// microphone level while listening, and is completely still when idle, when the app isn't active, or when
/// Reduce Motion is on, so it costs nothing at rest.
struct VoiceOrb: View {
    var state: OrbState
    var level: Float                // 0…1, from the microphone while listening
    var size: CGFloat = 200

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var phase

    enum OrbState: Equatable { case idle, listening, thinking, speaking, muted }

    private var animating: Bool { !reduceMotion && phase == .active && state != .idle && state != .muted }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !animating)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            let pulse: Double = switch state {
            case .listening: 0.04 + Double(level) * 0.22
            case .speaking: 0.05 + 0.04 * sin(t * 5.2)
            case .thinking: 0.03 * sin(t * 2.4)
            case .idle, .muted: 0
            }
            ZStack {
                Circle()
                    .fill(RadialGradient(colors: [Theme.accent.opacity(0.55), Theme.violet.opacity(0.35), .clear],
                                         center: .center, startRadius: size * 0.05, endRadius: size * 0.55))
                    .scaleEffect(1 + (animating ? pulse : 0))
                Circle()
                    .strokeBorder(AngularGradient(colors: [Theme.accent, Theme.violet, Theme.accent], center: .center,
                                                  angle: .degrees(animating && state == .thinking ? t * 90 : 0)),
                                  lineWidth: 1.5)
                    .padding(size * 0.18)
                    .opacity(state == .muted ? 0.35 : 0.9)
                Circle()
                    .fill(Theme.background.opacity(0.6))
                    .padding(size * 0.30)
                Image(systemName: state == .muted ? "speaker.slash" : "waveform")
                    .font(.system(size: size * 0.14, weight: .light))
                    .foregroundStyle(.primary.opacity(0.85))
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

/// The LYRA mark: a ring with one point on it. Used on the launch screen, onboarding and About.
struct LYRAMark: View {
    var size: CGFloat = 56
    var body: some View {
        ZStack {
            Circle().strokeBorder(LinearGradient(colors: [Theme.accent, Theme.violet], startPoint: .topLeading, endPoint: .bottomTrailing),
                                  lineWidth: size * 0.07)
            Circle().fill(Theme.violet).frame(width: size * 0.16).offset(x: size * 0.30, y: -size * 0.30)
            Circle().fill(Theme.accent.opacity(0.9)).frame(width: size * 0.20)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}
