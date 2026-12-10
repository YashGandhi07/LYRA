import LYRAKit
import SwiftUI

struct HomeView: View {
    @Bindable var talk: TalkModel
    @Bindable var briefing: BriefingModel
    @Bindable var call: CallModel
    @Environment(AppSettings.self) private var settings
    @Environment(AppRouter.self) private var router
    @Environment(SentinelFeed.self) private var feed
    @Environment(\.colorScheme) private var scheme
    @State private var ask = ""
    @State private var phase = DayPhase.at(hour: AppClock.hour())

    private var careerItems: [SentinelFeed.Item] { feed.items.filter { $0.category != .notJobRelated && feed.isNew($0) } }

    /// "Interview invitation, recruiter message, and 2 more" — each kind once.
    static func summary(_ items: [SentinelFeed.Item]) -> String {
        var kinds: [String] = []
        for i in items where !kinds.contains(i.category.label) { kinds.append(i.category.label) }
        guard !kinds.isEmpty else { return "Nothing new" }
        let shown = kinds.prefix(2).enumerated().map { $0.offset == 0 ? $0.element : $0.element.lowercased() }
        let rest = kinds.count - shown.count
        return shown.joined(separator: ", ") + (rest > 0 ? ", and \(rest) more" : "")
    }

    private var lightText: Bool { phase == .dusk || phase == .night || scheme == .dark }

