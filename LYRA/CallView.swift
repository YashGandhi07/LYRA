import LYRAKit
import SwiftUI

/// An answered LYRA alarm (or a practice one). Presented over the app; hanging up forgets everything.
struct CallView: View {
    @Bindable var model: CallModel

    var body: some View {
        VStack(spacing: 16) {
            Text(model.purpose.map(CallPresentation.alertTitle(for:)) ?? "LYRA alarm")
                .font(.subheadline).foregroundStyle(.secondary).padding(.top)
            VoiceOrb(state: .idle, level: 0, size: 120)
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(Array(model.lines.enumerated()), id: \.offset) { _, l in
                        Text(l).font(.callout).frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .padding(.horizontal)
            }
            HStack {
                TextField("Ask a follow-up", text: $model.followUpText)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { Task { await model.send() } }
                Button("Ask") { Task { await model.send() } }.disabled(model.followUpText.isEmpty)
            }
            .padding(.horizontal)
            Button(role: .destructive) { Task { await model.hangUp() } } label: {
                Label("Hang up", systemImage: "phone.down.fill").frame(maxWidth: .infinity).padding(.vertical, 6)
            }
            .buttonStyle(.borderedProminent).tint(Theme.urgent)
            .padding([.horizontal, .bottom])
        }
        .background(Theme.background.ignoresSafeArea())
        .presentationDetents([.large])
    }
}
