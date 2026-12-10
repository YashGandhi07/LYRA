import LYRAKit
import SwiftUI

/// The design's Daily Briefing: a playable spoken briefing, then schedule, key tasks and career updates.
/// Opened from Home (and by "Get my LYRA briefing").
struct BriefingView: View {
    @Bindable var model: BriefingModel
    @Environment(AppSettings.self) private var settings
    @Environment(AppRouter.self) private var router
    @Environment(SentinelFeed.self) private var feed

    private var highPriority: Int { model.ranked.filter { $0.item.priority == .high }.count }
    private var careerItems: [SentinelFeed.Item] { feed.items.filter { $0.category != .notJobRelated } }

    /// Roughly how long the spoken briefing takes (about 150 words a minute). Shown as an estimate.
    private var estimate: String {
        let words = model.lines.joined(separator: " ").split(separator: " ").count
        let seconds = max(10, Int(Double(words) / 150 * 60 / max(settings.speechRate, 0.5)))
        return seconds < 60 ? "About \(seconds) sec" : "About \(Int((Double(seconds) / 60).rounded())) min"
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.spacing) {
                HStack(spacing: 16) {
                    IconWell(symbol: "calendar", size: 58)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Daily Briefing").font(.title.weight(.bold)).foregroundStyle(Theme.ink).lineLimit(1).minimumScaleFactor(0.8)
                        HStack(spacing: 8) {
                            Text(Date().formatted(.dateTime.weekday(.wide).month(.abbreviated).day())).font(.subheadline).foregroundStyle(.secondary)
                            if model.isSimulated { Badge(text: "Sample data") }
                        }
                    }
                    Spacer(minLength: 0)
                }
                .padding(.bottom, 6)
                Divider()

                playCard.padding(.vertical, 4)

                VStack(spacing: 10) {
                    NavigationLink { ScheduleListView(model: model).screenBackground().navigationTitle("Today’s Schedule") } label: {
                        BriefingRow(symbol: "calendar", tint: Theme.urgent, title: "Today’s Schedule",
                                    detail: model.upcoming.isEmpty ? "Nothing else today"
                                    : "\(model.upcoming.count) \(model.upcoming.count == 1 ? "event" : "events"), next at \(model.upcoming[0].start.formatted(date: .omitted, time: .shortened))")
                    }
                    NavigationLink { TaskListView(model: model).screenBackground().navigationTitle("Key Tasks") } label: {
                        BriefingRow(symbol: "checkmark.circle", tint: Theme.ink, title: "Key Tasks",
                                    detail: model.ranked.isEmpty ? "No open reminders"
                                    : "\(model.ranked.count) \(model.ranked.count == 1 ? "task" : "tasks")\(highPriority > 0 ? ", \(highPriority) high priority" : "")")
                    }
                    Button { feed.filter = .all; router.tab = .insights } label: {
                        BriefingRow(symbol: "chart.line.uptrend.xyaxis", tint: Theme.ink, title: "Updates for You",
                                    detail: careerItems.isEmpty ? "No career updates yet" : HomeView.summary(careerItems))
                    }
                }
                .buttonStyle(.plain)

                Card(title: "What LYRA will say", symbol: "text.alignleft") {
                    if let e = model.loadError { Text(e).foregroundStyle(.secondary) }
                    ForEach(Array(model.lines.enumerated()), id: \.offset) { _, l in Text(l).font(.callout).foregroundStyle(Theme.ink) }
                }

