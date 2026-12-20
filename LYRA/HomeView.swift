import LYRAKit
import SwiftUI

/// Home, as in the reference: the greeting and date, the Toronto photograph with the morning briefing on it,
/// today's focus time and steps, and today's timeline. Then the shortcuts the reference doesn't show (career and
/// health) in the same quiet style. Always the obsidian appearance (set in RootView).
struct HomeView: View {
    @Bindable var talk: TalkModel
    @Bindable var briefing: BriefingModel
    @Bindable var call: CallModel
    @Environment(AppSettings.self) private var settings
    @Environment(AppRouter.self) private var router
    @Environment(SentinelFeed.self) private var feed
    @Environment(ActivityStore.self) private var activity
    @State private var now = Date()
    @State private var namePrompt = false
    @State private var typedName = ""
    @Environment(WeatherService.self) private var weather
    @Environment(\.scenePhase) private var scenePhase

    private var careerItems: [SentinelFeed.Item] { feed.items.filter { $0.category != .notJobRelated } }

    /// "Interview invitation, recruiter message, and 2 more": each kind once.
    static func summary(_ items: [SentinelFeed.Item]) -> String {
        var kinds: [String] = []
        for i in items where !kinds.contains(i.category.label) { kinds.append(i.category.label) }
        guard !kinds.isEmpty else { return "Nothing new" }
        let shown = kinds.prefix(2).enumerated().map { $0.offset == 0 ? $0.element : $0.element.lowercased() }
        let rest = kinds.count - shown.count
        return shown.joined(separator: ", ") + (rest > 0 ? ", and \(rest) more" : "")
    }

    // Layout chosen in onboarding or You → Personalisation.
    @AppStorage("home.briefing") private var showBriefing = true
    @AppStorage("home.schedule") private var showSchedule = true
    @AppStorage("home.health") private var showHealth = true

