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

// --sentinel-eval <file.jsonl> [--model N]: Sentinel v2 on a labelled synthetic split. On-device rules, word model
// and embedding neighbours (no language model); with --model N, at most N uncertain messages also go to the
// Foundation Models labeler (one live call each). The old 8-message H1–H8 set is now part of the development split.
// --write-embeddings <path>: writes the packaged sentence vectors for the dev split (no language model).
if args.first == "--write-embeddings", args.count >= 2 {
    let start = ContinuousClock.now
    guard let training = try? LabeledMessage.developmentSplit(), let hash = SemanticJobIndex.developmentHashForTools(),
          let data = SemanticJobIndex.packagedVectors(for: training, devHash: hash) else { print("embedding unavailable"); exit(1) }
    try data.write(to: URL(fileURLWithPath: args[1]))
    print("wrote \(data.count) bytes for \(training.count) messages in \(ContinuousClock.now - start)")
    exit(0)
}

if args.first == "--sentinel-eval", args.count >= 2 {
    let data = try LabeledMessage.decodeLines(String(contentsOfFile: args[1], encoding: .utf8))
    let maxCalls = args.count == 4 && args[2] == "--model" ? Int(args[3]) ?? 0 : 0
    let local = SentinelEvaluation.local(data)
    print(local.report(title: "\(args[1]) (on-device, no language model)"))
    guard maxCalls > 0 else { exit(0) }
    var used = 0
    let byID = Dictionary(uniqueKeysWithValues: data.map { ($0.id, $0) })
    let e = SentinelEvaluation(rows: await local.rows.asyncMap { row in
        var row = row
        guard !row.predicted.confident, used < maxCalls, let lm = byID[row.id] else { return row }
        used += 1
        let t0 = Date()
        row.predicted = await SentinelClassifier.classify(lm.message, labeler: OnDeviceJobLabeler())
        row.predictedUrgency = UrgencyRules.urgency(lm.message, row.predicted)
        print("\(row.id) model call \(used): \(String(format: "%.1f", Date().timeIntervalSince(t0))) s → \(row.predicted.category.rawValue)")
        return row
    })
    print(e.report(title: "\(args[1]) (with up to \(maxCalls) model calls, used \(used))"))
    exit(0)
}

extension Array {
    func asyncMap<T>(_ f: (Element) async -> T) async -> [T] {
        var out: [T] = []
        for x in self { out.append(await f(x)) }
        return out
    }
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
