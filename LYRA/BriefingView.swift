import LYRAKit
import SwiftUI

/// The Daily Briefing: a landscape for the time of day, a playable spoken briefing, then weather, schedule,
/// priorities, reminders, commute and the most important update. Opened from Home and by "Get my LYRA briefing".
/// Weather and commute need services LYRA doesn't use, so they say so instead of showing invented values.
struct BriefingView: View {
    @Bindable var model: BriefingModel
    @Environment(AppSettings.self) private var settings
    @Environment(AppRouter.self) private var router
    @Environment(SentinelFeed.self) private var feed

    private var phase: DayPhase { DayPhase.at(hour: AppClock.hour()) }
    private var importantUpdate: SentinelFeed.Item? {
        feed.items.first { $0.category.isImportant } ?? feed.items.first { $0.category != .notJobRelated }
    }
    private var overdue: [RankedTask] { model.ranked.filter { ($0.item.due ?? .distantFuture) < Date() } }
    private var dueToday: [RankedTask] {
        model.ranked.filter { $0.item.due.map { Calendar.current.isDateInToday($0) && $0 >= Date() } ?? false }
    }

    /// Roughly how long the spoken briefing takes (about 150 words a minute). Shown as an estimate.
    private var estimate: String {
        let words = model.lines.joined(separator: " ").split(separator: " ").count
        let seconds = max(10, Int(Double(words) / 150 * 60 / max(settings.speechRate, 0.5)))
        return seconds < 60 ? "About \(seconds) sec" : "About \(Int((Double(seconds) / 60).rounded())) min"
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                header
                VStack(alignment: .leading, spacing: 12) {
                    weather
                    schedule
                    HStack(alignment: .top, spacing: 12) { priorities; reminders }
                    unavailable(symbol: "car", title: "Commute",
                                detail: "Not connected. Travel times need your location and a maps service, which LYRA doesn't use yet.")
                    update
                    Card(title: "What LYRA will say", symbol: "text.alignleft") {
                        if let e = model.loadError { Text(e).foregroundStyle(.secondary) }
                        ForEach(Array(model.lines.enumerated()), id: \.offset) { _, l in Text(l).font(.callout).foregroundStyle(Theme.ink) }
                    }
                    Card(title: "Start my day", symbol: "sunrise") {
                        Text("A practice plan: checks your schedule and looks up the weather. Actions are simulated; LYRA has no network access, so there's no real weather.")
                            .font(.caption).foregroundStyle(.secondary)
                        Button("Run") { Task { await model.startMyDay() } }.buttonStyle(.bordered).tint(Theme.accent)
                        if let a = model.pendingConfirmation { ConfirmationCard(action: a, confirm: model.confirm, cancel: model.cancel) }
                        ForEach(Array(model.planMessages.enumerated()), id: \.offset) { _, m in Text(m).font(.callout) }
                    }
                }
                .padding(.horizontal)
                .padding(.bottom)
            }
        }
        .scrollIndicators(.hidden)
        .background(CreamBackground().ignoresSafeArea())
        .ignoresSafeArea(edges: .top)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar)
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

    // MARK: Sections

    private var header: some View {
        ZStack(alignment: .bottomLeading) {
            LandscapeView(phase: phase).frame(height: 340).frame(maxWidth: .infinity)
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    Text(model.kind == .evening ? "Evening Review" : "Daily Briefing").font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.accentSoft)
                    if model.isSimulated { Badge(text: "Sample data", tint: Theme.amber) }
                }
                Text(DayPhase.greeting(hour: AppClock.hour(), name: settings.displayName) + ".")
                    .font(.system(size: 30, weight: .semibold)).foregroundStyle(.white)
                    .lineLimit(2).minimumScaleFactor(0.7)
                Text(Date().formatted(.dateTime.weekday(.wide).day().month(.wide))).font(.callout).foregroundStyle(.white.opacity(0.75))
                playButton.padding(.top, 10)
            }
            .shadow(color: .black.opacity(0.4), radius: 8, y: 1)
            .padding(.horizontal)
            .padding(.bottom, 14)
        }
        .environment(\.colorScheme, .dark)
    }

    private var playButton: some View {
        Button { Task { await model.speak(settings: settings) } } label: {
            HStack(spacing: 12) {
                Image(systemName: model.isSpeaking ? "stop.fill" : "play.fill").font(.callout).foregroundStyle(.white)
                    .frame(width: 40, height: 40)
                    .background(Theme.buttonGradient, in: Circle())
                VStack(alignment: .leading, spacing: 1) {
                    Text(model.isSpeaking ? "Playing…" : "Listen to your briefing").font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                    Text(estimate).font(.caption).foregroundStyle(.white.opacity(0.7))
                }
                VoiceRibbon(active: model.isSpeaking, amplitude: 0.8).frame(width: 70, height: 30).opacity(model.isSpeaking ? 1 : 0.4)
            }
            .padding(.leading, 6).padding(.trailing, 14).padding(.vertical, 6)
            .background(.ultraThinMaterial, in: Capsule())
            .overlay(Capsule().strokeBorder(.white.opacity(0.18), lineWidth: 0.7))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(model.isSpeaking ? "Stop briefing" : "Play briefing")
        .sensoryFeedback(.impact(flexibility: .soft), trigger: model.isSpeaking)
    }

    private var weather: some View {
        HStack(spacing: 14) {
            IconWell(symbol: "cloud.sun", size: 44, tint: Theme.silver)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text("Weather").font(.headline).foregroundStyle(Theme.ink)
                    Badge(text: "Not connected")
                }
                Text("LYRA doesn't use a weather service yet, so it won't guess. Check the Weather app for now.")
                    .font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .surface()
        .accessibilityElement(children: .combine)
    }

    private var schedule: some View {
        Button { router.homePath.append(.schedule) } label: {
            Card(title: "Schedule", symbol: "calendar", chevron: true) {
                let events = model.upcoming.filter { !$0.isAllDay }.prefix(4)
                if events.isEmpty {
                    Text("Nothing else on your calendar today.").font(.callout).foregroundStyle(.secondary)
                } else {
                    ForEach(Array(events.enumerated()), id: \.offset) { _, e in
                        HStack(spacing: 10) {
                            Text(e.start.formatted(date: .omitted, time: .shortened)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                                .frame(width: 62, alignment: .leading)
                            RoundedRectangle(cornerRadius: 2).fill(Theme.accentSoft).frame(width: 3, height: 26)
                            Text(e.title).font(.callout).foregroundStyle(Theme.ink).lineLimit(1)
                            Spacer(minLength: 0)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
            }
        }
        .buttonStyle(.plain)
    }

    private var priorities: some View {
        Button { router.homePath.append(.tasks) } label: {
            VStack(alignment: .leading, spacing: 8) {
                Label("Priorities", systemImage: "flag").font(.headline).foregroundStyle(Theme.ink)
                if model.ranked.isEmpty { Text("Nothing pending.").font(.caption).foregroundStyle(.secondary) }
                ForEach(Array(model.ranked.prefix(3).enumerated()), id: \.offset) { i, t in
                    HStack(alignment: .top, spacing: 6) {
                        Text("\(i + 1)").font(.caption.weight(.bold)).foregroundStyle(Theme.accentSoft)
                        Text(t.item.title).font(.caption).foregroundStyle(Theme.ink).lineLimit(2)
                    }
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, minHeight: 130, alignment: .topLeading)
            .surface()
        }
        .buttonStyle(.plain)
    }

    private var reminders: some View {
        Button { router.homePath.append(.tasks) } label: {
            VStack(alignment: .leading, spacing: 8) {
                Label("Reminders", systemImage: "bell").font(.headline).foregroundStyle(Theme.ink)
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text("\(dueToday.count)").font(.title2.weight(.semibold)).foregroundStyle(Theme.ink)
                    Text("due today").font(.caption).foregroundStyle(.secondary)
                }
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text("\(overdue.count)").font(.title2.weight(.semibold)).foregroundStyle(overdue.isEmpty ? Theme.ink : Theme.urgent)
                    Text("overdue").font(.caption).foregroundStyle(.secondary)
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, minHeight: 130, alignment: .topLeading)
            .surface()
            .accessibilityElement(children: .combine)
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder private var update: some View {
        if let item = importantUpdate {
            Button { feed.markSeen(item); feed.filter = .all; router.showCareer() } label: {
                HStack(spacing: 14) {
                    IconWell(symbol: "exclamationmark.bubble", size: 44, tint: Theme.amber)
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text("Important Update").font(.headline).foregroundStyle(Theme.ink)
                            if item.isSample { Badge(text: "Sample") }
                        }
                        Text(item.title + (item.subject.isEmpty ? "" : " · \(item.subject)")).font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
                }
                .padding(16)
                .surface()
            }
            .buttonStyle(.plain)
        } else {
            unavailable(symbol: "tray", title: "Updates", detail: "No important updates. Career messages appear here when your Shortcuts automation shares them.")
        }
    }

    private func unavailable(symbol: String, title: String, detail: String) -> some View {
        HStack(spacing: 14) {
            IconWell(symbol: symbol, size: 44, tint: Theme.silver)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.headline).foregroundStyle(Theme.ink)
                Text(detail).font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(16)
        .surface()
        .accessibilityElement(children: .combine)
    }
}
