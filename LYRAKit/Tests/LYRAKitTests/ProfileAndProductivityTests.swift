import Foundation
import Testing
@testable import LYRAKit

/// An in-memory preference store standing in for the app's.
final class MemoryPreferences: PreferenceStore {
    var values: [String: Any] = [:]
    func object(forKey key: String) -> Any? { values[key] }
    func set(_ value: Any?, forKey key: String) { values[key] = value }
}

@Suite struct OnboardingTests {
    @Test func firstRunShowsOnboardingOnce() {
        let store = MemoryPreferences()
        #expect(Onboarding.needsOnboarding(store))
        Onboarding.complete(name: "  Yash  ", in: store)
        // Every later launch reads the same store: never again.
        for _ in 0..<5 { #expect(!Onboarding.needsOnboarding(store)) }
        #expect(Onboarding.storedName(store) == "Yash")
    }

    @Test func skippingTheNameStillCompletesOnboarding() {
        let store = MemoryPreferences()
        Onboarding.complete(name: "   ", in: store)
        #expect(!Onboarding.needsOnboarding(store))
        #expect(store.values[PreferenceKey.preferredName] == nil)
    }

    @Test func aLostFlagIsRecoveredFromOtherPreferences() {
        // The bug report: the app keeps asking. If the flag is missing but the app was clearly used, don't ask.
        let store = MemoryPreferences()
        store.values["voiceIdentifier"] = "com.apple.voice.Example"
        #expect(!Onboarding.needsOnboarding(store))
        #expect(store.values[PreferenceKey.onboardingComplete] as? Bool == true)
    }

    @Test func anExplicitResetAsksAgain() {
        let store = MemoryPreferences()
        Onboarding.complete(name: "Yash", in: store)
        store.values = [:]                       // Settings → Privacy → Reset clears everything
        #expect(Onboarding.needsOnboarding(store))
    }

    @Test func stringFlagsAreHonoured() {
        let store = MemoryPreferences()
        store.values["voiceIdentifier"] = "x"           // would otherwise trigger recovery
        store.values[PreferenceKey.onboardingComplete] = "NO"
        #expect(Onboarding.needsOnboarding(store))
        store.values[PreferenceKey.onboardingComplete] = "YES"
        #expect(!Onboarding.needsOnboarding(store))
    }

    @Test func namesAreCleaned() {
        #expect(UserName.normalized("  Ada   Lovelace \n") == "Ada Lovelace")
        #expect(UserName.normalized("Ya\u{202E}sh\u{0007}") == "Yash")
        #expect(UserName.normalized(String(repeating: "x", count: 100)).count == UserName.maxLength)
        #expect(UserName.normalized("   ").isEmpty)
    }
}

@Suite struct ProductivityTests {
    let cal: Calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!; return c }()
    var now: Date { cal.date(from: DateComponents(year: 2026, month: 12, day: 9, hour: 18))! }
    func at(_ dayOffset: Int, _ h: Int, _ m: Int = 0) -> Date {
        cal.date(byAdding: .day, value: dayOffset, to: cal.date(from: DateComponents(year: 2026, month: 12, day: 9, hour: h, minute: m))!)!
    }
    func session(_ kind: ActivityKind, day: Int, from h: Int, minutes: Int, _ e: Evidence = .measured) -> ActivityRecord {
        ActivityRecord(kind: kind, evidence: e, title: kind.label, start: at(day, h), end: at(day, h).addingTimeInterval(Double(minutes) * 60))
    }

    @Test func rangesCoverWholeDaysEndingNow() {
        let w = InsightRange.week.interval(now: now, calendar: cal)
        #expect(w.start == at(-6, 0) && w.end == now)
        let prev = InsightRange.week.previousInterval(now: now, calendar: cal)
        #expect(prev.end == w.start && prev.start == at(-13, 0))
        #expect(InsightRange.today.interval(now: now, calendar: cal).start == at(0, 0))
    }

    @Test func taskCompletionIsCompletedOverPlanned() {
        let reminders = [
            ReminderItem(title: "a", due: at(-1, 9), isCompleted: true, completedAt: at(-1, 10)),
            ReminderItem(title: "b", due: at(-2, 9)),                                            // planned, not done
            ReminderItem(title: "c", isCompleted: true, completedAt: at(0, 8)),                  // done, no due date
            ReminderItem(title: "d", due: at(-20, 9), isCompleted: true, completedAt: at(-20, 9)), // outside 7D
            ReminderItem(title: "e", due: at(5, 9)),                                             // future
        ]
        let t = TaskTally.from(reminders, in: InsightRange.week.interval(now: now, calendar: cal))
        #expect(t.completed == 2 && t.planned == 3 && t.outstanding == 1)
        #expect(t.rate == 2.0 / 3.0)
        #expect(TaskTally(completed: 0, planned: 0).rate == nil)
    }

    @Test func noDataMeansNoScoreNotZero() {
        let r = ProductivityReport(range: .week, records: [], reminders: [], events: [], isTracking: false, now: now, calendar: cal)
        #expect(r.score == nil && r.focusAchievement == nil && !r.hasData)
    }

    @Test func focusAchievementUsesTheDailyTarget() {
        // 7 days × 60-minute target = 420 minutes. 210 measured minutes → 50%.
        let records = [session(.focus, day: -1, from: 9, minutes: 120), session(.study, day: -3, from: 14, minutes: 90, .recorded)]
        let r = ProductivityReport(range: .week, records: records, reminders: [], events: [], isTracking: true,
                                   targets: .init(dailyWorkMinutes: 60), now: now, calendar: cal)
        #expect(r.focusMinutes == 120 && r.studyMinutes == 90 && r.sessions == 2)
        #expect(r.focusAchievement == 0.5)
        #expect(r.score == 0.5)   // no tasks planned, so focus achievement alone
    }

