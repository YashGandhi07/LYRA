import Foundation
import Testing
@testable import LYRAKit

@Suite struct StreamingReplyTests {
    @Test func firstClauseThenSentences() {
        var c = SentenceChunker()
        #expect(c.feed("Honestly, I think you're closer") == [])            // too few words before the comma
        #expect(c.feed("Honestly, I think you're closer than you feel, and") == ["Honestly, I think you're closer than you feel,"])
        #expect(c.feed("Honestly, I think you're closer than you feel, and the hard part is done. Take") == ["and the hard part is done."])
        #expect(c.finish("Honestly, I think you're closer than you feel, and the hard part is done. Take a break.") == ["Take a break."])
    }

    @Test func abbreviationsAndNumbersDontSplit() {
        var c = SentenceChunker()
        #expect(c.feed("Meet Dr. Patel at 3 p.m. tomorrow. Then") == ["Meet Dr. Patel at 3 p.m. tomorrow."])
        var d = SentenceChunker()
        #expect(d.feed("Version 1. 5 is out. Next") == ["Version 1. 5 is out."])
    }

    @Test func guardStopsAnActionClaimMidStream() {
        var g = StreamingReplyGuard()
        #expect(g.release("Sure thing.") == "Sure thing.")
        #expect(g.release("I've sent the message to your manager.") == nil)
        #expect(g.replacement?.hasPrefix("I can't do things") == true)
        #expect(g.release("Anything else?") == nil)
    }

    @Test func guardCatchesScheduleListingAcrossSentences() {
        var g = StreamingReplyGuard()
        #expect(g.release("Your calendar looks busy.") != nil)
        #expect(g.release("You have a call at 3 pm.") == nil)
        #expect(g.replacement == ReplyGuard.scheduleRedirect)
    }

    struct Scripted: ConversationResponder {
        let parts: [String]
        func reply(to text: String, history: [Turn]) async throws -> String { parts.last ?? "" }
        func streamReply(to text: String, history: [Turn]) -> AsyncThrowingStream<String, Error> {
            AsyncThrowingStream { c in for p in parts { c.yield(p) }; c.finish() }
        }
    }

    actor Heard { var pieces: [String] = []; func add(_ p: String) { pieces.append(p) } }

    @Test func sessionSpeaksPiecesAsTheyArrive() async {
        let r = Scripted(parts: ["That's", "That's a fair question, and the short", "That's a fair question, and the short answer is yes. It depends", "That's a fair question, and the short answer is yes. It depends on timing."])
        let s = DialogueSession(responder: r, pipeline: pipeline(.returns(.init(intent: .searchWeb, searchTerm: "x"))), gate: RequestGate())
        let heard = Heard()
        let out = await s.handleStreaming("Should I send the application tonight?") { await heard.add($0) }
        #expect(await heard.pieces == ["That's a fair question, and the short answer is yes.", "It depends on timing."])
        #expect(out.kind == .reply && out.text.hasSuffix("timing."))
    }
}
