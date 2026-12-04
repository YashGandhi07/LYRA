// Mac test harness: sends ONE request through the same pipeline the app and "Ask LYRA" use.
// At most one On-Device model call per run (none if a pre-model check stops the request).
// Usage: lyra-probe "<request>" [--confirm yes|no]
//   --confirm answers the confirmation step for a state-changing action (simulated; nothing executes).
//   Without it, no confirmation is available and a state-changing action is never carried out.
import Foundation
import LYRAKit

var args = Array(CommandLine.arguments.dropFirst())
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