    var body: some View {
        @Bindable var router = router
        NavigationStack(path: $router.homePath) {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    StoneHeader(centered: false) {
                        Button { router.show(.calendar) } label: { Image(systemName: "calendar").font(.system(size: 21, weight: .light)) }
                            .foregroundStyle(Theme.ink).accessibilityLabel("Calendar")
                        Button { router.show(.notifications) } label: {
                            Image(systemName: "bell").font(.system(size: 21, weight: .light))
                                .overlay(alignment: .topTrailing) {
                                    if notices.unread > 0 {
                                        Text("\(notices.unread)").font(.system(size: 10, weight: .semibold)).foregroundStyle(.white)
                                            .frame(minWidth: 16, minHeight: 16).background(Circle().fill(Theme.accent)).offset(x: 8, y: -6)
                                    }
                                }
                        }
                        .foregroundStyle(Theme.ink)
                        .accessibilityLabel(notices.unread > 0 ? "Notifications, \(notices.unread) unread" : "Notifications")
                    }
                    // Redrawn only when the greeting changes (morning, afternoon, evening): no timer.
                    TimelineView(.explicit([now] + Greeting.nextChanges(after: now, calendar: .current))) { context in
                        Text(DayPhase.greeting(hour: AppClock.hour(at: context.date), name: settings.displayName.split(separator: " ").first.map(String.init) ?? ""))
                            .font(.system(size: 33, weight: .regular, design: .serif)).foregroundStyle(Theme.ink)
                            .lineLimit(2).minimumScaleFactor(0.7).accessibilityAddTraits(.isHeader)
                    }
                    Button { router.show(.weather) } label: {
                        HStack(spacing: 12) {
                            Image(systemName: weather.current.map { $0.condition.symbol(isDay: $0.isDay) } ?? "cloud")
                                .font(.system(size: 20, weight: .light))
                            Text(weatherLine).font(.system(size: 17))
                            Spacer()
                            Image(systemName: "chevron.right").font(.system(size: 14, weight: .medium))
                        }
                        .foregroundStyle(Theme.ink).padding(.horizontal, 16).frame(height: 44)
                        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.ink.opacity(0.12)))
                    }
                    .buttonStyle(.plain)
                    Image("Toronto").resizable().scaledToFill()
                        .frame(maxWidth: .infinity).frame(height: 228).clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .accessibilityLabel("Toronto skyline with the CN Tower")
                    StoneSection(text: "Next up")
                    Button { router.show(.calendar) } label: {
                        HStack(spacing: 12) {
                            Rectangle().fill(Theme.accent).frame(width: 3).padding(.vertical, 6)
                            VStack(alignment: .leading, spacing: 3) {
                                if let e = briefing.upcoming.first {
                                    Text("\(e.isAllDay ? "All day" : e.start.formatted(date: .omitted, time: .shortened))  ·  \(e.title)")
                                        .font(.system(size: 17, weight: .medium))
                                    if let loc = e.location, !loc.isEmpty { Text(loc).font(.system(size: 15)).foregroundStyle(Theme.ink.opacity(0.75)) }
                                } else {
                                    Text("Nothing else scheduled today").font(.system(size: 17))
                                }
                            }
                            Spacer()
                            Image(systemName: "chevron.right").font(.system(size: 14, weight: .medium))
                        }
                        .foregroundStyle(Theme.ink).padding(.horizontal, 14).padding(.vertical, 10)
                        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.card))
                    }
                    .buttonStyle(.plain)
                    Button { router.show(.calendar) } label: {
                        HStack(spacing: 6) { Text("View your day"); Image(systemName: "chevron.right").font(.caption) }
                            .font(.system(size: 17)).foregroundStyle(Theme.ink)
                    }
                    .padding(.leading, 12)
                    if briefing.isSimulated {
                        Text("Calendar events appear after you allow Calendar in You → Security & privacy.")
                            .font(.caption).foregroundStyle(Theme.muted)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 24)
            }
            .scrollIndicators(.hidden)
            .background(Theme.background.ignoresSafeArea())
            #if os(iOS)
            .toolbar(.hidden, for: .navigationBar)
            #endif
            .refreshable { now = Date(); await briefing.load(); await weather.refresh(userAsked: true) }
            .task { now = Date(); notices.refresh(); if briefing.loadedAt == nil { await briefing.load() } }
            .onChange(of: scenePhase) { _, p in if p == .active { now = Date(); notices.refresh() } }
            .navigationDestination(for: AppRouter.HomeRoute.self) { route in
                switch route {
                case .briefing: BriefingView(model: briefing)
                case .schedule: ScheduleView(briefing: briefing)
                case .tasks: TasksView(briefing: briefing)
                case .career: SentinelView()
                case .nutrition: NutritionView().screenBackground().navigationTitle("Nutrition")
                case .calendar: CalendarScreen()
                case .notifications: NotificationsScreen()
                case .weather: WeatherScreen()
                case .you: YouScreen(talk: talk, call: call)
                case .automations: AutomationsView(call: call)
                case .insights: InsightsView()
                case .scanBarcode: ScanBarcodeScreen()
                case .scanMeal: ScanMealScreen()
                case .walletStudio: WalletStudioDesignsScreen()
                case .intelligence: IntelligenceView()
                case .payments: PaymentsScreen()
                }
            }
        }
    }

    @State private var notices = NotificationCentreStore.shared

    private var weatherLine: String {
        let date = now.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
        guard weather.isEnabled, let w = weather.current else { return date }
        return "\(date)  ·  \(Temperature.short(w.temperature)) \(w.condition.label)"
    }

    private func greeting(hour: Int) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(DayPhase.greeting(hour: hour, name: settings.displayName))
                .font(Theme.serif(33)).foregroundStyle(Theme.ink)
                .lineLimit(2).minimumScaleFactor(0.7)
                .accessibilityAddTraits(.isHeader)
            HStack(spacing: 6) {
                Text(now.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day().year()))
                if let w = weather.current, weather.isEnabled {
                    Text("·"); Text("\(Temperature.short(w.temperature)) \(w.condition.label)").lineLimit(1)
                }
            }
            .font(.callout).foregroundStyle(Theme.muted)
            if settings.shouldOfferName {
                HStack(spacing: 14) {
                    Button("Add your name for greetings") { namePrompt = true }.foregroundStyle(Theme.accent)
                    Button("Not now") { settings.answerNameOffer("") }.foregroundStyle(Theme.muted)
                }
                .font(.footnote).buttonStyle(.plain).padding(.top, 4)
            }
        }
        .alert("Your name", isPresented: $namePrompt) {
            TextField("First name", text: $typedName).textContentType(.givenName)
            Button("Not now", role: .cancel) { settings.answerNameOffer("") }
            Button("Save") { settings.answerNameOffer(typedName) }
        } message: { Text("Used in greetings and on your card. Stored on this iPhone only. You can change it in You → Personalisation.") }
    }

    /// Focus time today (LYRA's own sessions) and steps (Apple Health, if connected). Missing data says so.
    private var stats: some View {
        let focus = ProductivityReport(range: .today, records: activity.records, reminders: [], events: [],
                                       isTracking: activity.isTracking, now: now, calendar: .current).workMinutes
        let steps = HealthKitService.shared.today.steps
        return HStack(alignment: .top, spacing: 0) {
            Button { router.tab = .focus } label: {
                StatBlock(symbol: "scope", title: "Focus") {
                    if activity.isTracking || focus > 0 {
                        HoursMinutes(minutes: Int(focus.rounded()))
                    } else {
                        Text("Start a session").font(.callout).foregroundStyle(Theme.muted)
                    }
                }
            }
            .buttonStyle(.plain)
            Rectangle().fill(Theme.cardBorder).frame(width: 0.75, height: 52).padding(.horizontal, 14)
            Button { router.homePath = [.nutrition] } label: {
                StatBlock(symbol: "figure.walk", title: "Activity") {
                    if let steps {
                        HStack(alignment: .firstTextBaseline, spacing: 5) {
                            Text(Int(steps).formatted()).font(.system(.title, weight: .light)).foregroundStyle(Theme.ink).contentTransition(.numericText())
                            Text("steps").font(.callout).foregroundStyle(Theme.ink.opacity(0.85))
                        }
                    } else {
                        Text("Connect Health").font(.callout).foregroundStyle(Theme.muted).lineLimit(1)
                    }
                }
            }
            .buttonStyle(.plain)
        }
    }

    private var today: some View {
        let entries = TimelineEntry.build(events: briefing.events, reminders: briefing.ranked.map(\.item), now: now, calendar: .current)
        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Text("Today").font(.system(size: 21, weight: .regular)).foregroundStyle(Theme.ink).accessibilityAddTraits(.isHeader)
                Spacer()
                Button { router.homePath = [.schedule] } label: {
                    HStack(spacing: 3) { Text("View week"); Image(systemName: "chevron.right").font(.caption2.weight(.semibold)) }
                        .font(.footnote).foregroundStyle(Theme.accent)
                }
                .buttonStyle(.plain)
            }
            if entries.isEmpty {
                Text("Nothing else planned today. Enjoy the space, or ask LYRA to help you plan.")
                    .font(.callout).foregroundStyle(Theme.muted).padding(.bottom, 10)
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(entries.enumerated()), id: \.offset) { i, e in
                        TimelineRow(entry: e, first: i == 0, last: i == entries.count - 1) {
                            guard let idx = e.reminderIndex, briefing.ranked.indices.contains(idx) else { return }
                            Task { _ = await briefing.setCompleted(briefing.ranked[idx], true) }
                        } open: {
                            router.homePath = [e.kind == .task ? .tasks : .schedule]
                        }
                    }
                }
            }
        }
    }

    private var shortcuts: some View {
        let todayLog = NutritionStore.shared.today()
        let kcal = todayLog?.totals.amounts[.energy]
        let goal = NutritionStore.shared.goals.energy
        let nutrition = kcal.map { "\((todayLog?.totals.isLowerBound(.energy) ?? false) ? "≥ " : "")\(Int($0.rounded())) kcal eaten" + (goal.map { " of \(Int($0))" } ?? "") }
        return VStack(spacing: 0) {
            QuietRow(symbol: "briefcase", title: "Career", detail: careerItems.isEmpty ? "No career updates this session" : Self.summary(careerItems),
                     badge: feed.newImportant.isEmpty ? nil : "\(feed.newImportant.count) important") {
                feed.filter = .all; router.showCareer()
            }
            Hairline().padding(.leading, 40)
            QuietRow(symbol: "fork.knife", title: "Health & Nutrition", detail: nutrition ?? "Nothing logged today",
                     badge: todayLog?.hasEstimates == true ? "Estimate" : nil) { router.homePath = [.nutrition] }
        }
    }
}

