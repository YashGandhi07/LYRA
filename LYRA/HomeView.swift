import LYRAKit
import SwiftUI

struct HomeView: View {
    @Bindable var talk: TalkModel
    @Bindable var briefing: BriefingModel
    @Bindable var call: CallModel
    @Environment(AppSettings.self) private var settings
    @Environment(AppRouter.self) private var router
    @Environment(SentinelFeed.self) private var feed
    @Environment(ActivityStore.self) private var activity
    @State private var phase = DayPhase.at(hour: AppClock.hour())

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
                        grid
                        careerCard
                        nutritionCard
                        briefingCard
                        TodayPlanCard(briefing: briefing) { router.homePath = [.schedule] }
                        if briefing.isSimulated {
                            Label("Events and tasks are sample data until you allow Calendar and Reminders in You → Privacy & Permissions.",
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
                case .schedule: ScheduleView(briefing: briefing)
                case .tasks: TasksView(briefing: briefing)
                case .career: SentinelView()
                case .nutrition: NutritionView().screenBackground().navigationTitle("Health & Nutrition")
                }
            }
        }
    }

    // MARK: Sections

    private var hero: some View {
        ZStack(alignment: .top) {
            SkyView(phase: phase).frame(height: 380)
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    GlassCircleButton(symbol: "square.grid.2x2", label: "Settings and voice") { router.tab = .you }
                    Spacer()
                    LYRAWordmark(size: 18).foregroundStyle(.white)
                    Spacer()
                    GlassCircleButton(symbol: "bell", label: feed.newImportant.isEmpty ? "Updates" : "\(feed.newImportant.count) new important updates",
                                      dot: !feed.newImportant.isEmpty) {
                        feed.filter = feed.newImportant.isEmpty ? .all : .important
                        router.showCareer()
                    }
                }
                Spacer(minLength: 0)
                Text(greeting)
                    .font(.system(size: 34, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(2).minimumScaleFactor(0.7)
                    .accessibilityAddTraits(.isHeader)
                Text(phase.subtitle).font(.callout).foregroundStyle(.white.opacity(0.75)).padding(.top, 6)
                Text(Date.now.formatted(.dateTime.weekday(.wide).day().month(.wide)))
                    .font(.footnote.weight(.medium)).foregroundStyle(Theme.accentSoft).padding(.top, 2)
            }
            .shadow(color: .black.opacity(0.35), radius: 8, y: 1)
            .padding(.horizontal)
            .padding(.top, 58)
            .padding(.bottom, 26)
            .frame(height: 380, alignment: .top)
        }
        .environment(\.colorScheme, .dark)
    }

    /// "Good morning, Yash." The full stop is the reference's; without a name it's just "Good morning."
    private var greeting: String { DayPhase.greeting(hour: AppClock.hour(), name: settings.displayName) + "." }

    private var grid: some View {
        let pending = briefing.ranked.count
        let todayWork = ProductivityReport(range: .today, records: activity.records, reminders: [], events: [],
                                           isTracking: activity.isTracking, now: Date(), calendar: .current).workMinutes
        return Grid(horizontalSpacing: 12, verticalSpacing: 12) {
            GridRow {
                HomeTile(symbol: "calendar", tint: Theme.accentSoft, title: "Calendar",
                         value: "\(briefing.upcoming.count)", detail: briefing.upcoming.count == 1 ? "event left today" : "events left today") {
                    router.homePath = [.schedule]
                }
                HomeTile(symbol: "checklist", tint: Theme.teal, title: "Reminders",
                         value: "\(pending)", detail: "pending") { router.homePath = [.tasks] }
            }
            GridRow {
                HomeTile(symbol: "bubble.left.and.text.bubble.right", tint: Theme.silver, title: "Messages",
                         value: feed.items.isEmpty ? "–" : "\(feed.newCount)",
                         detail: feed.items.isEmpty ? "shared via Shortcuts" : "new to review") {
                    feed.filter = .all; router.showCareer()
                }
                HomeTile(symbol: "chart.line.uptrend.xyaxis", tint: Theme.amber, title: "Updates",
                         value: activity.isTracking ? Duration.seconds(todayWork * 60).formatted(.units(allowed: [.hours, .minutes], width: .narrow)) : "–",
                         detail: activity.isTracking ? "focused today" : "start a session") { router.tab = .insights }
            }
        }
    }

    private var careerCard: some View {
        Button { feed.filter = .all; router.showCareer() } label: {
            HStack(spacing: 12) {
                IconWell(symbol: "briefcase", size: 36, tint: Theme.silver)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Career").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                    Text(careerItems.isEmpty ? "No career updates this session" : Self.summary(careerItems))
                        .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if !feed.newImportant.isEmpty { Badge(text: "\(feed.newImportant.count) important", tint: Theme.accentSoft) }
                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
            }
            .padding(12)
            .surface()
        }
        .buttonStyle(.plain)
    }

    /// Calories eaten today (from LYRA's log) and steps (from Apple Health, if connected). Never combined.
    private var nutritionCard: some View {
        let today = NutritionStore.shared.today()
        let kcal = today?.totals.amounts[.energy]
        let steps = HealthKitService.shared.today.steps
        let goal = NutritionStore.shared.goals.energy
        var parts: [String] = []
        if let kcal { parts.append("\((today?.totals.isLowerBound(.energy) ?? false) ? "≥ " : "")\(Int(kcal.rounded())) kcal eaten" + (goal.map { " of \(Int($0))" } ?? "")) }
        if let steps { parts.append("\(Int(steps).formatted()) steps") }
        return Button { router.homePath = [.nutrition] } label: {
            HStack(spacing: 12) {
                IconWell(symbol: "heart.text.square", size: 36, tint: Theme.teal)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Health & Nutrition").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                    Text(parts.isEmpty ? "Nothing logged today" : parts.joined(separator: " · "))
                        .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if today?.hasEstimates == true { Badge(text: "Estimate", tint: Theme.amber) }
                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
            }
            .padding(12)
            .surface()
        }
        .buttonStyle(.plain)
        .accessibilityHint("Opens Health & Nutrition")
    }

    private var briefingCard: some View {
        HStack(spacing: 14) {
            Button { router.homePath = [.briefing] } label: {
                HStack(spacing: 14) {
                    OrbMark(size: 46)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(briefing.kind == .evening ? "Evening Review" : "Daily Briefing").font(.headline).foregroundStyle(Theme.ink)
                        Text(briefing.isSpeaking ? "Playing…" : "Your \(briefing.kind == .evening ? "evening" : "morning") summary")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Button { Task { briefing.isSpeaking ? await briefing.stopSpeaking() : await briefing.speak(settings: settings) } } label: {
                Image(systemName: briefing.isSpeaking ? "stop.fill" : "play.fill").font(.callout)
                    .foregroundStyle(.white)
                    .frame(width: 46, height: 46)
                    .background(Theme.buttonGradient, in: Circle())
                    .overlay(Circle().strokeBorder(.white.opacity(0.18), lineWidth: 0.7))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(briefing.isSpeaking ? "Stop briefing" : "Play briefing")
            .sensoryFeedback(.impact(flexibility: .soft), trigger: briefing.isSpeaking)
        }
        .padding(14)
        .surface(raised: true)
    }
}

/// One of Home's four summary tiles. The whole tile is the button.
struct HomeTile: View {
    var symbol: String
    var tint: Color
    var title: String
    var value: String
    var detail: String
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    IconWell(symbol: symbol, size: 34, tint: tint)
                    Spacer()
                    Image(systemName: "chevron.right").font(.caption2.weight(.semibold)).foregroundStyle(.tertiary)
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                    HStack(alignment: .firstTextBaseline, spacing: 5) {
                        Text(value).font(.title3.weight(.semibold)).foregroundStyle(Theme.ink).contentTransition(.numericText())
                        Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
                    }
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .surface()
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(title): \(value == "–" ? "" : value) \(detail)")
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
