import Charts
import LYRAKit
import Observation
import SwiftUI

/// Insights' data: LYRA's own activity history plus, only with permission, Reminders and Calendar. Sample data is
/// never used here; without access the matching card explains how to connect instead of showing invented numbers.
@MainActor @Observable
final class InsightsModel {
    var range: InsightRange = .week { didSet { rebuild() } }
    var dailyTarget: Int { didSet { UserDefaults.standard.set(dailyTarget, forKey: "insights.dailyMinutes"); rebuild() } }
    private(set) var report: ProductivityReport?
    private(set) var previous: ProductivityReport?
    private(set) var remindersConnected = false
    private(set) var calendarConnected = false
    private(set) var loading = false
    private var reminders: [ReminderItem] = []
    private var events: [CalendarEvent] = []
    let activity: ActivityStore

    init(activity: ActivityStore = .shared) {
        self.activity = activity
        dailyTarget = ProductivityTargets(dailyWorkMinutes: UserDefaults.standard.object(forKey: "insights.dailyMinutes") as? Int ?? 120).dailyWorkMinutes
    }

    func load() async {
        loading = true
        defer { loading = false }
        let cal = Calendar.current, now = Date()
        // Real data only. The one exception is the labelled debug screenshot mode, which uses the sample day.
        let source: any PersonalDataSource = activity.isSample ? SampleData(day: now, calendar: cal) : EventKitSource()
        // Events for the current and previous year, so every range and its comparison come from one read.
        let span = DateInterval(start: InsightRange.year.previousInterval(now: now, calendar: cal).start, end: now)
        do { events = try await source.events(in: span); calendarConnected = true } catch { events = []; calendarConnected = false }
        do { reminders = try await source.reminders(); remindersConnected = true } catch { reminders = []; remindersConnected = false }
        rebuild()
    }

    func rebuild() {
        let cal = Calendar.current, now = Date()
        let targets = ProductivityTargets(dailyWorkMinutes: dailyTarget)
        report = ProductivityReport(range: range, records: activity.records, reminders: reminders, events: events,
                                    isTracking: activity.isTracking, targets: targets, now: now, calendar: cal)
        previous = ProductivityReport.previous(range: range, records: activity.records, reminders: reminders, events: events,
                                               isTracking: activity.isTracking, targets: targets, now: now, calendar: cal)
    }
}

