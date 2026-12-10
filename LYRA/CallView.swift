import LYRAKit
import SwiftUI

/// An answered LYRA alarm (or a practice one), styled like the design's night screen. Presented over the app;
/// hanging up forgets everything. The wording says "alarm", never "call from" or "incoming call" (see CallPresentation).
struct CallView: View {
    @Bindable var model: CallModel

    private var heading: String {
        switch model.purpose {
        case .jobAlert: "Urgent Update"
        case .eveningSummary: "Evening Summary"
        case .morningBriefing, nil: "Morning Briefing"
        }
    }

    var body: some View {
        VStack(spacing: 14) {
            VStack(spacing: 6) {
                LYRAWave(width: 96)
                Text("LYRA").font(.system(size: 34, weight: .light)).tracking(4)
                Text(heading).font(.title2.weight(.medium))
                Text("LYRA alarm").font(.subheadline).foregroundStyle(.white.opacity(0.7))
            }
            .foregroundStyle(.white)
            .padding(.top, 28)
            .accessibilityElement(children: .combine)

            if model.lines.isEmpty {
                // LYRA is speaking the opening; the text appears when it finishes. Static orb: no animation cost.
                Spacer(minLength: 0)
                VoiceOrb(state: .idle, level: 0, size: 210, label: nil)
                Spacer(minLength: 0)
            } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(Array(model.lines.enumerated()), id: \.offset) { _, l in
                        Text(l).font(.callout).foregroundStyle(.white.opacity(0.92))
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .padding(16)
            }
            .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: Theme.corner, style: .continuous))
            .padding(.horizontal)
            }

            HStack(spacing: 10) {
                TextField("", text: $model.followUpText, prompt: Text("Ask a follow-up").foregroundStyle(.white.opacity(0.5)))
                    .foregroundStyle(.white)
                    .onSubmit { Task { await model.send() } }
                Button { Task { await model.send() } } label: {
                    Image(systemName: "arrow.up").font(.headline).foregroundStyle(.white)
                        .frame(width: 40, height: 40).background(Theme.buttonGradient, in: Circle())
                }
                .buttonStyle(.plain)
                .disabled(model.followUpText.isEmpty)
                .accessibilityLabel("Ask")
            }
            .padding(.leading, 18).padding(.trailing, 6).padding(.vertical, 6)
            .background(Color.white.opacity(0.08), in: Capsule())
            .padding(.horizontal)

            Button { Task { await model.hangUp() } } label: {
                VStack(spacing: 8) {
                    Image(systemName: "phone.down.fill").font(.title2).foregroundStyle(.white)
                        .frame(width: 72, height: 72)
                        .background(Color(red: 0.86, green: 0.27, blue: 0.27), in: Circle())
                        .shadow(color: .red.opacity(0.35), radius: 12, y: 4)
                    Text("Hang up").font(.subheadline).foregroundStyle(.white)
                }
            }
            .buttonStyle(.plain)
            .padding(.vertical, 12)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            ZStack {
                LinearGradient(colors: [Theme.night, Theme.nightLow], startPoint: .top, endPoint: .bottom)
                RadialGradient(colors: [Theme.accent.opacity(0.35), .clear], center: .center, startRadius: 0, endRadius: 360)
            }
            .ignoresSafeArea()
        }
        .preferredColorScheme(.dark)
        .presentationDetents([.large])
    }
}