/// The photograph with "Play briefing · about 2 min" on it. Tapping the photo opens the briefing; the round
/// button plays it aloud (and stops it).
struct BriefingHero: View {
    var briefing: BriefingModel
    var phase: DayPhase = DayPhase.at(hour: AppClock.hour())
    @AppStorage("home.background") private var background = "toronto"
    @Environment(AppSettings.self) private var settings
    @Environment(AppRouter.self) private var router

    private var lengthLabel: String? {
        let s = SpokenLength.seconds(briefing.lines.joined(separator: " "), speed: settings.speechRate * settings.speakingStyle.rateScale)
        return s > 0 ? SpokenLength.label(seconds: s) : nil
    }

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            Button { router.homePath = [.briefing] } label: {
                if background == "minimal" { Rectangle().fill(Theme.card) } else { CityPhoto(phase: phase) }
            }
                .buttonStyle(.plain)
                .accessibilityLabel("Open \(briefing.kind == .evening ? "evening review" : "daily briefing")")
            LinearGradient(colors: [.clear, .black.opacity(0.45)], startPoint: .center, endPoint: .bottom).allowsHitTesting(false)
            Button { Task { briefing.isSpeaking ? await briefing.stopSpeaking() : await briefing.speak(settings: settings) } } label: {
                HStack(spacing: 10) {
                    Image(systemName: briefing.isSpeaking ? "stop.fill" : "play.fill")
                        .font(.system(size: 14)).foregroundStyle(Color(red: 0.12, green: 0.11, blue: 0.10))
                        .frame(width: 34, height: 34).background(Color(red: 0.96, green: 0.94, blue: 0.91), in: Circle())
                    Text(briefing.isSpeaking ? "Playing briefing" : ["Play \(briefing.kind == .evening ? "review" : "briefing")", lengthLabel].compactMap { $0 }.joined(separator: " · "))
                        .font(.subheadline.weight(.medium)).foregroundStyle(.white)
                    if briefing.isSpeaking { LYRAWave(width: 46, active: true).frame(height: 18) }
                }
                .padding(14)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(briefing.loadedAt == nil)
            .accessibilityLabel(briefing.isSpeaking ? "Stop briefing" : "Play briefing" + (lengthLabel.map { ", \($0)" } ?? ""))
            .sensoryFeedback(.impact(flexibility: .soft), trigger: briefing.isSpeaking)
        }
        .frame(height: 204)
        .frame(maxWidth: .infinity)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .environment(\.colorScheme, .dark)
    }
}

