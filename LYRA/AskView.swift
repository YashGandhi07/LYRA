import SwiftUI

/// PLACEHOLDER UI. One text field, one button, one result area, and a confirmation box for
/// state-changing actions. Replace this file with the final design; it only reads and calls AskModel.
struct AskView: View {
    @Bindable var model: AskModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let message = model.availabilityMessage {
                Text(message)
            }
            TextField("Ask LYRA", text: $model.request)
                .onSubmit { Task { await model.ask() } }
            Button("Ask") { Task { await model.ask() } }
                .disabled(model.isWorking || model.request.isEmpty || model.availabilityMessage != nil)
            if let action = model.pendingConfirmation {
                VStack(alignment: .leading, spacing: 8) {
                    Text(action.prompt)
                    Text("Simulated: nothing will actually happen.").font(.caption)
                    HStack {
                        Button(action.kind == .clarification ? "Yes" : "Confirm") { model.confirm() }
                        Button(action.kind == .clarification ? "No" : "Cancel", role: .cancel) { model.cancel() }
                    }
                }
                .padding(8)
                .border(.secondary)
            }
            Text(model.result)
                .textSelection(.enabled)
            Spacer()
        }
        .padding()
        .frame(minWidth: 320, minHeight: 200)
    }
}
