import SwiftUI

/// The design's welcome screen. No permission is requested here: each is asked for when its feature is first used.
struct OnboardingView: View {
    @Environment(AppSettings.self) private var settings

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()
            WelcomeWave().frame(height: 220).offset(y: -60).allowsHitTesting(false)
            VStack(spacing: 0) {
                Spacer(minLength: 40)
                LYRASparkle(size: 46)
                Text("LYRA").font(.system(size: 40, weight: .light)).tracking(14).padding(.top, 18)
                Text("Your personal assistant\nfor work, opportunities,\nand everyday life.")
                    .font(.title3).multilineTextAlignment(.center).foregroundStyle(.primary.opacity(0.85))
                    .padding(.top, 18)
                Spacer(minLength: 90)
                VStack(alignment: .leading, spacing: 22) {
                    Feature(symbol: "calendar", title: "Stay organized", detail: "Events, tasks, and reminders")
                    Feature(symbol: "briefcase", title: "Track your career", detail: "Jobs, interviews, and updates")
                    Feature(symbol: "bolt", title: "Get timely insights", detail: "Daily briefings and proactive alerts")
                }
                .frame(maxWidth: 320, alignment: .leading)
                Text("Runs on this device. Nothing is sent to a server, and every action needs your yes.")
                    .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    .padding(.top, 28).padding(.horizontal, 32)
                Spacer(minLength: 28)
                PrimaryButton(title: "Get Started") { settings.onboardingComplete = true }
                    .frame(maxWidth: 360)
                    .padding(.horizontal, 28)
                    .padding(.bottom, 28)
            }
        }
    }

    private struct Feature: View {
        var symbol: String, title: String, detail: String
        var body: some View {
            HStack(spacing: 18) {
                Image(systemName: symbol).font(.title2.weight(.light)).foregroundStyle(.primary.opacity(0.85)).frame(width: 30)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.headline.weight(.medium))
                    Text(detail).font(.subheadline).foregroundStyle(.secondary)
                }
            }
            .accessibilityElement(children: .combine)
        }
    }
}

/// The soft violet wave behind the welcome text. Static: drawn once, no animation.
struct WelcomeWave: View {
    var body: some View {
        Canvas { ctx, size in
            for layer in 0..<3 {
                let l = CGFloat(layer)
                var p = Path()
                p.move(to: CGPoint(x: 0, y: size.height * (0.70 - l * 0.04)))
                p.addCurve(to: CGPoint(x: size.width, y: size.height * (0.42 + l * 0.05)),
                           control1: CGPoint(x: size.width * 0.35, y: size.height * (0.95 - l * 0.05)),
                           control2: CGPoint(x: size.width * 0.65, y: size.height * (0.20 + l * 0.06)))
                p.addLine(to: CGPoint(x: size.width, y: size.height)); p.addLine(to: CGPoint(x: 0, y: size.height)); p.closeSubpath()
                ctx.opacity = 0.22 - Double(l) * 0.05
                ctx.fill(p, with: .linearGradient(Gradient(colors: [Theme.accentDeep, Theme.accent, Color(red: 0.55, green: 0.35, blue: 0.85)]),
                                                  startPoint: .zero, endPoint: CGPoint(x: size.width, y: 0)))
            }
        }
        .mask(LinearGradient(colors: [.clear, .black, .black, .clear], startPoint: .top, endPoint: .bottom))
        .blur(radius: 6)
        .accessibilityHidden(true)
    }
}