struct InsightsView: View {
    @State private var model = InsightsModel()
    @State private var recording = false
    @State private var nutritionOpen = false
    @State private var recentOpen = false
    @Environment(SentinelFeed.self) private var feed
    @Environment(AppRouter.self) private var router
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    LYRAHeaderBar {
                        HeaderIconButton(symbol: "plus", label: "Record time you've spent") { recording = true }.padding(.trailing, -10)
                    }
                    .padding(.top, 4)
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Text("Insights").font(Theme.screenTitle).foregroundStyle(Theme.ink).lineLimit(1).layoutPriority(1)
                            .accessibilityAddTraits(.isHeader)
                        Spacer(minLength: 8)
                        rangeMenu.lineLimit(1).minimumScaleFactor(0.8)
                    }
                    .padding(.top, 18)
                    if model.activity.isSample { Badge(text: "Sample data", tint: Theme.amber).padding(.top, 6) }
                    if let r = model.report {
                        Hairline().padding(.top, 14)
                        if !model.activity.isTracking && !model.remindersConnected && r.scheduledMeetingMinutes == 0 {
                            gettingStarted.padding(.top, 16)
                        }
                        FocusSection(report: r, previous: model.previous, tracking: model.activity.isTracking).padding(.top, 16)
                        Hairline().padding(.vertical, 16)
                        FocusHistorySection(heatmap: FocusHeatmap(records: model.activity.records, now: Date(), calendar: .current)) { recentOpen = true }
                        Hairline().padding(.vertical, 16)
                        TasksNutritionRow(tally: r.tasks, connected: model.remindersConnected, range: r.range,
                                          openTasks: { router.show(.tasks) }, openNutrition: { nutritionOpen = true })
                        Hairline().padding(.vertical, 16)
                        Text("More").font(.system(size: 21)).foregroundStyle(Theme.ink).padding(.bottom, 12)
                        VStack(spacing: 12) {
                            TimeCard(report: r, tracking: model.activity.isTracking)
                            BreakdownCard(report: r, calendarConnected: model.calendarConnected)
                            GoalCard(target: $model.dailyTarget, report: r, tracking: model.activity.isTracking)
                            RecentCard(store: model.activity, range: r.range) { model.rebuild() }
                            careerCard
                            NavigationLink { MetricsInfoView().screenBackground().navigationTitle("How Insights works") } label: {
                                QuietRowLabel(symbol: "function", title: "How these numbers are calculated")
                            }
                            .buttonStyle(.plain)
                        }
                        if let err = model.activity.lastError { Text(err).font(.caption).foregroundStyle(Theme.urgent).padding(.top, 8) }
                    } else {
                        ProgressView().frame(maxWidth: .infinity, minHeight: 200)
                    }
                }
                .padding(.horizontal, 22)
                .padding(.bottom, 24)
            }
            .scrollIndicators(.hidden)
            .screenBackground()
            #if os(iOS)
            .toolbar(.hidden, for: .navigationBar)
            #endif
            .task { await model.load() }
            .onChange(of: model.activity.isSample) { _, _ in Task { await model.load() } }
            .refreshable { await model.load() }
            .onChange(of: scenePhase) { _, p in if p == .active { AutomationsModel.shared.finishElapsedSession(); model.rebuild() } }
            .sheet(isPresented: $recording, onDismiss: { model.rebuild() }) { RecordActivitySheet(store: model.activity) }
            .navigationDestination(isPresented: $recentOpen) {
                ScrollView { RecentCard(store: model.activity, range: .month) { model.rebuild() }.padding(22) }
                    .screenBackground().navigationTitle("Recent sessions")
            }
            .navigationDestination(isPresented: $nutritionOpen) { NutritionView().screenBackground().navigationTitle("Health & Nutrition") }
        }
    }

    /// "Dec 13 – Dec 19 ⌄": the period shown, and the menu to change it (Week, Month, Year).
    private var rangeMenu: some View {
        let i = model.range.interval(now: Date(), calendar: .current)
        let label = model.range == .year
            ? "\(i.start.formatted(.dateTime.month(.abbreviated).year())) – \(Date().formatted(.dateTime.month(.abbreviated).year()))"
            : "\(i.start.formatted(.dateTime.month(.abbreviated).day())) – \(Date().formatted(.dateTime.month(.abbreviated).day()))"
        return Menu {
            Picker("Period", selection: $model.range) {
                ForEach([InsightRange.week, .month, .year]) { Text($0.title).tag($0) }
            }
        } label: {
            HStack(spacing: 6) { Text(label); Image(systemName: "chevron.down").font(.caption.weight(.medium)) }
                .font(Theme.serif(15)).foregroundStyle(Theme.ink)
        }
        .accessibilityLabel("Period: \(model.range.title), \(label)")
        .sensoryFeedback(.selection, trigger: model.range)
    }

    private var gettingStarted: some View {
        Card(title: "Start tracking", symbol: "sparkles") {
            Text("Insights fills in as you use LYRA. Run a focus or study session in Automations, record time you've already spent with +, or allow Reminders and Calendar in You → Privacy & Permissions.")
                .font(.callout).foregroundStyle(.secondary)
            Button("Open Automations") { router.tab = .automations }.font(.subheadline.weight(.semibold)).tint(Theme.accent)
        }
    }

    private var careerCard: some View {
        let career = feed.items.filter { $0.category != .notJobRelated && !$0.isSample }
        let interviews = career.filter { SentinelFeed.Filter.interviews.matches($0) }.count
        return Button { router.showCareer() } label: {
            HStack(spacing: 14) {
                IconWell(symbol: "briefcase", size: 40, tint: Theme.silver)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Career").font(.headline).foregroundStyle(Theme.ink)
                    Text(career.isEmpty ? "No career messages checked this session"
                                        : "\(career.count) career update\(career.count == 1 ? "" : "s") this session, \(interviews) about interviews")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
            }
            .padding(14)
            .surface()
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Cards

/// A progress ring with a centred label.
struct Ring: View {
    var progress: Double
    var lineWidth: CGFloat = 10
    var tint: AnyShapeStyle = AnyShapeStyle(Theme.teal)
    var body: some View {
        ZStack {
            Circle().stroke(Theme.control, lineWidth: lineWidth)
            Circle().trim(from: 0, to: max(0.001, min(progress, 1)))
                .stroke(tint, style: StrokeStyle(lineWidth: lineWidth, lineCap: .butt))
                .rotationEffect(.degrees(-90))
        }
        .accessibilityHidden(true)
    }
}

private struct TimeCard: View {
    var report: ProductivityReport
    var tracking: Bool
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Time").font(.headline).foregroundStyle(Theme.ink)
            if !tracking {
                Text("Run a focus or study session, or record one with +.").font(.caption).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 96, alignment: .topLeading)
            } else {
                Text(Duration.seconds(report.workMinutes * 60).formatted(.units(allowed: [.hours, .minutes], width: .abbreviated)))
                    .font(.title2.weight(.semibold)).foregroundStyle(Theme.ink)
                row("Focus", report.focusMinutes, Theme.accentSoft)
                row("Study", report.studyMinutes, Theme.teal)
                row("Deep work", report.deepWorkMinutes, Theme.silver)
                Text("\(report.sessions) session\(report.sessions == 1 ? "" : "s")").font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .surface()
        .accessibilityElement(children: .combine)
    }

    private func row(_ name: String, _ minutes: Double, _ c: Color) -> some View {
        HStack(spacing: 6) {
            Circle().fill(c).frame(width: 7, height: 7)
            Text(name).font(.caption).foregroundStyle(.secondary)
            Spacer(minLength: 4)
            Text(Duration.seconds(minutes * 60).formatted(.units(allowed: [.hours, .minutes], width: .narrow))).font(.caption.monospacedDigit())
        }
    }
}

private struct BreakdownCard: View {
    var report: ProductivityReport
    var calendarConnected: Bool
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Activity breakdown").font(.headline).foregroundStyle(Theme.ink)
            if report.breakdown.isEmpty {
                Text(calendarConnected ? "Nothing tracked or scheduled in this period yet."
                                       : "Nothing tracked yet. Allow Calendar to include scheduled meetings.")
                    .font(.callout).foregroundStyle(.secondary)
            } else {
                let total = report.breakdown.reduce(0) { $0 + $1.minutes }
                HStack(spacing: 18) {
                    Chart(report.breakdown) { s in
                        SectorMark(angle: .value("Minutes", s.minutes), innerRadius: .ratio(0.66), angularInset: 1.5)
                            .foregroundStyle(color(s.kind))
                            .cornerRadius(3)
                    }
                    .chartBackground { _ in
                        VStack(spacing: 0) {
                            Text(Duration.seconds(total * 60).formatted(.units(allowed: [.hours, .minutes], width: .narrow)))
                                .font(.headline).foregroundStyle(Theme.ink)
                            Text("total").font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                    .frame(width: 120, height: 120)
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(report.breakdown) { s in
                            HStack(spacing: 8) {
                                Circle().fill(color(s.kind)).frame(width: 8, height: 8)
                                VStack(alignment: .leading, spacing: 0) {
                                    Text(s.kind.label).font(.subheadline).foregroundStyle(Theme.ink)
                                    Text(s.evidence == .scheduled ? "Scheduled, not confirmed" : "Tracked")
                                        .font(.caption2).foregroundStyle(.secondary)
                                }
                                Spacer(minLength: 4)
                                Text(s.minutes / total, format: .percent.precision(.fractionLength(0))).font(.subheadline.monospacedDigit())
                            }
                            .accessibilityElement(children: .combine)
                        }
                    }
                }
            }
        }
        .padding(16)
        .surface()
    }

    private func color(_ k: ActivityKind) -> Color {
        switch k { case .deepWork: Theme.silver; case .focus: Theme.accentSoft; case .study: Theme.teal; case .meeting: Theme.amber; default: Theme.pink }
    }
}

