import Charts
import LYRAKit
import Observation
import SwiftUI
import UserNotifications

// Focus tab: study timer and custom sessions, courses, assignments and exams, reminders, history and analytics.
// Sessions are timed by LYRA and saved to the activity history as "measured"; nothing here is estimated.

struct Course: Codable, Identifiable, Equatable, Hashable { var id = UUID(); var name: String; var weeklyGoalMinutes: Int = 300 }
struct Deadline: Codable, Identifiable, Equatable {
    enum Kind: String, Codable, CaseIterable { case assignment, exam, reading
        var label: String { rawValue.capitalized }
        var symbol: String { switch self { case .assignment: "doc.text"; case .exam: "pencil.and.list.clipboard"; case .reading: "book" } }
    }
    var id = UUID(); var title: String; var course: UUID?; var kind: Kind; var due: Date; var done = false; var remind = true
}

/// Courses and deadlines, kept on this device (complete file protection).
@MainActor @Observable
final class StudyPlanStore {
    static let shared = StudyPlanStore()
    private(set) var courses: [Course] = []
    private(set) var deadlines: [Deadline] = []
    private struct File: Codable { var courses: [Course]; var deadlines: [Deadline] }
    private var url: URL { URL.applicationSupportDirectory.appending(path: "LYRA/study-plan.json") }

    private init() {
        if let d = try? Data(contentsOf: url), let f = try? JSONDecoder().decode(File.self, from: d) { courses = f.courses; deadlines = f.deadlines }
    }
    func name(_ id: UUID?) -> String? { courses.first { $0.id == id }?.name }
    func addCourse(_ name: String) { let n = name.trimmingCharacters(in: .whitespaces); guard !n.isEmpty else { return }; courses.append(Course(name: n)); save() }
    func removeCourse(_ c: Course) { courses.removeAll { $0.id == c.id }; save() }
    func add(_ d: Deadline) { deadlines.append(d); save(); schedule(d) }
    func toggle(_ d: Deadline) {
        guard let i = deadlines.firstIndex(where: { $0.id == d.id }) else { return }
        deadlines[i].done.toggle(); save()
        if deadlines[i].done { unschedule(d) } else { schedule(deadlines[i]) }
    }
    func remove(_ d: Deadline) { deadlines.removeAll { $0.id == d.id }; unschedule(d); save() }
    var upcoming: [Deadline] { deadlines.filter { !$0.done }.sorted { $0.due < $1.due } }

    private func save() {
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard let d = try? JSONEncoder().encode(File(courses: courses, deadlines: deadlines)) else { return }
        #if os(iOS)
        try? d.write(to: url, options: [.atomic, .completeFileProtection])
        #else
        try? d.write(to: url, options: .atomic)
        #endif
    }
    /// A reminder the evening before (6 PM) when that is still ahead, otherwise 2 hours before.
    private func schedule(_ d: Deadline) {
        guard d.remind, !d.done else { return }
        let cal = Calendar.current
        var fire = cal.date(bySettingHour: 18, minute: 0, second: 0, of: cal.date(byAdding: .day, value: -1, to: d.due)!)!
        if fire < Date() { fire = d.due.addingTimeInterval(-7200) }
        guard fire > Date() else { return }
        let c = UNMutableNotificationContent()
        c.title = "\(d.kind.label) due \(cal.isDate(d.due, inSameDayAs: fire) ? "soon" : "tomorrow")"
        c.body = "\(d.title)\(name(d.course).map { " · \($0)" } ?? "") is due \(d.due.formatted(date: .abbreviated, time: .shortened))."
        c.categoryIdentifier = d.kind.rawValue
        let t = UNCalendarNotificationTrigger(dateMatching: cal.dateComponents([.year, .month, .day, .hour, .minute], from: fire), repeats: false)
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "deadline-\(d.id)", content: c, trigger: t))
    }
    private func unschedule(_ d: Deadline) { UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ["deadline-\(d.id)"]) }
}

/// The running session. Kept as an end time, so it stays right while LYRA is in the background; a local
/// notification says when it ends. The finished session is saved as measured study time.
@MainActor @Observable
final class FocusTimer {
    static let shared = FocusTimer()
    var minutes = 25
    var course: UUID?
    private(set) var startedAt: Date?
    private(set) var endsAt: Date?
    var isRunning: Bool { endsAt != nil }