                if !model.focus.isEmpty {
                    Card(title: "Suggested focus time", symbol: "timer") {
                        ForEach(model.focus) { f in
                            HStack {
                                Text(f.start.formatted(date: .omitted, time: .shortened)).font(.callout.monospacedDigit()).foregroundStyle(Theme.accent)
                                Text(f.title).font(.callout).foregroundStyle(Theme.ink)
                                Spacer()
                                Text("\(f.minutes) min").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }

                Card(title: "Start my day", symbol: "sunrise") {
                    Text("A practice plan: checks your schedule and looks up the weather. Actions are simulated; LYRA has no network access, so there's no real weather.")
                        .font(.caption).foregroundStyle(.secondary)
                    Button("Run") { Task { await model.startMyDay() } }.buttonStyle(.bordered).tint(Theme.accent)
                    if let a = model.pendingConfirmation { ConfirmationCard(action: a, confirm: model.confirm, cancel: model.cancel) }
                    ForEach(Array(model.planMessages.enumerated()), id: \.offset) { _, m in Text(m).font(.callout) }
                }
            }
            .padding()
        }
        .screenBackground()
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Picker("Briefing", selection: $model.kind) {
                    Text("Morning").tag(Briefing.Kind.morning)
                    Text("Evening").tag(Briefing.Kind.evening)
                }
                .pickerStyle(.menu)
            }
        }
        .onChange(of: model.kind) { _, _ in Task { await model.load() } }
        .refreshable { await model.load() }
        .task { if model.loadedAt == nil { await model.load() } }
        .onDisappear { Task { await model.stopSpeaking() } }
    }

    private var playCard: some View {
        Button { Task { await model.speak(settings: settings) } } label: {
            HStack(spacing: 16) {
                Image(systemName: model.isSpeaking ? "stop.fill" : "play.fill").font(.title2).foregroundStyle(.white)
                    .frame(width: 60, height: 60)
                    .background(.white.opacity(0.18), in: Circle())
                    .overlay(Circle().strokeBorder(.white.opacity(0.35), lineWidth: 1))
                VStack(alignment: .leading, spacing: 4) {
                    Text(model.kind == .evening ? "Your Evening Review" : "Your Morning Briefing").font(.headline).foregroundStyle(.white)
                    Text(model.isSpeaking ? "Playing…" : estimate).font(.subheadline).foregroundStyle(.white.opacity(0.8))
                }
                Spacer()
            }
            .padding(18)
            .frame(maxWidth: .infinity)
            .background {
                ZStack {
                    LinearGradient(colors: [Color(red: 0.36, green: 0.22, blue: 0.48), Color(red: 0.62, green: 0.40, blue: 0.68)],
                                   startPoint: .leading, endPoint: .trailing)
                    VoiceRibbon(active: model.isSpeaking, amplitude: 0.9).padding(.leading, 120).opacity(0.9)
                }
                .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            }
            .shadow(color: Theme.accentDeep.opacity(0.3), radius: 16, y: 8)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(model.isSpeaking ? "Stop briefing" : "Play briefing")
        .sensoryFeedback(.impact(flexibility: .soft), trigger: model.isSpeaking)
    }
}

private struct BriefingRow: View {
    var symbol: String, tint: Color, title: String, detail: String
    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: symbol).font(.title2).foregroundStyle(tint).frame(width: 36)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.headline).foregroundStyle(Theme.ink)
                Text(detail).font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
            }
            Spacer()
            Image(systemName: "chevron.right").font(.footnote).foregroundStyle(.secondary)
        }
        .padding(16)
        .surface()
        .contentShape(Rectangle())
    }
}

struct ScheduleListView: View {
    @Bindable var model: BriefingModel
    var body: some View {
        List {
            Section {
                if model.upcoming.isEmpty { Text("Nothing else today.").foregroundStyle(.secondary) }
                ForEach(Array(model.upcoming.enumerated()), id: \.offset) { _, e in EventRow(event: e) }
            } footer: { if model.isSimulated { Text("Sample data: Calendar access hasn't been granted.") } }
        }
        .scrollContentBackground(.hidden)
    }
}

struct TaskListView: View {
    @Bindable var model: BriefingModel
    var body: some View {
        List {
            Section {
                if model.ranked.isEmpty { Text("No open reminders.").foregroundStyle(.secondary) }
                ForEach(Array(model.ranked.enumerated()), id: \.offset) { _, t in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(t.item.title).font(.callout.weight(.medium))
                        Text(t.reason + (t.item.due.map { " · due \($0.formatted(date: .abbreviated, time: .shortened))" } ?? ""))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            } footer: { if model.isSimulated { Text("Sample data: Reminders access hasn't been granted.") } }
        }
        .scrollContentBackground(.hidden)
    }
}
