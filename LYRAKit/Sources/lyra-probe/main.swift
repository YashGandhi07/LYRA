// Mac test harness: sends ONE request through the same pipeline the app and "Ask LYRA" use.
// At most one On-Device model call per run (none if a pre-model check stops the request).
// Usage: lyra-probe "<request>" [--confirm yes|no]
//   --confirm answers the confirmation step for a state-changing action (simulated; nothing executes).
//   Without it, no confirmation is available and a state-changing action is never carried out.
import Foundation
import LYRAKit

var args = Array(CommandLine.arguments.dropFirst())

// --voice-check: choose LYRA's voice and render one sentence to memory (no playback, no file, no model call).
if args == ["--voice-check"] {
    let installed = SystemVoiceCatalog.installed()
    guard let choice = VoiceSelector.choose(from: installed) else { print("voice: none"); exit(1) }
    print("voice:        \(choice.voice.name) \(choice.voice.language) quality=\(choice.voice.quality) female=\(choice.voice.isFemale)")
    print("suggestion:   \(choice.suggestion ?? "none")")
    let frames = await VoiceRender.frames(of: "Hi, I'm LYRA. What would you like to do?", voiceIdentifier: choice.voice.identifier)
    print("rendered:     \(frames.frames) frames at \(frames.sampleRate) Hz = \(String(format: "%.2f", Double(frames.frames) / max(frames.sampleRate, 1))) s (in memory only)")
    exit(frames.frames > 0 ? 0 : 1)
}

// --briefing morning|evening: sample-data briefing, reworded by the on-device model (one call), then checked.
if args.count == 2, args[0] == "--briefing", let kind = Briefing.Kind(rawValue: args[1]) {
    struct Capture: BriefingRephrasing {
        let inner = OnDeviceBriefingRephraser()
        func rephrase(_ b: Briefing) async throws -> String {
            let raw = try await inner.rephrase(b)
            print("model raw:    \(raw.replacingOccurrences(of: "\n", with: " "))")
            return raw
        }
    }
    var cal = Calendar(identifier: .gregorian); cal.timeZone = .current
    let now = cal.date(bySettingHour: kind == .evening ? 21 : 7, minute: kind == .evening ? 0 : 30, second: 0, of: Date())!
    let b = try await BriefingBuilder.build(kind, source: SampleData(day: now, calendar: cal), now: now, calendar: cal)
    print("facts text:   \(b.text)")
    let t0 = Date()
    let n = await BriefingNarrator.narrate(b, with: Capture())
    print("used model:   \(n.usedModel)")
    print("final:        \(n.text)")
    print("seconds:      \(String(format: "%.1f", Date().timeIntervalSince(t0)))")
    exit(0)
}

// --sentinel-holdout [--model N]: held-out synthetic messages (written after the rules were tuned).
// Rules first; the on-device model is asked only for uncertain messages, at most N calls (default 0).
if args.first == "--sentinel-holdout" {
    let maxCalls = args.count == 3 && args[1] == "--model" ? Int(args[2]) ?? 0 : 0
    let d = Date(timeIntervalSince1970: 1_796_000_000)
    let held: [(String, IncomingMessage, JobCategory)] = [
        ("H1", .init(source: .mail, sender: "people@orbit.example", subject: "Let's talk", body: "We enjoyed your portfolio and would love to set up a 30-minute video call with our design lead next Tuesday. Which times work?", receivedAt: d), .interviewInvite),
        ("H2", .init(source: .mail, sender: "offers@orbit.example", subject: "Welcome aboard!", body: "Congratulations! We're excited to have you join Orbit as a Junior iOS Developer. Your contract and salary details are attached; please sign by Monday.", receivedAt: d), .jobOffer),
        ("H3", .init(source: .mail, sender: "no-reply@hire.example", subject: "Regarding your candidacy", body: "After careful consideration we will not be moving ahead with your candidacy at this time. We wish you the best.", receivedAt: d), .rejection),
        ("H4", .init(source: .messages, sender: "Lena", subject: "", body: "Hey! I'm sourcing engineers for a startup in Toronto building health apps. Any interest in hearing more?", receivedAt: d), .recruiterOutreach),
        ("H5", .init(source: .mail, sender: "careers@nova.example", subject: "We got it", body: "This confirms we have your submission for the QA Analyst opening. Our team will be in touch if there's a match.", receivedAt: d), .applicationUpdate),
        ("H7", .init(source: .messages, sender: "Dad", subject: "", body: "How did the interview go?? Call me when you can.", receivedAt: d), .notJobRelated),
        ("H8", .init(source: .mail, sender: "tests@skills.example", subject: "Your take-home assignment", body: "Please complete the take-home project for the Mobile Engineer role and submit it within 72 hours.", receivedAt: d), .applicationUpdate),
        ("H6", .init(source: .mail, sender: "events@meetup.example", subject: "Swift meetup tonight", body: "Join us tonight for talks on SwiftUI and networking with local developers. Pizza provided!", receivedAt: d), .notJobRelated),
    ]
    var used = 0, correct = 0
    struct Capped: JobMessageLabeling {
        let inner = OnDeviceJobLabeler()
        func label(_ m: IncomingMessage) async throws -> JobCategory { try await inner.label(m) }
    }
    for (id, m, expected) in held {
        let rules = JobRules.classify(m)
        var final = rules
        if !rules.confident && used < maxCalls {
            used += 1
            let t0 = Date()
            final = await SentinelClassifier.classify(m, labeler: Capped())
            print("\(id) model call \(used): \(String(format: "%.1f", Date().timeIntervalSince(t0))) s")
        }
        if final.category == expected { correct += 1 }
        print("\(id) expected=\(expected.rawValue) rules=\(rules.category.rawValue) confident=\(rules.confident) final=\(final.category.rawValue) method=\(final.method.rawValue) \(final.category == expected ? "OK" : "WRONG")")
    }
    print("held-out accuracy: \(correct)/\(held.count); model calls: \(used)")
    exit(0)
}