/// "3 h 24 m" with the units smaller, as in the reference.
struct HoursMinutes: View {
    var minutes: Int
    var size: CGFloat = 25
    @ScaledMetric(relativeTo: .title) private var scale: CGFloat = 1
    var body: some View {
        let h = minutes / 60, m = minutes % 60, size = size * scale
        HStack(alignment: .firstTextBaseline, spacing: 3) {
            if h > 0 { Text("\(h)").font(.system(size: size, weight: .light)); Text("h").font(.callout); Text("").frame(width: 2) }
            Text("\(m)").font(.system(size: size, weight: .light)); Text("m").font(.callout)
        }
        .foregroundStyle(Theme.ink)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Duration.seconds(minutes * 60).formatted(.units(allowed: [.hours, .minutes], width: .wide)))
    }
}

private struct StatBlock<Value: View>: View {
    var symbol: String
    var title: String
    @ViewBuilder var value: Value
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Image(systemName: symbol).font(.system(size: 16, weight: .light)).foregroundStyle(Theme.accent)
                Text(title).font(.subheadline).foregroundStyle(Theme.ink.opacity(0.85))
            }
            value.padding(.leading, 26)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// One line of Today: a time, a dot on a thin vertical line, the title and detail, and a trailing symbol (or,
/// for a reminder, a box that ticks it off in Reminders).
private struct TimelineRow: View {
    var entry: TimelineEntry
    var first: Bool
    var last: Bool
    var complete: () -> Void
    var open: () -> Void
    @State private var ticked = false
    @ScaledMetric(relativeTo: .caption) private var timeWidth: CGFloat = 62

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            VStack(spacing: 0) {
                Rectangle().fill(Theme.muted.opacity(first ? 0 : 0.55)).frame(width: 1, height: entry.kind == .task ? 3 : 6)
                Circle().fill(entry.kind == .task ? Theme.accent : Theme.muted)
                    .frame(width: entry.kind == .task ? 11 : 6, height: entry.kind == .task ? 11 : 6)
                Rectangle().fill(Theme.muted.opacity(last ? 0 : 0.55)).frame(width: 1).frame(maxHeight: .infinity)
            }
            .frame(width: 16)
            Button(action: open) {
                HStack(alignment: .top, spacing: 12) {
                    if entry.kind == .event, let t = entry.time {
                        Text(t.formatted(date: .omitted, time: .shortened)).font(.caption).foregroundStyle(Theme.ink.opacity(0.85))
                            .lineLimit(1).fixedSize().frame(minWidth: timeWidth, alignment: .leading).padding(.top, 2)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(entry.title).font(.subheadline).foregroundStyle(Theme.ink).lineLimit(1)
                            .strikethrough(ticked, color: Theme.muted)
                        if let d = entry.kind == .task ? entry.time.map(Self.due) : entry.detail {
                            Text(d).font(.caption).foregroundStyle(Theme.muted).lineLimit(1)
                        }
                    }
                    Spacer(minLength: 8)
                }
                .padding(.leading, 10)
                .padding(.bottom, 14)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            trailing.padding(.top, 1)
        }
        .padding(.bottom, 0)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder private var trailing: some View {
        switch entry.kind {
        case .task:
            Button { ticked = true; complete() } label: {
                Image(systemName: ticked ? "checkmark.square" : "square").font(.system(size: 19, weight: .light)).foregroundStyle(Theme.ink.opacity(0.8))
                    .frame(width: 32, height: 28)
            }
            .buttonStyle(.plain)
            .disabled(ticked || entry.reminderIndex == nil)
            .sensoryFeedback(.success, trigger: ticked)
            .accessibilityLabel("Mark \(entry.title) as done")
        case .event:
            Image(systemName: entry.place == .video ? "video" : entry.place == .location ? "mappin.and.ellipse" : "calendar")
                .font(.system(size: 16, weight: .light)).foregroundStyle(Theme.ink.opacity(0.8))
                .frame(width: 32, height: 28)
                .accessibilityHidden(true)
        }
    }

