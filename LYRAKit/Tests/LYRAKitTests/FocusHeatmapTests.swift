import Foundation
import Testing
@testable import LYRAKit

struct FocusHeatmapTests {
    let cal: Calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "America/Toronto")!; return c }()
    // Saturday 19 December 2026
    func at(_ d: Int, _ h: Int, _ m: Int = 0) -> Date { cal.date(from: DateComponents(year: 2026, month: 12, day: d, hour: h, minute: m))! }
    func rec(_ k: ActivityKind, _ s: Date, _ e: Date) -> ActivityRecord { ActivityRecord(kind: k, evidence: .measured, title: "", start: s, end: e) }

    @Test func splitsAcrossHoursAndCountsOnlyWorkTime() {
        let records = [
            rec(.focus, at(14, 9, 30), at(14, 10, 45)),    // Monday: 30 min at 9, 45 min at 10
            rec(.study, at(19, 20, 0), at(19, 21, 0)),     // Saturday 20:00
            rec(.meeting, at(15, 9), at(15, 10)),          // not work time
            rec(.focus, at(18, 3), at(18, 4)),             // outside the shown hours
            rec(.focus, cal.date(from: DateComponents(year: 2026, month: 11, day: 17, hour: 9))!,
                cal.date(from: DateComponents(year: 2026, month: 11, day: 17, hour: 10))!),   // older than 4 weeks
        ]
        let h = FocusHeatmap(records: records, now: at(19, 22), calendar: cal)
        #expect(h.minutes[0][9 - 6] == 30)
        #expect(h.minutes[0][10 - 6] == 45)
        #expect(h.minutes[5][20 - 6] == 60)
        #expect(h.minutes[1].allSatisfy { $0 == 0 })
        #expect(h.minutes.flatMap { $0 }.reduce(0, +) == 135)
        #expect(h.level(5, 20) == 3 && h.level(0, 9) == 2 && h.level(1, 9) == 0)
    }

    @Test func emptyWithoutRecords() {
        let h = FocusHeatmap(records: [], now: at(19, 12), calendar: cal)
        #expect(h.isEmpty && h.peak == 0 && h.level(0, 6) == 0)
        #expect(h.minutes.count == 7 && h.minutes[0].count == 16)
    }
}
