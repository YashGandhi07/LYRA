import Charts
import LYRAKit
import SwiftUI

// The reference's three Insights sections. Every number comes from LYRA's own activity log, Reminders or the
// meal log; anything missing shows how to get it instead of a made-up value.

private extension InsightRange {
    var lastLabel: String { switch self { case .today: "today"; case .year: "last 12 months"; default: "last \(days) days" } }
    var priorLabel: String { switch self { case .today: "vs. yesterday"; case .year: "vs. prior 12 months"; default: "vs. prior \(days) days" } }
}

/// "Weekly focus": hours per day with the value over each bar and a soft area tracing the same values behind
/// them, as in the reference; per month for Year. The total is the sum of the bars.
struct FocusSection: View {
    var report: ProductivityReport
    var previous: ProductivityReport?
    var tracking: Bool

    private var unit: Calendar.Component { switch report.range { case .today: .hour; case .week, .month: .day; case .quarter: .weekOfYear; case .year: .month } }
    private var labelled: Bool { report.buckets.count <= 12 }
    private var title: String { switch report.range { case .week: "Weekly focus"; case .month: "Monthly focus"; case .year: "Yearly focus"; default: "Focus" } }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).font(Theme.serif(21)).foregroundStyle(Theme.ink).accessibilityAddTraits(.isHeader)
                Spacer()
                Text("Total: \(String(format: "%.1f", report.workMinutes / 60)) h").font(Theme.serif(17)).foregroundStyle(Theme.ink)
            }
            if let p = previous?.workMinutes, p > 0, report.workMinutes > 0 {
                let change = (report.workMinutes - p) / p
                Label("\(change >= 0 ? "+" : "−")\(abs(change).formatted(.percent.precision(.fractionLength(0)))) \(report.range.priorLabel)",
                      systemImage: change >= 0 ? "arrow.up" : "arrow.down")
                    .labelStyle(TightLabel()).font(.caption).foregroundStyle(Theme.muted)
            }
            if report.workMinutes == 0 {
                Text(tracking ? "No focus, study or deep-work time in this period yet." : "Run a focus or study session in Automations, or record time you've already spent, and it appears here.")
                    .font(.callout).foregroundStyle(Theme.muted)
                    .frame(maxWidth: .infinity, minHeight: 80, alignment: .topLeading)
            } else {
                chart
            }
        }
    }

    private var chart: some View {
        Chart {
            ForEach(report.buckets) { b in
                AreaMark(x: .value("Period", b.start, unit: unit), y: .value("Hours", b.workMinutes / 60))
                    .interpolationMethod(.catmullRom)
                    .foregroundStyle(Theme.tealSoft.opacity(0.8))
            }
            ForEach(report.buckets) { b in
                BarMark(x: .value("Period", b.start, unit: unit), y: .value("Hours", b.workMinutes / 60), width: .ratio(0.7))
                    .foregroundStyle(Theme.teal)
                    .annotation(position: .top, spacing: 3) {
                        if labelled, b.workMinutes > 0 {
                            Text(Self.hours(b.workMinutes)).font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.ink)
                        }
                    }
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading) { v in
                AxisValueLabel { if let h = v.as(Double.self) { Text(h == 0 ? "0" : "\(Int(h)) h").font(.caption2).foregroundStyle(Theme.ink.opacity(0.75)) } }
            }
        }
        .chartXAxis {
            AxisMarks(values: .stride(by: unit, count: report.range == .month ? 7 : 1)) { v in
                AxisValueLabel(centered: true) {
                    if let d = v.as(Date.self) {
                        if report.range == .week {
                            VStack(spacing: 0) {
                                Text(d.formatted(.dateTime.weekday(.abbreviated)) + ",")
                                Text(d.formatted(.dateTime.month(.abbreviated).day()))
                            }
                        } else {
                            Text(d.formatted(report.range == .year ? .dateTime.month(.narrow) : .dateTime.month(.abbreviated).day()))
                        }
                    }
                }
                .font(.caption2).foregroundStyle(Theme.ink.opacity(0.8))
            }
        }
        .frame(height: 190)
        .accessibilityLabel("Focused hours per \(report.range == .year ? "month" : "day"), \(report.range.lastLabel)")
    }

    /// "2.8 h" above a bar; minutes below an hour.
    static func hours(_ minutes: Double) -> String {
        minutes < 60 ? "\(Int(minutes.rounded())) m" : String(format: "%.1f h", minutes / 60)
    }
}