    var body: some View {
        @Bindable var router = router
        NavigationStack(path: $router.homePath) {
            ScrollView {
                VStack(spacing: 0) {
                    hero
                    VStack(spacing: Theme.spacing) {
                        if let why = talk.availabilityMessage {
                            Card(title: "Apple Intelligence", symbol: "exclamationmark.triangle") {
                                Text(why).font(.callout).foregroundStyle(.secondary)
                            }
                        }
                        briefingCard
                        askField
                        if briefing.isSimulated {
                            Label("Events and tasks are sample data until you allow Calendar and Reminders in Settings → Permissions.",
                                  systemImage: "info.circle")
                                .font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    .padding(.horizontal)
                    .padding(.bottom, 24)
                }
            }
            .scrollIndicators(.hidden)
            .background(CreamBackground().ignoresSafeArea())
            .ignoresSafeArea(edges: .top)
            #if os(iOS)
            .toolbar(.hidden, for: .navigationBar)
            #endif
            .refreshable { phase = DayPhase.at(hour: AppClock.hour()); await briefing.load() }
            .task { phase = DayPhase.at(hour: AppClock.hour()); if briefing.loadedAt == nil { await briefing.load() } }
            .navigationDestination(for: AppRouter.HomeRoute.self) { route in
                switch route {
                case .briefing: BriefingView(model: briefing)
                case .settings: SettingsView(talk: talk, call: call)
                }
            }
        }
    }

    // MARK: Sections

    private var hero: some View {
        ZStack(alignment: .top) {
            SkyView(phase: phase).frame(height: 470)
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    GlassCircleButton(symbol: "slider.horizontal.3", label: "Settings") { router.homePath = [.settings] }
                    Spacer()
                    GlassCircleButton(symbol: "bell", label: feed.newImportant.isEmpty ? "Alerts" : "\(feed.newImportant.count) new alerts",
                                      dot: !feed.newImportant.isEmpty) {
                        feed.filter = .important; router.tab = .insights
                    }
                }
                VStack(spacing: 6) {
                    LYRAWave(width: 120)
                    Text("LYRA").font(.system(size: 40, weight: .light)).tracking(4)
                    Text("Your Personal AI Companion").font(.subheadline)
                }
                .foregroundStyle(lightText ? Color.white : Theme.ink)
                .frame(maxWidth: .infinity)
                .padding(.top, 2)
                .accessibilityElement(children: .combine)

                Spacer(minLength: 0)
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(DayPhase.greeting(hour: AppClock.hour(), name: settings.preferredName))
                        .font(.system(.largeTitle, design: .serif).weight(.medium))
                        .lineLimit(1).minimumScaleFactor(0.7)
                    Image(systemName: Self.sky(phase)).symbolRenderingMode(.multicolor).font(.title)
                        .accessibilityHidden(true)
                }
                .foregroundStyle(.white)
                Text(phase.subtitle).font(.callout).foregroundStyle(.white.opacity(0.9)).padding(.top, 4)
                stats.padding(.top, 18)
            }
            .shadow(color: .black.opacity(0.18), radius: 6, y: 1)
            .padding(.horizontal)
            .padding(.top, 58)
            .padding(.bottom, 14)
            .frame(height: 470 + 70, alignment: .top)
        }
    }

    private var stats: some View {
        HStack(spacing: 12) {
            StatTile(symbol: "calendar", value: briefing.upcoming.count, label: briefing.upcoming.count == 1 ? "Event" : "Events") {
                router.homePath = [.briefing]
            }
            StatTile(symbol: "checkmark.circle", value: briefing.ranked.count, label: briefing.ranked.count == 1 ? "Task" : "Tasks") {
                router.homePath = [.briefing]
            }
            StatTile(symbol: "envelope", value: careerItems.count, label: careerItems.count == 1 ? "Update" : "Updates") {
                feed.filter = .all; router.tab = .insights
            }
        }
        .shadow(color: .clear, radius: 0)
    }

    private var briefingCard: some View {
        HStack(spacing: 14) {
            Button { router.homePath = [.briefing] } label: {
                HStack(spacing: 14) {
                    IconWell(symbol: "waveform", size: 48)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(briefing.kind == .evening ? "Evening Review" : "Daily Briefing").font(.headline).foregroundStyle(Theme.ink)
                        Text(briefing.isSpeaking ? "Playing…" : briefing.kind == .evening ? "Your evening summary is ready" : "Your morning summary is ready")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Button { Task { await briefing.speak(settings: settings) } } label: {
                Image(systemName: briefing.isSpeaking ? "stop.fill" : "play.fill").font(.callout)
                    .foregroundStyle(Theme.accentDeep)
                    .frame(width: 44, height: 44)
                    .background(Theme.lavender, in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(briefing.isSpeaking ? "Stop briefing" : "Play briefing")
            .sensoryFeedback(.impact(flexibility: .soft), trigger: briefing.isSpeaking)
        }
        .padding(14)
        .surface(raised: true)
    }

    private var askField: some View {
        HStack(spacing: 10) {
            TextField("How can I help you today?", text: $ask)
                .submitLabel(.send)
                .onSubmit(sendAsk)
                .foregroundStyle(Theme.ink)
            Button { router.openVoice(listen: true) } label: {
                Image(systemName: "mic.fill").font(.title3).foregroundStyle(.white)
                    .frame(width: 52, height: 52)
                    .background(Theme.buttonGradient, in: Circle())
                    .shadow(color: Theme.accent.opacity(0.4), radius: 10, y: 4)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Talk to LYRA")
        }
        .padding(.leading, 20).padding(.trailing, 8).padding(.vertical, 8)
        .surface(corner: 34)
    }

    private func sendAsk() {
        let t = ask.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        ask = ""
        router.tab = .chat
        Task { await talk.send(t) }
    }

    static func sky(_ p: DayPhase) -> String {
        switch p { case .dawn: "sun.max.fill"; case .day: "sun.max.fill"; case .dusk: "sunset.fill"; case .night: "moon.stars.fill" }
    }
}

/// One of Home's three glass counters.
struct StatTile: View {
    var symbol: String
    var value: Int
    var label: String
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: symbol).font(.title3).foregroundStyle(Theme.accentDeep)
                Text("\(value)").font(.title2.weight(.semibold)).foregroundStyle(Theme.ink).contentTransition(.numericText())
                Text(label).font(.subheadline).foregroundStyle(Theme.ink.opacity(0.8))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
            .surface(raised: true, corner: 20)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(value) \(label)")
    }
}

struct EventRow: View {
    var event: CalendarEvent
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            RoundedRectangle(cornerRadius: 2).fill(Theme.accentSoft).frame(width: 3, height: 34)
            VStack(alignment: .leading, spacing: 2) {
                Text(event.title).font(.callout.weight(.medium)).lineLimit(1)
                Text(event.isAllDay ? "All day" : "\(event.start.formatted(date: .omitted, time: .shortened)) – \(event.end.formatted(date: .omitted, time: .shortened))")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if let loc = event.location, !loc.isEmpty {
                Text(loc).font(.caption).foregroundStyle(.tertiary).lineLimit(1)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