    static func due(_ d: Date) -> String {
        d < Date() ? "Overdue · \(d.formatted(date: .omitted, time: .shortened))" : "Before \(d.formatted(date: .omitted, time: .shortened))"
    }
}

/// QuietRow's look without the button, for NavigationLinks.
struct QuietRowLabel: View {
    var symbol: String
    var title: String
    var detail: String? = nil
    var value: String? = nil
    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: symbol).font(.system(size: 18, weight: .light)).foregroundStyle(Theme.accent).frame(width: 26)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.body).foregroundStyle(Theme.ink)
                if let detail { Text(detail).font(.footnote).foregroundStyle(Theme.muted).lineLimit(2) }
            }
            Spacer(minLength: 8)
            if let value { Text(value).font(.subheadline).foregroundStyle(Theme.muted).lineLimit(1) }
            Image(systemName: "chevron.right").font(.footnote.weight(.medium)).foregroundStyle(Theme.muted)
        }
        .padding(.vertical, 13)
        .contentShape(Rectangle())
    }
}

/// A quiet list row: line icon, title and detail, optional badge, chevron. The whole row is the button.
struct QuietRow: View {
    var symbol: String
    var title: String
    var detail: String?
    var badge: String? = nil
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: symbol).font(.system(size: 18, weight: .light)).foregroundStyle(Theme.accent).frame(width: 26)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.body).foregroundStyle(Theme.ink)
                    if let detail { Text(detail).font(.footnote).foregroundStyle(Theme.muted).lineLimit(1) }
                }
                Spacer(minLength: 8)
                if let badge { Badge(text: badge, tint: Theme.accent) }
                Image(systemName: "chevron.right").font(.footnote.weight(.medium)).foregroundStyle(Theme.muted)
            }
            .padding(.vertical, 13)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// Today's plan: the rest of today's events and LYRA's suggested focus blocks, in time order.
