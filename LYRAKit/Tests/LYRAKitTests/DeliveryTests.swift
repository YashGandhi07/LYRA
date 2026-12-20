import Foundation
import Testing
@testable import LYRAKit

@Suite struct DeliveryTests {
    @Test func explicitStatementsChooseTheStyle() {
        #expect(DeliveryStyle.choose(userText: "I got the job!") == .celebratory)
        #expect(DeliveryStyle.choose(userText: "I’m stressed about tomorrow") == .calm)
        #expect(DeliveryStyle.choose(userText: "I had a rough day") == .supportive)
        #expect(DeliveryStyle.choose(userText: "Motivate me to start this essay") == .motivational)
    }

    @Test func noExplicitCueStaysWarm() {
        #expect(DeliveryStyle.choose(userText: "What's on my calendar tomorrow?", topic: .schedule) == .professional)
        #expect(DeliveryStyle.choose(userText: "Tell me about the weather") == .warm)
        // Words that merely appear aren't feelings: "job" or "stress test" alone don't change the style.
        #expect(DeliveryStyle.choose(userText: "Find me a job posting") == .warm)
        #expect(DeliveryStyle.choose(userText: "Explain a stress test") == .warm)
    }

    @Test func playfulOnlyWhenTheUserIsPlayful() {
        #expect(DeliveryStyle.choose(userText: "haha okay tell me a joke") == .playful)
        #expect(DeliveryStyle.choose(userText: "I'm bored lol") == .playful)
        #expect(DeliveryStyle.choose(userText: "I'm stressed lol") == .calm)           // stress wins over a laugh
    }

    @Test func topicFallbacks() {
        #expect(DeliveryStyle.choose(userText: "How did I sleep?", topic: .wellbeing) == .calm)
        #expect(DeliveryStyle.choose(userText: "How am I doing on my goal?", topic: .goalProgress) == .motivational)
    }

    @Test func rangesStaySubtle() {
        for s in DeliveryStyle.allCases {
            #expect((0.9...1.06).contains(s.speed))
            #expect(abs(s.pitchCents) <= 50)
            #expect((0.85...1.1).contains(s.gain))
            #expect(!s.wordingGuidance.isEmpty)
        }
    }

    @Test func pausesFollowPunctuation() {
        #expect(SpeechJoin.pause(after: "That works.") > SpeechJoin.pause(after: "If you send it tonight,"))
        #expect(SpeechJoin.pause(after: "If you send it tonight,") > SpeechJoin.pause(after: "the short answer is"))
        #expect(SpeechJoin.pause(after: "Okay.", style: .calm) > SpeechJoin.pause(after: "Okay.", style: .celebratory))
        #expect(SpeechJoin.pause(after: "Okay.") < 0.5)
    }

    @Test func trimRemovesLeadAndTailSilence() {
        let tone = (0..<2_400).map { Float(sin(Double($0) * 0.2)) * 0.3 }
        let padded = SpeechJoin.silence(0.4) + tone + SpeechJoin.silence(0.5)
        let t = SpeechJoin.trim(padded)
        #expect(t.count < tone.count + 2_000)                   // at most a few tens of milliseconds kept
        #expect(t.count >= tone.count - 240)
        #expect(SpeechJoin.trim(SpeechJoin.silence(0.3)).isEmpty)
    }
}