    func start() {
        let now = Date(); startedAt = now; endsAt = now.addingTimeInterval(Double(minutes) * 60)
        let c = UNMutableNotificationContent()
        c.title = "Focus session complete"; c.body = "\(minutes) minutes\(StudyPlanStore.shared.name(course).map { " of \($0)" } ?? ""). Nice work."
        c.categoryIdentifier = "focus"; c.sound = .default
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "focus-end", content: c,
            trigger: UNTimeIntervalNotificationTrigger(timeInterval: Double(minutes) * 60, repeats: false)))
    }
    /// Stops early (or on completion) and records the time actually spent; under a minute isn't recorded.
    func stop() {
        guard let s = startedAt else { return }
        let end = min(Date(), endsAt ?? Date())
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ["focus-end"])
        if end.timeIntervalSince(s) >= 60 {
            try? ActivityStore.shared.add(ActivityRecord(kind: .study, evidence: .measured,
                                                         title: StudyPlanStore.shared.name(course) ?? "Focus session", start: s, end: end))
        }
        startedAt = nil; endsAt = nil
    }
    func remaining(at now: Date) -> TimeInterval { max((endsAt ?? now.addingTimeInterval(Double(minutes) * 60)).timeIntervalSince(now), 0) }
}

struct FocusView: View {
    enum Part: Hashable { case session, planner, insights }
    @State private var part = Part.session
    var body: some View {
        StonePage(back: false) {
            StoneTitle(text: "Focus")
            StoneSegments(items: [(Part.session, "Session"), (.planner, "Planner"), (.insights, "Insights")], selection: $part)
            switch part {
            case .session: FocusSessionPart()
            case .planner: StudyPlannerPart()
            case .insights: FocusInsightsPart()
            }
        }
    }
}

private struct FocusSessionPart: View {
    @State private var timer = FocusTimer.shared
    @State private var plan = StudyPlanStore.shared
    @Environment(ActivityStore.self) private var activity
    @Environment(AppRouter.self) private var router

    private var todayRecords: [ActivityRecord] { activity.records.filter { $0.kind.isWorkTime && Calendar.current.isDateInToday($0.start) } }

    var body: some View {
        VStack(spacing: 18) {
            TimelineView(.periodic(from: .now, by: timer.isRunning ? 1 : 3600)) { ctx in
                let left = timer.remaining(at: ctx.date)
                ZStack {
                    Circle().trim(from: 0.1, to: 0.9).stroke(Theme.ink.opacity(0.12), style: StrokeStyle(lineWidth: 5, lineCap: .round)).rotationEffect(.degrees(90))
                    Circle().trim(from: 0.1, to: 0.1 + 0.8 * (1 - left / (Double(timer.minutes) * 60)))
                        .stroke(Theme.accent, style: StrokeStyle(lineWidth: 5, lineCap: .round)).rotationEffect(.degrees(90))
                    VStack(spacing: 8) {
                        Text(Duration.seconds(left).formatted(.time(pattern: .minuteSecond)))
                            .font(.system(size: 54, weight: .regular, design: .serif)).monospacedDigit().foregroundStyle(Theme.ink)
                        Menu {
                            Picker("Course", selection: $timer.course) {
                                Text("General focus").tag(UUID?.none)
                                ForEach(plan.courses) { Text($0.name).tag(Optional($0.id)) }
                            }
                            Picker("Length", selection: $timer.minutes) { ForEach([15, 25, 45, 60, 90], id: \.self) { Text("\($0) min").tag($0) } }
                        } label: {
                            HStack(spacing: 6) { Text(plan.name(timer.course) ?? "General focus"); Image(systemName: "chevron.down").font(.caption) }
                                .font(.system(size: 17)).foregroundStyle(Theme.ink)
                        }
                        .disabled(timer.isRunning)
                    }
                }
                .frame(width: 230, height: 230)
                .onChange(of: left == 0) { _, done in if done && timer.isRunning { timer.stop() } }
            }
            Button { timer.isRunning ? timer.stop() : timer.start() } label: {
                Label(timer.isRunning ? "End session" : "Start focus", systemImage: timer.isRunning ? "stop.fill" : "play.fill")
                    .font(.system(size: 17)).foregroundStyle(.white).padding(.horizontal, 30).frame(height: 44)
                    .background(Capsule().fill(Theme.accent))
            }
            .buttonStyle(.plain).offset(y: -34).padding(.bottom, -34)
            HStack {
                stat("Time today", minutesText(todayRecords.reduce(0) { $0 + $1.minutes }))
                Rectangle().fill(Theme.ink.opacity(0.12)).frame(width: 1, height: 44)
                stat("Sessions", "\(todayRecords.count) session\(todayRecords.count == 1 ? "" : "s")")
            }
            .padding(.vertical, 6)
            .overlay(alignment: .top) { Rectangle().fill(Theme.ink.opacity(0.08)).frame(height: 1) }
            StoneSection(text: "Study plan").frame(maxWidth: .infinity, alignment: .leading)
            StoneCard {
                ForEach(plan.courses.prefix(3)) { c in
                    StoneRow(symbol: "book", title: c.name, subtitle: subtitle(for: c))
                    StoneDivider()
                }
                Button { router.show(.calendar) } label: { StoneRow(symbol: "calendar", title: "View study calendar") }.buttonStyle(.plain)
            }
            if plan.courses.isEmpty {
                Text("Add your courses in Planner to plan study time and track it by course.").font(.caption).foregroundStyle(Theme.muted)
            }
        }
    }

