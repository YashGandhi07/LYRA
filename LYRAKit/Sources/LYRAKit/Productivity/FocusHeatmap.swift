import Foundation

/// "Focus history": focused minutes by weekday and hour of day over the last `weeks` weeks, from LYRA's own
/// activity log (focus, study and deep work only). Each cell is a real total; `level` only buckets it for colour.
public struct FocusHeatmap: Sendable, Equatable {
    public static let firstHour = 6, lastHour = 21                  // 06:00–21:59, the 16 columns shown
    public var hours: ClosedRange<Int> { Self.firstHour...Self.lastHour }
    /// minutes[weekday][hour - firstHour]; weekday 0 = Monday … 6 = Sunday.
    public let minutes: [[Double]]
    public let interval: DateInterval

    public init(records: [ActivityRecord], weeks: Int = 4, now: Date, calendar: Calendar) {
        let today = calendar.startOfDay(for: now)
        let start = calendar.date(byAdding: .day, value: -(weeks * 7 - 1), to: today)!
        interval = DateInterval(start: start, end: max(now, start))
        let cols = Self.lastHour - Self.firstHour + 1
        var grid = Array(repeating: Array(repeating: 0.0, count: cols), count: 7)
        for r in records where r.kind.isWorkTime {
            // Walk the record hour by hour so sessions that cross an hour (or midnight) are split correctly.
            var t = max(r.start, interval.start)
            let end = min(r.end, interval.end)
            while t < end {
                let hourStart = calendar.dateInterval(of: .hour, for: t)!.start
                let next = min(calendar.date(byAdding: .hour, value: 1, to: hourStart)!, end)
                let h = calendar.component(.hour, from: t)
                if (Self.firstHour...Self.lastHour).contains(h) {
                    let wd = (calendar.component(.weekday, from: t) + 5) % 7      // Sunday=1 → 6, Monday=2 → 0
                    grid[wd][h - Self.firstHour] += next.timeIntervalSince(t) / 60
                }
                t = next
            }
        }
        minutes = grid
    }

    public var isEmpty: Bool { minutes.allSatisfy { $0.allSatisfy { $0 == 0 } } }
    public var peak: Double { minutes.flatMap { $0 }.max() ?? 0 }

    /// 0 for none, then 1…3 by thirds of the busiest cell.
    public func level(_ weekday: Int, _ hour: Int) -> Int {
        let m = minutes[weekday][hour - Self.firstHour]
        guard m > 0, peak > 0 else { return 0 }
        return min(3, Int((m / peak * 3).rounded(.up)))
    }
}
