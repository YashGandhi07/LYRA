import LYRAKit
import SwiftUI

/// PLACEHOLDER UI for LYRA Call. Replace with the final design; it only reads and calls CallModel.
struct CallView: View {
    @Bindable var model: CallModel
    @State private var inbox = CallInbox.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if model.inCall {
                ScrollView { VStack(alignment: .leading) { ForEach(Array(model.lines.enumerated()), id: \.offset) { Text($0.element) } } }
                HStack {
                    TextField("Ask a follow-up", text: $model.followUpText).onSubmit { Task { await model.send() } }
                    Button("Send") { Task { await model.send() } }
                }
                Button("Hang up", role: .destructive) { Task { await model.hangUp() } }
            } else {
                Text("LYRA Call rings as an alarm. Answer it to hear your briefing and ask follow-ups.").font(.caption)
                Button("Practice call (morning briefing)") { Task { await model.answer(.morningBriefing) } }
                Stepper("Alarm hour: \(model.hour)", value: $model.hour, in: 0...23)
                Stepper("Minute: \(model.minute)", value: $model.minute, in: 0...59, step: 5)
                Button("Set LYRA alarm") { Task { await model.scheduleMorningCall() } }
                Button("Allow alarms…") { Task { await model.allowAlarms() } }.font(.caption)
                Text(model.note).font(.caption)
            }
        }
        .padding()
        .onChange(of: inbox.pending) { _, purpose in
            guard let purpose else { return }
            inbox.pending = nil
            Task { await model.answer(purpose) }
        }
    }
}
