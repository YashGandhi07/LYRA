import Foundation
import Testing
@testable import LYRAKit

struct GreetingTests {
    let cal: Calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "America/Toronto")!; return c }()
    func at(_ h: Int, _ m: Int = 0) -> Date { cal.date(from: DateComponents(year: 2026, month: 12, day: 19, hour: h, minute: m))! }

    @Test func greetingFollowsLocalHour() {
        #expect(DayPhase.greeting(hour: 8, name: "Yash") == "Good morning, Yash")
        #expect(DayPhase.greeting(hour: 13, name: "Yash") == "Good afternoon, Yash")
        #expect(DayPhase.greeting(hour: 19, name: "Yash") == "Good evening, Yash")
        #expect(DayPhase.greeting(hour: 8) == "Good morning")
    }

    @Test func savedNameWinsThenMembershipFirstName() {
        #expect(Greeting.name(saved: "  Yash ", membershipName: "Someone Else") == "Yash")
        #expect(Greeting.name(saved: "", membershipName: "Yash Gandhi") == "Yash")
        #expect(Greeting.name(saved: "", membershipName: nil) == "")
        #expect(Greeting.name(saved: "   ", membershipName: "  ") == "")
    }

    @Test func nameIsOfferedAtMostOnce() {
        #expect(Greeting.shouldOfferName(resolved: "", alreadyAsked: false))
        #expect(!Greeting.shouldOfferName(resolved: "", alreadyAsked: true))
        #expect(!Greeting.shouldOfferName(resolved: "Yash", alreadyAsked: false))
    }

    @Test func nextChangesAreTheUpcomingBoundaries() {
        let n = Greeting.nextChanges(after: at(11, 30), calendar: cal, count: 4)
        #expect(n == [at(12), at(17), at(21), cal.date(byAdding: .day, value: 1, to: at(4))!])
        #expect(Greeting.nextChanges(after: at(12), calendar: cal, count: 1) == [at(17)])   // strictly after
    }
}