    private func subtitle(for c: Course) -> String {
        let mins = activity.records.filter { $0.title == c.name && Calendar.current.isDateInToday($0.start) }.reduce(0) { $0 + $1.minutes }
        if let next = plan.upcoming.first(where: { $0.course == c.id }) {
            return "Next: \(next.title) · \(next.due.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()))"
        }
        return mins > 0 ? "Today · \(minutesText(mins))" : "No deadlines"
    }
    private func stat(_ t: String, _ v: String) -> some View {
        VStack(spacing: 4) { Text(t).font(.system(size: 14)); Text(v).font(.system(size: 22, design: .serif)) }
            .foregroundStyle(Theme.ink).frame(maxWidth: .infinity)
    }
}

func minutesText(_ m: Double) -> String {
    let t = Int(m.rounded()); return t >= 60 ? "\(t / 60)h \(t % 60)m" : "\(t)m"
}

private struct StudyPlannerPart: View {
    @State private var plan = StudyPlanStore.shared
    @State private var newCourse = ""
    @State private var adding = false
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            StoneSection(text: "Courses")
            StoneCard {
                ForEach(plan.courses) { c in
                    HStack { StoneRow(symbol: "book", title: c.name, chevron: false)
                        Button(role: .destructive) { plan.removeCourse(c) } label: { Image(systemName: "minus.circle") }
                            .foregroundStyle(Theme.ink.opacity(0.6)).padding(.trailing, 14).accessibilityLabel("Remove \(c.name)")
                    }
                    StoneDivider()
                }
                HStack {
                    TextField("Add a course (e.g. CIS 2520)", text: $newCourse).onSubmit(addCourse)
                    Button("Add", action: addCourse).disabled(newCourse.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                .padding(.horizontal, 14).padding(.vertical, 12).foregroundStyle(Theme.ink)
            }
            StoneSection(text: "Assignments & exams")
            if plan.deadlines.isEmpty { Text("Nothing due. Add assignments and exams to get reminders.").font(.callout).foregroundStyle(Theme.muted) }
            StoneCard {
                ForEach(plan.deadlines.sorted { ($0.done ? 1 : 0, $0.due) < ($1.done ? 1 : 0, $1.due) }) { d in
                    HStack(spacing: 12) {
                        Button { plan.toggle(d) } label: { Image(systemName: d.done ? "checkmark.circle.fill" : "circle").font(.title3) }
                            .foregroundStyle(Theme.accent).accessibilityLabel(d.done ? "Mark not done" : "Mark done")
                        VStack(alignment: .leading, spacing: 2) {
                            Text(d.title).font(.system(size: 16)).strikethrough(d.done)
                            Text("\(d.kind.label)\(plan.name(d.course).map { " · \($0)" } ?? "") · \(d.due.formatted(date: .abbreviated, time: .shortened))")
                                .font(.system(size: 13)).foregroundStyle(d.due < Date() && !d.done ? Theme.urgent : Theme.ink.opacity(0.7))
                        }
                        Spacer()
                        Button { plan.remove(d) } label: { Image(systemName: "trash") }.foregroundStyle(Theme.ink.opacity(0.5)).accessibilityLabel("Delete")
                    }
                    .foregroundStyle(Theme.ink).padding(.horizontal, 14).padding(.vertical, 10)
                    StoneDivider()
                }
            }
            StonePrimaryButton(title: "Add assignment or exam", symbol: "plus") { adding = true }
        }
        .sheet(isPresented: $adding) { DeadlineEditor() }
    }
    private func addCourse() { plan.addCourse(newCourse); newCourse = "" }
}

