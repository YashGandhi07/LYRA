import LYRAKit
import SwiftUI

/// The first-run welcome, shown once. Two steps: what LYRA is, then an optional name. Finishing stores the name and
/// the completed flag together, so the welcome never returns unless the user resets LYRA. No permission is
/// requested here: each is asked for when its feature is first used.
struct OnboardingView: View {
    @State private var legalDoc: String?
    @Environment(AppSettings.self) private var settings
    @State private var step = 0
    @State private var name = ""
    @FocusState private var nameFocused: Bool

    var body: some View {
        ZStack {
            NightBackground().ignoresSafeArea()
            VStack(spacing: 0) {
                Spacer(minLength: 30)
                VoiceWave(state: .idle, level: 0, size: step == 0 ? 170 : 110)
                    .animation(.smooth, value: step)
                Text("LYRA").font(.system(size: 36, weight: .light)).tracking(12).foregroundStyle(.white).padding(.top, 26)
                if step == 0 { intro } else { nameStep }
            }
            .padding(.horizontal, 28)
            .padding(.bottom, 28)
        }
        .environment(\.colorScheme, .dark)
        .sheet(item: Binding(get: { legalDoc.map(LegalSheetID.init) }, set: { legalDoc = $0?.id })) { d in
            NavigationStack {
                MarkdownDocView(name: d.id).screenBackground()
                    .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { legalDoc = nil } } }
            }
        }
    }

    private var intro: some View {
        VStack(spacing: 0) {
            Text("Your personal assistant for your day, your plans and your progress.")
                .font(.title3).multilineTextAlignment(.center).foregroundStyle(.white.opacity(0.85)).padding(.top, 14)
            Spacer(minLength: 40)
            VStack(alignment: .leading, spacing: 22) {
                Feature(symbol: "calendar", title: "Stay organised", detail: "Schedule, reminders and a daily briefing")
                Feature(symbol: "waveform", title: "Talk naturally", detail: "Ask by voice or text, on your iPhone")
                Feature(symbol: "chart.bar", title: "See your progress", detail: "Focus time and tasks, measured honestly")
            }
            .frame(maxWidth: 330, alignment: .leading)
            Text("Runs on this device. Nothing is sent to a server, and every action needs your yes.")
                .font(.footnote).foregroundStyle(.white.opacity(0.6)).multilineTextAlignment(.center)
                .padding(.top, 28)
            HStack(spacing: 14) {
                Button("Privacy Policy") { legalDoc = "legal-privacy" }
                Button("Terms") { legalDoc = "legal-terms" }
                Button("AI Disclosure") { legalDoc = "legal-ai" }
            }
            .font(.footnote).foregroundStyle(.white.opacity(0.75)).buttonStyle(.plain).padding(.top, 8)
            Spacer(minLength: 24)
            PrimaryButton(title: "Get Started") { withAnimation(.smooth) { step = 1 }; nameFocused = true }
                .frame(maxWidth: 360)
        }
    }

    private var nameStep: some View {
        VStack(spacing: 0) {
            Text("What should I call you?").font(.title2.weight(.semibold)).foregroundStyle(.white).padding(.top, 22)
            Text("Used only for greetings, on this device. You can change it later in You → Personalisation.")
                .font(.subheadline).foregroundStyle(.white.opacity(0.65)).multilineTextAlignment(.center).padding(.top, 8)
            TextField("Your name (optional)", text: $name)
                .textContentType(.givenName)
                #if os(iOS)
                .textInputAutocapitalization(.words)
                #endif
                .autocorrectionDisabled()
                .submitLabel(.done)
                .onSubmit(finish)
                .focused($nameFocused)
                .font(.title3)
                .multilineTextAlignment(.center)
                .padding(.vertical, 14).padding(.horizontal, 18)
                .surface(corner: 18)
                .padding(.top, 28)
                .frame(maxWidth: 360)
            Spacer(minLength: 24)
            PrimaryButton(title: UserName.normalized(name).isEmpty ? "Skip" : "Continue", action: finish)
                .frame(maxWidth: 360)
        }
    }

    private func finish() { settings.completeOnboarding(name: name) }

    private struct Feature: View {
        var symbol: String, title: String, detail: String
        var body: some View {
            HStack(spacing: 18) {
                IconWell(symbol: symbol, size: 42, tint: Theme.accentSoft)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.headline).foregroundStyle(.white)
                    Text(detail).font(.subheadline).foregroundStyle(.white.opacity(0.65))
                }
            }
            .accessibilityElement(children: .combine)
        }
    }
}

private struct LegalSheetID: Identifiable { let id: String }
