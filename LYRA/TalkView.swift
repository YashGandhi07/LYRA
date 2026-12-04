import LYRAKit
import SwiftUI

/// PLACEHOLDER UI for conversation. Replace with the final design; it only reads and calls TalkModel.
struct TalkView: View {
    @Bindable var model: TalkModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let note = model.voiceNote { Text(note).font(.caption).foregroundStyle(.secondary) }
            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(Array(model.transcript.enumerated()), id: \.offset) { _, turn in
                        Text("\(turn.role == .user ? "You" : "LYRA"): \(turn.text)")
                    }
                }
            }
            if let notice = model.notice { Text(notice).foregroundStyle(.secondary) }
            if let action = model.pendingConfirmation {
                VStack(alignment: .leading) {
                    Text(action.prompt)
                    HStack {
                        Button(action.kind == .clarification ? "Yes" : "Confirm") { model.confirm() }
                        Button(action.kind == .clarification ? "No" : "Cancel", role: .cancel) { model.cancel() }
                    }
                }.padding(8).border(.secondary)
            }
            Text("State: \(model.state.rawValue)").font(.caption)
            HStack {
                TextField("Say something to LYRA", text: $model.typed)
                    .onSubmit { Task { await model.send() } }
                Button("Send") { Task { await model.send() } }.disabled(model.typed.isEmpty)
            }
            HStack {
                Button("Talk") { Task { await model.talkPressed() } }
                Button("Done talking") { Task { await model.talkReleased() } }
                Button("Stop speaking") { Task { await model.stopSpeaking() } }
                Button("End conversation") { Task { await model.end() } }
            }
            Button("Allow microphone and speech…") { Task { await model.requestVoicePermissions() } }
                .font(.caption)
        }
        .padding()
    }
}