struct TodayPlanCard: View {
    var briefing: BriefingModel
    var open: () -> Void

    struct Entry: Identifiable {
        let id = UUID()
        var time: Date
        var title: String
        var detail: String
        var isFocus: Bool
    }

    static func entries(_ b: BriefingModel) -> [Entry] {
        let events = b.upcoming.filter { !$0.isAllDay }.map {
            Entry(time: $0.start, title: $0.title, detail: "\($0.start.formatted(date: .omitted, time: .shortened)) – \($0.end.formatted(date: .omitted, time: .shortened))", isFocus: false)
        }
        let focus = b.focus.map { Entry(time: $0.start, title: $0.title, detail: "Suggested focus · \($0.minutes) min", isFocus: true) }
        return (events + focus).sorted { $0.time < $1.time }
    }

    var body: some View {
        let list = Self.entries(briefing).prefix(5)
        Button(action: open) {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Today's Plan").font(.headline).foregroundStyle(Theme.ink)
                    Spacer()
                    Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
                }
                if list.isEmpty {
                    Text("Nothing else planned today. Enjoy the space, or ask LYRA to help you plan.")
                        .font(.callout).foregroundStyle(.secondary)
                } else {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(list.enumerated()), id: \.element.id) { i, e in
                            HStack(alignment: .top, spacing: 12) {
                                Text(e.time.formatted(date: .omitted, time: .shortened))
                                    .font(.caption.monospacedDigit()).foregroundStyle(.secondary).frame(width: 64, alignment: .leading)
                                VStack(spacing: 0) {
                                    Circle().fill(e.isFocus ? Theme.teal : Theme.accentSoft).frame(width: 9, height: 9).padding(.top, 3)
                                    if i < list.count - 1 { Rectangle().fill(Theme.cardBorder.opacity(0.5)).frame(width: 1).frame(maxHeight: .infinity) }
                                }
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(e.title).font(.subheadline.weight(.medium)).foregroundStyle(Theme.ink).lineLimit(1)
                                    Text(e.detail).font(.caption).foregroundStyle(.secondary)
                                }
                                .padding(.bottom, 12)
                                Spacer(minLength: 0)
                            }
                            .accessibilityElement(children: .combine)
                        }
                    }
                }
            }
            .padding(16)
            .surface()
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// Calendar card destination: today's full schedule.
struct ScheduleView: View {
    var briefing: BriefingModel
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if briefing.isSimulated { Badge(text: "Sample data", tint: Theme.amber) }
                Card(title: "Today", symbol: "calendar") {
                    if briefing.events.isEmpty {
                        Text("No events today.").font(.callout).foregroundStyle(.secondary)
                    } else {
                        ForEach(Array(briefing.events.enumerated()), id: \.offset) { EventRow(event: $0.element).opacity($0.element.end < Date() ? 0.5 : 1) }
                    }
                }
                if !briefing.focus.isEmpty {
                    Card(title: "Suggested focus blocks", symbol: "scope") {
                        ForEach(briefing.focus) { f in
                            HStack {
                                Text(f.title).font(.callout)
                                Spacer()
                                Text("\(f.start.formatted(date: .omitted, time: .shortened)) · \(f.minutes) min").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        Text("Free time between your events, matched to your most important tasks.").font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            .padding()
        }
        .screenBackground()
        .navigationTitle("Schedule")
        .refreshable { await briefing.load() }
    }
}

/// Reminders card destination: open tasks in LYRA's priority order (read-only).
struct TasksView: View {
    var briefing: BriefingModel
    @State private var showNew = false
    @State private var undo: RankedTask?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if briefing.isSimulated { Badge(text: "Sample data", tint: Theme.amber) }
                Card(title: "Pending, most important first", symbol: "checklist") {
                    if briefing.ranked.isEmpty {
                        Text("Nothing pending. Nice.").font(.callout).foregroundStyle(.secondary)
                    } else {
                        ForEach(Array(briefing.ranked.enumerated()), id: \.offset) { _, t in row(t) }
                    }
                }
                if let undo {
                    HStack {
                        Text("Marked “\(undo.item.title)” as done.").font(.callout).lineLimit(2)
                        Spacer()
                        Button("Undo") { Task { await briefing.setCompleted(undo, false); self.undo = nil } }.buttonStyle(.bordered)
                    }
                    .padding(12).surface()
                }
                if let e = briefing.changeError { Label(e, systemImage: "exclamationmark.triangle").font(.callout).foregroundStyle(Theme.amber) }
                Text(briefing.isSimulated
                     ? "These are samples. Allow Reminders in Settings → Privacy & Permissions to see and tick off your own."
                     : "Tap a circle to mark a reminder done in the Reminders app. LYRA changes a reminder only when you tap.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            .padding()
        }
        .screenBackground()
        .navigationTitle("Reminders")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { showNew = true } label: { Image(systemName: "plus") }
                    .accessibilityLabel("New reminder")
                    .disabled(briefing.isSimulated)
            }
        }
        .sheet(isPresented: $showNew) { NewReminderSheet(briefing: briefing) }
        .refreshable { await briefing.load() }
    }

    private func row(_ t: RankedTask) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Button {
                Task { if await briefing.setCompleted(t, true) { undo = t } }
            } label: {
                Image(systemName: "circle").font(.title3).foregroundStyle(Theme.accentSoft)
            }
            .buttonStyle(.plain)
            .disabled(t.item.identifier == nil)
            .accessibilityLabel("Mark \(t.item.title) as done")
            VStack(alignment: .leading, spacing: 2) {
                Text(t.item.title).font(.callout).foregroundStyle(Theme.ink)
                if let due = t.item.due {
                    Text(due < Date() ? "Overdue · \(due.formatted(date: .abbreviated, time: .shortened))" : "Due \(due.formatted(date: .abbreviated, time: .shortened))")
                        .font(.caption).foregroundStyle(due < Date() ? Theme.urgent : .secondary)
                }
            }
            Spacer(minLength: 0)
        }
    }
}

