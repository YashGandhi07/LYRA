import LYRAKit
import SwiftUI

/// PLACEHOLDER UI for briefings and plans. Replace with the final design; it only reads and calls TodayModel.
struct TodayView: View {
    @Bindable var model: TodayModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Button("Morning briefing") { Task { await model.load(.morning) } }
                    Button("Daily summary") { Task { await model.load(.daily) } }
                    Button("Evening summary") { Task { await model.load(.evening) } }
                }
                Text(model.briefing).textSelection(.enabled)
                Button("Start my day (plan)") { Task { await model.startMyDay() } }
                ForEach(Array(model.planMessages.enumerated()), id: \.offset) { _, m in Text(m) }
                if let action = model.pendingConfirmation {
                    VStack(alignment: .leading) {
                        Text(action.prompt)
                        HStack {
                            Button("Confirm") { model.confirm() }
                            Button("Cancel", role: .cancel) { model.cancel() }
                        }
                    }.padding(8).border(.secondary)
                }
                Divider()
                Stepper("Briefing hour: \(model.morningHour)", value: $model.morningHour, in: 0...23)
                Stepper("Minute: \(model.morningMinute)", value: $model.morningMinute, in: 0...59, step: 5)
                Toggle("Use an alarm (iPhone)", isOn: $model.useAlarm)
                Button("Schedule morning briefing") { Task { await model.scheduleMorningBriefing() } }
                Text(model.scheduleNote).font(.caption)
                Button("Allow notifications…") { Task { await model.allowNotifications() } }.font(.caption)
            }
            .padding()
        }
    }
}