private struct DeadlineEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State private var plan = StudyPlanStore.shared
    @State private var d = Deadline(title: "", kind: .assignment, due: Calendar.current.date(bySettingHour: 23, minute: 59, second: 0, of: Date().addingTimeInterval(86400 * 3))!)
    var body: some View {
        NavigationStack {
            Form {
                TextField("Title", text: $d.title)
                Picker("Type", selection: $d.kind) { ForEach(Deadline.Kind.allCases, id: \.self) { Text($0.label).tag($0) } }
                Picker("Course", selection: $d.course) { Text("None").tag(UUID?.none); ForEach(plan.courses) { Text($0.name).tag(Optional($0.id)) } }
                DatePicker("Due", selection: $d.due)
                Toggle("Remind me", isOn: $d.remind)
            }
            .scrollContentBackground(.hidden).background(Theme.background)
            .navigationTitle("New deadline")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { plan.add(d); dismiss() }.disabled(d.title.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }
}

private struct FocusInsightsPart: View {
    @Environment(ActivityStore.self) private var activity
    private var days: [(Date, Double)] {
        let cal = Calendar.current, today = cal.startOfDay(for: Date())
        return (0..<7).reversed().map { back in
            let d = cal.date(byAdding: .day, value: -back, to: today)!
            return (d, activity.records.filter { $0.kind.isWorkTime && cal.isDate($0.start, inSameDayAs: d) }.reduce(0) { $0 + $1.minutes })
        }
    }
    var body: some View {
        let week = days, total = week.reduce(0) { $0 + $1.1 }
        let sessions = activity.records.filter { $0.kind.isWorkTime && $0.start > Date().addingTimeInterval(-7 * 86400) }
        VStack(alignment: .leading, spacing: 14) {
            StoneSection(text: "This week")
            HStack {
                insight("Focused", minutesText(total)); insight("Sessions", "\(sessions.count)")
                insight("Daily average", minutesText(total / 7))
            }
            Chart(week, id: \.0) { d in
                BarMark(x: .value("Day", d.0, unit: .day), y: .value("Minutes", d.1)).foregroundStyle(Theme.accent.opacity(0.75)).cornerRadius(3)
            }
            .chartXAxis { AxisMarks(values: .stride(by: .day)) { _ in AxisValueLabel(format: .dateTime.weekday(.abbreviated)) } }
            .frame(height: 150)
            StoneSection(text: "Study history")
            if sessions.isEmpty { Text("Sessions you time in LYRA appear here.").font(.callout).foregroundStyle(Theme.muted) }
            StoneCard {
                ForEach(sessions.sorted { $0.start > $1.start }.prefix(10)) { r in
                    StoneRow(symbol: "clock", title: r.title, subtitle: r.start.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day().hour().minute()),
                             value: minutesText(r.minutes), chevron: false)
                    StoneDivider()
                }
            }
            Text("Only time measured by LYRA's timer or recorded by you is counted.").font(.caption).foregroundStyle(Theme.muted)
        }
    }
    private func insight(_ t: String, _ v: String) -> some View {
        VStack(spacing: 4) { Text(v).font(.system(size: 21, design: .serif)); Text(t).font(.system(size: 13)) }
            .foregroundStyle(Theme.ink).frame(maxWidth: .infinity).padding(.vertical, 10)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.card))
    }
}