// --call "follow-up": practice LYRA Call with the sample morning briefing (silent speech), one follow-up, hang up.
if args.count == 2, args[0] == "--call" {
    actor Silent: SpeechOutput {
        func speak(_ text: String) async -> SpeechEnd { .finished }
        func stop() async {}
    }
    let cal: Calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = .current; return c }()
    let now = cal.date(bySettingHour: 7, minute: 30, second: 0, of: Date())!
    let session = DialogueSession(responder: OnDeviceConversation(), pipeline: Pipeline(), gate: RequestGate())
    let call = LYRACall(purpose: .morningBriefing, session: session, output: Silent()) {
        (try? await BriefingBuilder.build(.morning, source: SampleData(day: now, calendar: cal), now: now, calendar: cal).text) ?? ""
    }
    print("alarm title:  \(CallPresentation.alertTitle(for: .morningBriefing)) (honest: \(CallPresentation.isHonest(CallPresentation.alertTitle(for: .morningBriefing))))")
    print("opening:      \(await call.answer())")
    let t0 = Date()
    let r = await call.followUp(args[1])
    print("user:         \(args[1])")
    print("lyra [\(r.kind.rawValue)]: \(r.text)")
    print("seconds:      \(String(format: "%.1f", Date().timeIntervalSince(t0)))")
    await call.hangUp()
    print("after hang-up: state=\(await call.state.rawValue) memory=\(await session.remembered().count) turns")
    exit(0)
}

// --chat "turn 1" ["turn 2" ...]: a typed conversation through DialogueSession (one model call per
// conversational turn; action turns go through the full pipeline; nothing executes).
if args.first == "--chat", args.count >= 2 {
    let session = DialogueSession(responder: OnDeviceConversation(), pipeline: Pipeline(), gate: RequestGate())
    for turn in args.dropFirst() {
        let t0 = Date()
        let r = await session.handle(turn)
        print("user:         \(turn)")
        print("lyra [\(r.kind.rawValue)]: \(r.text)")
        if let o = r.outcome {
            if let g = o.generated { print("generated:    intent=\(g.intent.rawValue) searchTerm=\(g.searchTerm ?? "nil") appName=\(g.appName ?? "nil")") }
            print("pipeline:     \(o.verdict) (model calls \(o.modelCalls))")
        }
        print("seconds:      \(String(format: "%.1f", Date().timeIntervalSince(t0)))")
    }
    await session.end()
    print("memory after end: \(await session.remembered().count) turns")
    exit(0)
}
var confirmer: any ActionConfirming = NoConfirmation()
if args.count == 3, args[1] == "--confirm", ["yes", "no"].contains(args[2]) {
    let answer: ConfirmationDecision = args[2] == "yes" ? .confirmed : .declined
    confirmer = ClosureConfirmation { action in
        print("confirmation: \(action.description) [\(action.risk.rawValue)] → \(answer.rawValue)")
        return answer
    }
    args.removeLast(2)
}
guard args.count == 1, let utterance = args.first else {
    FileHandle.standardError.write(Data("usage: lyra-probe \"<request>\" [--confirm yes|no]\n".utf8)); exit(2)
}
print("availability: \(OnDeviceGenerator.availability())")
print("energy:       \(EnergyState.current())")
let start = Date()
let o = await Pipeline(confirmer: confirmer).run(utterance)
print("request:      \(utterance)")
if let g = o.generated {
    print("generated:    intent=\(g.intent.rawValue) searchTerm=\(g.searchTerm.map { "\"\($0)\"" } ?? "nil") appName=\(g.appName.map { "\"\($0)\"" } ?? "nil")")
}
print("plan:         \(o.plan ?? "<none>")")
if let v = o.validatorVerdict, v != o.verdict { print("validator:    \(v)") }
print("verdict:      \(o.verdict)")
print("stage:        \(o.stage.rawValue)")
print("message:      \(o.summary)")
if let e = o.errorDescription { print("error:        \(e)") }
print("model calls:  \(o.modelCalls)")
print(String(format: "seconds:      %.1f", Date().timeIntervalSince(start)))
exit(o.isAllowed ? 0 : 1)
