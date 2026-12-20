import Foundation
import LYRAVoice
// Mac-only timing check: voice-probe <folder with model/, reference.wav, reference.txt>
let folder = URL(fileURLWithPath: CommandLine.arguments[1])
let t0 = Date()
try await SignatureVoiceEngine.shared.load(.init(folder: folder))
print(String(format: "load %.1f s", Date().timeIntervalSince(t0)))
for line in ["Good morning, Yash. You've got a lab at two.", "Congratulations, you've invented an omelette. Very brave."] {
    let r0 = Date(); var n = 0; var first: Double?
    for try await c in await SignatureVoiceEngine.shared.stream(line) { if first == nil { first = Date().timeIntervalSince(r0) }; n += c.count }
    let w = Date().timeIntervalSince(r0)
    print(String(format: "first chunk %.2f s, %.1f s audio in %.1f s", first ?? -1, Double(n) / 24000, w))
}
