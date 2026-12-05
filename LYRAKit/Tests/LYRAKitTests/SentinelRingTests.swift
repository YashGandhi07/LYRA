import Foundation
import Testing
@testable import LYRAKit

/// When may job news ring a LYRA alarm? Only for rule-chosen, important, high-urgency, clean messages,
/// when enabled, outside quiet hours, at most once per gap, and never for duplicates.
struct SentinelRingTests {
    static var cal: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!; return c }
    static func at(_ h: Int, _ m: Int = 0) -> Date { cal.date(from: DateComponents(year: 2026, month: 12, day: 4, hour: h, minute: m))! }

    static func result(_ cat: JobCategory = .interviewInvite, method: Classification.Method = .rules, urgency: Urgency = .high,
                       instructions: Bool = false, duplicate: Bool = false) -> Sentinel.Result {
        let c = Classification(category: cat, confident: true, method: method, scores: [:], containsInstructions: instructions)
        return Sentinel.Result(duplicate: duplicate, classification: duplicate ? nil : c, urgency: urgency, decision: .silent)
    }

    func ring(_ r: Sentinel.Result, enabled: Bool = true, at date: Date = at(10), ringer: JobAlertRinger = JobAlertRinger()) async -> Bool {
        await ringer.shouldRing(r, enabled: enabled, policy: NotificationPolicy(), now: date, calendar: Self.cal)
    }

    @Test func ringsOnlyForTrustedUrgentImportantNews() async {
        #expect(await ring(Self.result()))
        #expect(await ring(Self.result(.jobOffer)))
        #expect(await ring(Self.result(), enabled: false) == false)
        #expect(await ring(Self.result(method: .combined)) == false)          // learned label: never rings
        #expect(await ring(Self.result(method: .model)) == false)
        #expect(await ring(Self.result(urgency: .normal)) == false)
        #expect(await ring(Self.result(.recruiterOutreach)) == false)          // not an important category
        #expect(await ring(Self.result(.suspicious)) == false)
        #expect(await ring(Self.result(instructions: true)) == false)
        #expect(await ring(Self.result(duplicate: true)) == false)
    }

    @Test func quietHoursNeverRing() async {
        #expect(await ring(Self.result(), at: Self.at(23)) == false)
        #expect(await ring(Self.result(), at: Self.at(6, 59)) == false)
        #expect(await ring(Self.result(), at: Self.at(7)))
    }

    @Test func atMostOneRingPerGap() async {
        let ringer = JobAlertRinger(minimumGap: 30 * 60)
        #expect(await ring(Self.result(), at: Self.at(10), ringer: ringer))
        #expect(await ring(Self.result(.jobOffer), at: Self.at(10, 20), ringer: ringer) == false)
        #expect(await ring(Self.result(), at: Self.at(10, 30), ringer: ringer))
        // A refused ring doesn't reset the gap.
        #expect(await ring(Self.result(method: .combined), at: Self.at(11, 5), ringer: ringer) == false)
        #expect(await ring(Self.result(), at: Self.at(11, 0), ringer: ringer))
    }

    @Test func oneOffAlarmsMustBeSoonAndInTheFuture() async {
        struct Granted: AlarmScheduling {
            func authorization() async -> PermissionState { .granted }
            func schedule(_ request: CallAlarmRequest) async throws {}
            func cancel(id: UUID) async throws {}
        }
        let daily = BriefingSchedule(kind: .morning, hour: 7, minute: 0, useAlarm: true)
        func attempt(_ lead: TimeInterval) async -> AlarmSchedulingError? {
            do throws(AlarmSchedulingError) {
                try await CallAlarms.schedule(CallAlarmRequest(purpose: .jobAlert, schedule: daily, fireAt: Date().addingTimeInterval(lead)), with: Granted())
                return nil
            } catch { return error }
        }
        #expect(await attempt(5) == nil)
        #expect(await attempt(-5) == .invalidSchedule)
        #expect(await attempt(25 * 3600) == .invalidSchedule)
    }

    @Test func quietHoursHelperMatchesThePolicy() {
        var p = NotificationPolicy()
        #expect(p.isQuiet(at: Self.at(22), calendar: Self.cal) && !p.isQuiet(at: Self.at(12), calendar: Self.cal))
        p.quietStartHour = 9; p.quietEndHour = 9
        #expect(!p.isQuiet(at: Self.at(9), calendar: Self.cal))                // equal: no quiet hours
        p.quietStartHour = 13; p.quietEndHour = 15
        #expect(p.isQuiet(at: Self.at(14), calendar: Self.cal) && !p.isQuiet(at: Self.at(15), calendar: Self.cal))
    }
}
