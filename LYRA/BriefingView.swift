import LYRAKit
import SwiftUI

struct BriefingView: View {
    @Bindable var model: BriefingModel
    @Bindable var call: CallModel
    @Environment(AppSettings.self) private var settings
    @Environment(SentinelFeed.self) private var feed

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.spacing) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Briefing").font(.title.weight(.semibold))
                        Text(Date().formatted(.dateTime.weekday(.wide).month(.wide).day())).font(.subheadline).foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 6)
                    Picker("Briefing", selection: $model.kind) {
                        Text("Morning").tag(Briefing.Kind.morning)
                        Text("Evening").tag(Briefing.Kind.evening)
                    }
                    .pickerStyle(.segmented)
                    .onChange(of: model.kind) { _, _ in Task { await model.load() } }

                    Card(title: model.kind == .evening ? "Evening review" : "Today's overview", symbol: "text.alignleft",
                         badge: model.isSimulated ? "Sample data" : nil) {
                        if let e = model.loadError { Text(e).foregroundStyle(.secondary) }
                        ForEach(Array(model.lines.enumerated()), id: \.offset) { _, l in Text(l).font(.callout) }
                        Button { Task { await model.speak(settings: settings) } } label: {
                            Label(model.isSpeaking ? "Stop" : "Listen", systemImage: model.isSpeaking ? "stop.fill" : "play.fill")
                        }
                        .buttonStyle(.bordered)
                    }

                    Card(title: "Appointments", symbol: "calendar", badge: model.isSimulated ? "Sample data" : nil) {
                        if model.upcoming.isEmpty { Text("Nothing else today.").font(.callout).foregroundStyle(.secondary) }
                        ForEach(Array(model.upcoming.enumerated()), id: \.offset) { _, e in EventRow(event: e) }
                    }

                    Card(title: "Top priorities", symbol: "flag", badge: model.isSimulated ? "Sample data" : nil) {
                        if model.ranked.isEmpty { Text("No open reminders.").font(.callout).foregroundStyle(.secondary) }
                        ForEach(Array(model.ranked.prefix(5).enumerated()), id: \.offset) { _, t in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(t.item.title).font(.callout.weight(.medium))
                                Text(t.reason + (t.item.due.map { " · due \($0.formatted(date: .abbreviated, time: .shortened))" } ?? ""))
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }

                    Card(title: "Suggested focus periods", symbol: "timer") {
                        if model.focus.isEmpty { Text("No free blocks left today.").font(.callout).foregroundStyle(.secondary) }
                        ForEach(model.focus) { f in
                            HStack {
                                Text(f.start.formatted(date: .omitted, time: .shortened)).font(.callout.monospacedDigit()).foregroundStyle(Theme.accent)
                                Text(f.title).font(.callout)
                                Spacer()
                                Text("\(f.minutes) min").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }

                    Card(title: "Career", symbol: "briefcase") {
                        let important = feed.items.filter { $0.category.isImportant && !$0.isSample }
                        Text(important.isEmpty ? "No important career messages this session."
                             : "\(important.count) important: " + important.prefix(3).map(\.title).joined(separator: ", ") + ".")
                            .font(.callout).foregroundStyle(.secondary)
                    }

                    Card(title: "Start my day", symbol: "sunrise") {
                        Text("Checks your schedule and looks up the weather. Actions are simulated; LYRA has no network access, so the weather isn't real.")
                            .font(.caption).foregroundStyle(.secondary)
                        Button("Run") { Task { await model.startMyDay() } }.buttonStyle(.bordered)
                        if let a = model.pendingConfirmation {
                            ConfirmationCard(action: a, confirm: model.confirm, cancel: model.cancel)
                        }
                        ForEach(Array(model.planMessages.enumerated()), id: \.offset) { _, m in Text(m).font(.callout) }
                    }

                    Card(title: "Morning briefing", symbol: "bell") {
                        DatePicker("Remind me at", selection: $model.morningTime, displayedComponents: .hourAndMinute)
                        Button("Set notification") { Task { await model.scheduleMorningBriefing() } }.buttonStyle(.bordered)
                        if !model.scheduleNote.isEmpty { Text(model.scheduleNote).font(.caption).foregroundStyle(.secondary) }
                    }

                    Card(title: "LYRA wake-up alarm", symbol: "alarm") {
                        Text("Rings as an alarm (never as a phone call). Answer it and LYRA talks you through your morning.")
                            .font(.caption).foregroundStyle(.secondary)
                        DatePicker("Alarm", selection: $call.alarmTime, displayedComponents: .hourAndMinute)
                        HStack {
                            Button("Set alarm") { Task { await call.scheduleMorningCall() } }.buttonStyle(.bordered)
                            Button("Practice now") { Task { await call.answer(.morningBriefing) } }.buttonStyle(.bordered)
                        }
                        if !call.note.isEmpty { Text(call.note).font(.caption).foregroundStyle(.secondary) }
                    }
                }
                .padding()
            }
            .screenBackground()
            .lyraHeader()
            .refreshable { await model.load() }
            .task { if model.loadedAt == nil { await model.load() } }
            .onDisappear { Task { await model.stopSpeaking() } }
        }
    }
}