/// Adds a reminder to the default Reminders list. Only what the user types here goes in.
struct NewReminderSheet: View {
    var briefing: BriefingModel
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var hasDue = false
    @State private var due = Calendar.current.date(byAdding: .hour, value: 2, to: Date()) ?? Date()
    @State private var priority: ReminderItem.Priority = .none
    @State private var problem: String?
    @State private var saving = false

    var body: some View {
        NavigationStack {
            Form {
                TextField("Title", text: $title)
                Toggle("Due date", isOn: $hasDue)
                if hasDue { DatePicker("Due", selection: $due, in: Date()...) }
                Picker("Priority", selection: $priority) {
                    Text("None").tag(ReminderItem.Priority.none)
                    Text("Low").tag(ReminderItem.Priority.low)
                    Text("Medium").tag(ReminderItem.Priority.medium)
                    Text("High").tag(ReminderItem.Priority.high)
                }
                if let problem { Text(problem).foregroundStyle(Theme.urgent) }
                Section { Text("Saved to your default list in the Reminders app.").font(.footnote).foregroundStyle(.secondary) }
            }
            .navigationTitle("New Reminder")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") {
                        saving = true
                        Task {
                            problem = await briefing.addReminder(ReminderDraft(title: title, due: hasDue ? due : nil, priority: priority))
                            saving = false
                            if problem == nil { dismiss() }
                        }
                    }
                    .disabled(saving || UserName.normalized(title).isEmpty)
                }
            }
        }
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