    @Test func scoreWeighsBothComponentsEqually() {
        #expect(ProductivityReport.score(tasks: 1, focus: 0.5) == 0.75)
        #expect(ProductivityReport.score(tasks: 0.8, focus: nil) == 0.8)
        #expect(ProductivityReport.score(tasks: nil, focus: nil) == nil)
    }

    @Test func meetingsAreScheduledAndNeverCountTowardsTheScore() {
        let events = [CalendarEvent(title: "Sync", start: at(-1, 9), end: at(-1, 10)),
                      CalendarEvent(title: "Later today", start: at(0, 20), end: at(0, 21)),   // hasn't happened
                      CalendarEvent(title: "Holiday", start: at(-2, 0), end: at(-1, 0), isAllDay: true)]
        let r = ProductivityReport(range: .week, records: [], reminders: [], events: events, isTracking: false, now: now, calendar: cal)
        #expect(r.scheduledMeetingMinutes == 60)
        #expect(r.score == nil)
        #expect(r.breakdown.map(\.kind) == [.meeting] && r.breakdown[0].evidence == .scheduled)
    }

    @Test func sessionsAreClippedToTheRange() {
        // Starts 30 minutes before the 7D window opens: only the part inside counts.
        let s = ActivityRecord(kind: .deepWork, evidence: .measured, title: "Late night", start: at(-7, 23, 30), end: at(-6, 1))
        let r = ProductivityReport(range: .week, records: [s], reminders: [], events: [], isTracking: true, now: now, calendar: cal)
        #expect(r.deepWorkMinutes == 60)
    }

    @Test func bucketsMatchTheRange() {
        let records = [session(.focus, day: 0, from: 9, minutes: 60), session(.focus, day: -2, from: 9, minutes: 30)]
        func report(_ range: InsightRange) -> ProductivityReport {
            ProductivityReport(range: range, records: records, reminders: [], events: [], isTracking: true, now: now, calendar: cal)
        }
        #expect(report(.today).buckets.count == 6)          // 00–18 in 3-hour blocks
        #expect(report(.week).buckets.count == 7)
        #expect(report(.week).buckets.last?.workMinutes == 60)
        #expect(report(.month).buckets.count == 30)
        #expect(report(.quarter).buckets.count == 13)        // 90 days in weeks
        let year = report(.year)                              // 365 days in months: 12 or 13 with partial ends
        #expect((12...13).contains(year.buckets.count))
        #expect(year.buckets.reduce(0) { $0 + $1.workMinutes } == 90)
        #expect(InsightRange.year.days == 365 && InsightRange.year.title == "Year" && InsightRange.week.title == "Week")
        #expect(report(.week).buckets.reduce(0) { $0 + $1.workMinutes } == 90)
    }

    @Test func previousPeriodIsComparedLikeForLike() {
        // 60 min this week, 30 min the week before, 60-minute daily target.
        let records = [session(.focus, day: -1, from: 9, minutes: 60), session(.focus, day: -9, from: 9, minutes: 30)]
        let current = ProductivityReport(range: .week, records: records, reminders: [], events: [], isTracking: true,
                                     targets: .init(dailyWorkMinutes: 60), now: now, calendar: cal)
        let before = ProductivityReport.previous(range: .week, records: records, reminders: [], events: [], isTracking: true,
                                                 targets: .init(dailyWorkMinutes: 60), now: now, calendar: cal)
        #expect(current.focusMinutes == 60 && before.focusMinutes == 30)
        #expect(before.buckets.count == 7)
        #expect(current.focusAchievement == 60.0 / 420 && before.focusAchievement == 30.0 / 420)
    }

    @Test func archiveValidatesPrunesAndRoundTrips() throws {
        var a = ActivityArchive()
        try a.add(session(.focus, day: -1, from: 9, minutes: 25), now: now)
        #expect(throws: ActivityValidationError.endsBeforeStart) {
            try a.add(ActivityRecord(kind: .focus, evidence: .recorded, title: "x", start: at(0, 10), end: at(0, 9)), now: now)
        }
        #expect(throws: ActivityValidationError.inTheFuture) { try a.add(session(.study, day: 1, from: 9, minutes: 30), now: now) }
        #expect(throws: ActivityValidationError.tooLong) { try a.add(session(.study, day: -1, from: 0, minutes: 13 * 60), now: now) }
        #expect(throws: ActivityValidationError.scheduledNotAllowed) { try a.add(session(.meeting, day: -1, from: 9, minutes: 30, .scheduled), now: now) }

        let restored = try ActivityArchive.decode(a.encoded())   // what survives an app restart or update
        #expect(restored == a && restored.records.count == 1)

        // Records older than 400 days are dropped on the next write.
        var old = ActivityArchive(records: [session(.focus, day: -500, from: 9, minutes: 30)])
        try old.add(session(.focus, day: -1, from: 9, minutes: 30), now: now)
        #expect(old.records.count == 1)
    }

    @Test func aNewerArchiveVersionIsRefused() throws {
        let future = #"{"version":99,"records":[]}"#.data(using: .utf8)!
        #expect(throws: DecodingError.self) { try ActivityArchive.decode(future) }
    }
}
