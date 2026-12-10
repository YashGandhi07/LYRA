import Foundation
import Testing
@testable import LYRAKit

/// The redesign's rules: time-of-day phases and greetings, automations, and sentence pacing for speech.
struct RoutinesTests {
    @Test func dayPhaseBoundaries() {
        let expected: [(Int, DayPhase)] = [(0, .night), (4, .night), (5, .dawn), (9, .dawn), (10, .day), (16, .day),
                                           (17, .dusk), (20, .dusk), (21, .night), (23, .night)]
        for (h, p) in expected { #expect(DayPhase.at(hour: h) == p, "hour \(h)") }
    }

    @Test func greetingFollowsTheClockAndName() {
        #expect(DayPhase.greeting(hour: 7, name: "Yash") == "Good morning, Yash")
        #expect(DayPhase.greeting(hour: 12) == "Good afternoon")
        #expect(DayPhase.greeting(hour: 19, name: "  ") == "Good evening")
        #expect(DayPhase.greeting(hour: 2) == "Good evening")
    }

    @Test func automationsAreHonestAndDistinct() {
        let ids = Automation.allCases.map(\.notificationID)
        #expect(Set(ids).count == ids.count)
        for a in Automation.allCases {
            let words = (a.notificationTitle + " " + a.notificationBody + " " + a.title + " " + a.subtitle).lowercased()
            for banned in ["call", "phone", "alarm", "emergency", "facetime"] {
                #expect(!words.contains(banned), "\(a) mentions \(banned)")
            }
        }
        #expect(Automation.allCases.filter(\.enabledByDefault) == [.jobAlerts])
    }

    @Test func automationGroupsAndLimits() {
        #expect(Automation.filtered(nil).count == Automation.allCases.count)
        #expect(Automation.filtered(.work) == [.jobAlerts, .interviewPrep])
        #expect(Automation.filtered(.study) == [.studyRoutine, .focusSession])
        #expect(Automation.filtered(.personal) == [.morningBriefing])
        let c = Automation.dailyComponents(hour: 30, minute: -5)
        #expect(c.hour == 23 && c.minute == 0 && c.day == nil)          // hour and minute only: repeats daily
        #expect(Automation.focusMinutes(1) == 5 && Automation.focusMinutes(500) == 120 && Automation.focusMinutes(25) == 25)
    }

    @Test func sentencesAreSplitForNaturalPauses() {
        let s = SpeechPhrasing.sentences("Hi Yash. Your meeting with Dr. Lee is at 10.30 today! Ready to start?")
        #expect(s == ["Hi Yash.", "Your meeting with Dr. Lee is at 10.30 today!", "Ready to start?"])
        #expect(SpeechPhrasing.sentences("   ").isEmpty)
        #expect(SpeechPhrasing.sentences("No full stop") == ["No full stop"])
        let long = (1...60).map { "Sentence \($0)." }.joined(separator: " ")
        let parts = SpeechPhrasing.sentences(long)
        #expect(parts.count == 40 && parts.last!.hasSuffix("Sentence 60."))
    }

    @Test func speakingStylesStayNatural() {
        for s in SpeakingStyle.allCases {
            #expect((0.9...1.0).contains(s.rateScale))
            #expect((0.1...0.4).contains(s.sentencePause))
        }
    }
}