private struct GoalCard: View {
    @Binding var target: Int
    var report: ProductivityReport
    var tracking: Bool
    var body: some View {
        HStack(spacing: 14) {
            ZStack {
                Ring(progress: report.focusAchievement ?? 0, lineWidth: 7)
                Image(systemName: "target").foregroundStyle(Theme.accentSoft)
            }
            .frame(width: 52, height: 52)
            VStack(alignment: .leading, spacing: 4) {
                Text("Daily goal").font(.headline).foregroundStyle(Theme.ink)
                Text(tracking ? "\(report.focusAchievement ?? 0, format: .percent.precision(.fractionLength(0))) of \(target) min a day"
                              : "\(target) min of focus, study or deep work a day")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Stepper("Daily goal", value: $target, in: 15...720, step: 15).labelsHidden()
        }
        .padding(16)
        .surface()
    }
}

private struct RecentCard: View {
    var store: ActivityStore
    var range: InsightRange
    var changed: () -> Void
    var body: some View {
        let start = range.interval(now: Date(), calendar: .current).start
        let recent = store.records.filter { $0.end > start }.suffix(5).reversed()
        if !recent.isEmpty {
            Card(title: "Recent sessions", symbol: "clock") {
                ForEach(Array(recent)) { r in
                    HStack {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(r.title).font(.subheadline).foregroundStyle(Theme.ink)
                            Text("\(r.start.formatted(date: .abbreviated, time: .shortened)) · \(r.evidence.label)")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(Duration.seconds(r.duration).formatted(.units(allowed: [.hours, .minutes], width: .narrow)))
                            .font(.subheadline.monospacedDigit())
                    }
                    .contextMenu { Button("Delete", systemImage: "trash", role: .destructive) { store.remove(r.id); changed() } }
                    .accessibilityAction(named: "Delete") { store.remove(r.id); changed() }
                }
                Text("Long-press a session to delete it.").font(.caption2).foregroundStyle(.tertiary)
            }
        }
    }
}

/// Record time already spent ("I studied for 45 minutes this morning"). Saved as "Recorded by you".
private struct RecordActivitySheet: View {
    var store: ActivityStore
    @Environment(\.dismiss) private var dismiss
    @State private var kind: ActivityKind = .study
    @State private var title = ""
    @State private var start = Date().addingTimeInterval(-3600)
    @State private var minutes = 45
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Form {
                Picker("Type", selection: $kind) {
                    ForEach([ActivityKind.focus, .study, .deepWork]) { Text($0.label).tag($0) }
                }
                TextField("What was it? (optional)", text: $title)
                DatePicker("Started", selection: $start, in: Date().addingTimeInterval(-ActivityValidator.maxAge)...Date())
                Stepper("\(minutes) minutes", value: $minutes, in: 5...720, step: 5)
                if let error { Text(error).font(.caption).foregroundStyle(Theme.urgent) }
            }
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)
            .background(CreamBackground().ignoresSafeArea())
            .navigationTitle("Record activity")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save", action: save) }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func save() {
        let r = ActivityRecord(kind: kind, evidence: .recorded, title: title.isEmpty ? kind.label : title,
                               start: start, end: start.addingTimeInterval(Double(minutes) * 60))
        do { try store.add(r); dismiss() }
        catch ActivityValidationError.inTheFuture { error = "That would end in the future. Pick an earlier start." }
        catch ActivityValidationError.tooLong { error = "A single entry can be at most 12 hours." }
        catch { self.error = "That entry couldn't be saved." }
    }
}

