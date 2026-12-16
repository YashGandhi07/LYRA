import Foundation
import Testing
@testable import LYRAKit

/// Hand-worked reference cases for deterministic calculations outside nutrition (docs/ACCURACY.md).
/// Expected values were worked out by hand before running; do not change one to make a test pass.
@Suite struct ProductivityReferenceCases {
    var cal: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "America/Toronto")!; return c }
    func at(_ d: Int, _ h: Int, _ m: Int = 0) -> Date { cal.date(from: DateComponents(year: 2026, month: 12, day: d, hour: h, minute: m))! }

    @Test func p1_scoreWeights() {
        #expect(ProductivityReport.score(tasks: 0.6, focus: 0.9) == 0.75)
        #expect(ProductivityReport.score(tasks: 0.6, focus: nil) == 0.6)
        #expect(ProductivityReport.score(tasks: nil, focus: nil) == nil)
    }

    @Test func p2_taskTally() {
        let day = DateInterval(start: at(16, 0), end: at(17, 0))
        let r = [ReminderItem(title: "due today, done today", due: at(16, 12), isCompleted: true, completedAt: at(16, 11)),
                 ReminderItem(title: "due today, open", due: at(16, 18)),
                 ReminderItem(title: "overdue, done today", due: at(14, 9), isCompleted: true, completedAt: at(16, 9)),
                 ReminderItem(title: "due tomorrow", due: at(17, 9)),
                 ReminderItem(title: "done yesterday", due: at(15, 9), isCompleted: true, completedAt: at(15, 10))]
        #expect(TaskTally.from(r, in: day) == TaskTally(completed: 2, planned: 3))
    }

    @Test func p3_focusAchievementAndMidnightOverlap() {
        // 23:30–00:30 study across midnight: only 30 min belongs to today. Plus 60 min focus today = 90 of 120 → 0.75.
        let recs = [ActivityRecord(kind: .study, evidence: .measured, title: "s", start: at(15, 23, 30), end: at(16, 0, 30)),
                    ActivityRecord(kind: .focus, evidence: .recorded, title: "f", start: at(16, 9), end: at(16, 10))]
        let r = ProductivityReport(range: .today, records: recs, reminders: [], events: [], isTracking: true,
                                   targets: ProductivityTargets(dailyWorkMinutes: 120), now: at(16, 20), calendar: cal)
        #expect(r.studyMinutes == 30 && r.focusMinutes == 60)
        #expect(r.focusAchievement == 0.75)
        #expect(r.score == 0.75)                                         // no tasks: focus alone
        let meeting = CalendarEvent(title: "m", start: at(16, 13), end: at(16, 14))
        let withMeeting = ProductivityReport(range: .today, records: recs, reminders: [], events: [meeting], isTracking: true,
                                             targets: ProductivityTargets(dailyWorkMinutes: 120), now: at(16, 20), calendar: cal)
        #expect(withMeeting.score == 0.75 && withMeeting.scheduledMeetingMinutes == 60)   // meetings never change the score
    }
}

@Suite struct WeatherReferenceCases {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    @Test func w1_refreshRules() {
        func ago(_ m: Double) -> Date { now.addingTimeInterval(-m * 60) }
        #expect(!WeatherPolicy.shouldFetch(lastFetch: ago(29), now: now, constrained: false, userAsked: false))
        #expect(WeatherPolicy.shouldFetch(lastFetch: ago(31), now: now, constrained: false, userAsked: false))
        #expect(!WeatherPolicy.shouldFetch(lastFetch: ago(60), now: now, constrained: true, userAsked: false))
        #expect(WeatherPolicy.shouldFetch(lastFetch: ago(121), now: now, constrained: true, userAsked: false))
        #expect(!WeatherPolicy.shouldFetch(lastFetch: ago(9), now: now, constrained: false, userAsked: true))
        #expect(WeatherPolicy.shouldFetch(lastFetch: ago(11), now: now, constrained: false, userAsked: true))
        #expect(WeatherPolicy.shouldFetch(lastFetch: now.addingTimeInterval(3600), now: now, constrained: false, userAsked: false))  // clock moved back
    }
}