/// "Focus history": the last four weeks by weekday and hour, darker where more focused time was logged.
struct FocusHistorySection: View {
    var heatmap: FocusHeatmap
    var open: () -> Void
    static let days = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text("Focus history").font(Theme.serif(21)).foregroundStyle(Theme.ink).accessibilityAddTraits(.isHeader)
                Spacer()
                Button(action: open) {
                    HStack(spacing: 4) { Text("Last 4 weeks"); Image(systemName: "chevron.right").font(.caption2.weight(.semibold)) }
                        .font(Theme.serif(15)).foregroundStyle(Theme.ink)
                }
                .buttonStyle(.plain)
                .accessibilityHint("Shows recent sessions")
            }
            if heatmap.isEmpty {
                Text("Focus sessions from the last four weeks appear here by day and hour.").font(.callout).foregroundStyle(Theme.muted)
            } else {
                Grid(horizontalSpacing: 3, verticalSpacing: 3) {
                    ForEach(0..<7, id: \.self) { d in
                        GridRow {
                            Text(d % 2 == 0 ? Self.days[d] : "").font(.caption).foregroundStyle(Theme.ink.opacity(0.85))
                                .frame(width: 34, alignment: .leading)
                            ForEach(Array(heatmap.hours), id: \.self) { h in
                                RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                                    .fill(Theme.heat[heatmap.level(d, h)])
                                    .aspectRatio(1, contentMode: .fit)
                            }
                        }
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Self.summary(heatmap))
                Text("\(FocusHeatmap.firstHour):00 to \(FocusHeatmap.lastHour + 1):00, darker for more focused time.").font(.caption2).foregroundStyle(Theme.muted)
            }
        }
    }

    static func summary(_ h: FocusHeatmap) -> String {
        var best = (0, FocusHeatmap.firstHour, 0.0)
        for d in 0..<7 { for hr in h.hours where h.minutes[d][hr - FocusHeatmap.firstHour] > best.2 { best = (d, hr, h.minutes[d][hr - FocusHeatmap.firstHour]) } }
        return "Focus history, last 4 weeks. Most focused: \(days[best.0]) around \(best.1):00."
    }
}

/// "Task completion" beside "Nutrition (avg / day)", as in the reference.
struct TasksNutritionRow: View {
    var tally: TaskTally
    var connected: Bool
    var range: InsightRange
    var openTasks: () -> Void
    var openNutrition: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            Button(action: openTasks) { tasks }.buttonStyle(.plain).frame(maxWidth: .infinity, alignment: .leading)
            Rectangle().fill(Theme.cardBorder).frame(width: 0.75).frame(maxHeight: 120)
            Button(action: openNutrition) { nutrition }.buttonStyle(.plain).frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var tasks: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Task completion").font(Theme.serif(19)).foregroundStyle(Theme.ink).lineLimit(1).minimumScaleFactor(0.8)
            if !connected {
                Text("Allow Reminders in You → Security & privacy.").font(.footnote).foregroundStyle(Theme.muted)
            } else if tally.planned == 0 {
                Text("No tasks due or completed in this period.").font(.footnote).foregroundStyle(Theme.muted)
            } else {
                HStack(spacing: 12) {
                    Ring(progress: tally.rate ?? 0, lineWidth: 6).frame(width: 54, height: 54)
                    VStack(alignment: .leading, spacing: 2) {
                        Text((tally.rate ?? 0).formatted(.percent.precision(.fractionLength(0)))).font(Theme.serif(24)).foregroundStyle(Theme.ink)
                        Text("\(tally.completed) of \(tally.planned) tasks").font(.caption).foregroundStyle(Theme.ink.opacity(0.85))
                    }
                }
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private var nutrition: some View {
        let d = NutritionStore.shared.days(range.days)
        let logged = d.filter { $0.mealCount > 0 }
        func avg(_ n: Nutrient) -> Int? { NutritionHistory.averagePerLoggedDay(d, n).map { Int($0.rounded()) } }
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text("Nutrition").font(Theme.serif(19)).foregroundStyle(Theme.ink)
                Text("(avg / day)").font(Theme.serif(13)).foregroundStyle(Theme.ink.opacity(0.8))
            }
            .lineLimit(1).minimumScaleFactor(0.8)
            if logged.isEmpty {
                Text("Nothing logged in this period.").font(.footnote).foregroundStyle(Theme.muted)
            } else {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "fork.knife").font(.system(size: 17, weight: .light)).foregroundStyle(Theme.ink.opacity(0.8))
                    VStack(alignment: .leading, spacing: 2) {
                        if let k = avg(.energy) { line("\(k.formatted()) kcal") }
                        if let p = avg(.protein) { line("\(p) g protein") }
                        if let c = avg(.carbohydrate) { line("\(c) g carbs") }
                        if let f = avg(.fat) { line("\(f) g fat") }
                        Text("\(logged.count) logged day\(logged.count == 1 ? "" : "s")\(logged.contains(where: \.hasEstimates) ? " · includes estimates" : "")")
                            .font(.caption2).foregroundStyle(Theme.muted).padding(.top, 2)
                    }
                }
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private func line(_ t: String) -> some View { Text(t).font(.subheadline).foregroundStyle(Theme.ink) }
}

/// One rounded bar split into protein, carbohydrate and fat.
struct MacroBar: View {
    var share: (protein: Double, carbohydrate: Double, fat: Double)
    var body: some View {
        GeometryReader { g in
            HStack(spacing: 0) {
                Theme.series[0].frame(width: g.size.width * share.protein)
                Theme.series[1].frame(width: g.size.width * share.carbohydrate)
                Theme.series[2]
            }
            .clipShape(Capsule())
        }
        .frame(height: 12)
        .accessibilityHidden(true)
    }
}

/// An icon tight against its text ("↑ +12%").
struct TightLabel: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 3) { configuration.icon.imageScale(.small); configuration.title }
    }
}