/// The formulas, in plain language. Mirrors docs/PRODUCTIVITY.md.
struct MetricsInfoView: View {
    var body: some View {
        Form {
            Section("Where the numbers come from") {
                Label("Measured: focus and study sessions LYRA timed, and completion dates from Reminders.", systemImage: "checkmark.seal")
                Label("Recorded: time you entered yourself with +.", systemImage: "square.and.pencil")
                Label("Scheduled: meetings from Calendar. Being on the calendar doesn't prove a meeting happened, so they never count towards the score.", systemImage: "calendar")
            }
            Section("Formulas") {
                Text("Task completion = completed ÷ planned. A reminder is planned for a period if it was due or completed in it.")
                Text("Focus achievement = focus + study + deep work minutes ÷ (daily goal × days), at most 100%.")
                Text("Productivity = 50% task completion + 50% focus achievement. If only one is available, that one alone. With neither, no score is shown.")
                Text("Comparisons use the same number of days immediately before.")
            }
            Section("What LYRA can't see") {
                Text("Screen Time, other apps, Messages, calls and email aren't available to LYRA, so they're not part of Insights.")
            }
            Section("Storage") {
                Text("Your activity history is a file on this device, kept for 400 days. Delete it any time in You → Privacy & Permissions.")
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
    }
}

