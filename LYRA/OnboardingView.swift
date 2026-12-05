import SwiftUI

/// Three short pages. No permission is requested here: each one is asked for only when its feature is first used.
struct OnboardingView: View {
    @Environment(AppSettings.self) private var settings
    @State private var page = 0
    @State private var name = ""

    private let pages: [(symbol: String, title: String, text: String)] = [
        ("waveform", "Talk naturally",
         "Ask questions, plan your day and follow up in conversation, by voice or text. Say “Hey Siri, connect me to LYRA” to start talking."),
        ("sun.horizon", "Your day, organised",
         "Briefings, priorities and focus time from your calendar and reminders. LYRA uses sample data until you allow access."),
        ("briefcase", "Career updates that matter",
         "Sentinel sorts job messages you send it through Shortcuts: interviews, offers, assessments and suspicious messages."),
        ("lock.shield", "Private by design",
         "The AI runs on this device. Conversations aren't saved, nothing goes to a server, and actions always need your yes."),
    ]

    var body: some View {
        VStack(spacing: 24) {
            Spacer()
            LYRAMark(size: 64)
            let p = pages[page]
            VStack(spacing: 12) {
                Image(systemName: p.symbol).font(.system(size: 34, weight: .light)).foregroundStyle(Theme.accent)
                Text(p.title).font(.title2.weight(.semibold))
                Text(p.text).font(.body).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
            .padding(.horizontal, 28)
            .id(page)
            .transition(.opacity)

            if page == pages.count - 1 {
                TextField("What should LYRA call you? (optional)", text: $name)
                    .textFieldStyle(.roundedBorder)
                    .padding(.horizontal, 40)
                    .submitLabel(.done)
            }
            Spacer()
            HStack(spacing: 6) {
                ForEach(pages.indices, id: \.self) { i in
                    Circle().fill(i == page ? Theme.accent : Color.secondary.opacity(0.3)).frame(width: 7, height: 7)
                }
            }
            .accessibilityLabel("Page \(page + 1) of \(pages.count)")
            Button {
                if page < pages.count - 1 {
                    withAnimation(.easeInOut(duration: 0.25)) { page += 1 }
                } else {
                    settings.preferredName = name.trimmingCharacters(in: .whitespacesAndNewlines)
                    settings.onboardingComplete = true
                }
            } label: {
                Text(page < pages.count - 1 ? "Continue" : "Get started")
                    .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 14)
                    .foregroundStyle(.white)
                    .background(Theme.accent, in: RoundedRectangle(cornerRadius: Theme.corner, style: .continuous))
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 24)
            if page < pages.count - 1 {
                Button("Skip") { settings.onboardingComplete = true }.foregroundStyle(.secondary)
            }
        }
        .padding(.bottom, 24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.background.ignoresSafeArea())
    }
}
