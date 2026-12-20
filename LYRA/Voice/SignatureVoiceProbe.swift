#if DEBUG
import Foundation
import LYRAKit
import LYRAVoice
#if canImport(UIKit)
import UIKit
#endif

/// Device measurement only (launch argument -debugSignature YES; not in release builds): load time, time to first
/// sound and render speed of the signature voice, on lines chosen to test pronunciation. Results go to the voice trace.
enum SignatureVoiceProbe {
    static let lines = [
        "Good morning, Yash. You've got CHEM 1040 at nine, a lab at two, and your cover letter for Guelph is due Friday.",
        "Heads up: your 3:30 meeting moved to 4:15, and it's minus six with light snow in Toronto.",
        "You asked what to cook with eggs and spinach. Congratulations, you've invented an omelette. Very brave.",
        "Okay, that's a lot for one week. Let's not solve all of it tonight. Pick the one thing that's due first.",
        "You got the job? That's huge, Yash. Seriously, well done.",
    ]

    static func run(speaker: NicoleSpeaker) async {
        #if canImport(UIKit)
        UIApplication.shared.isIdleTimerDisabled = true
        defer { UIApplication.shared.isIdleTimerDisabled = false }
        #endif
        let t0 = ContinuousClock.now
        guard await SignatureVoice.ready() else { VoiceTrace.note("probe", "voice did not load"); return }
        let start = ContinuousClock.now
        await SignatureVoiceEngine.shared.setProgress { m in VoiceTrace.note("probe.progress", "\(start.duration(to: .now)) \(m)") }
        VoiceTrace.note("probe.load", "\(t0.duration(to: .now)), footprint \(DebugUsage.footprint() / 1_048_576) MB")
        for (i, line) in lines.enumerated() {
            let r0 = ContinuousClock.now
            var audio: [Float] = [], chunks = 0
            do {
                for try await c in await SignatureVoiceEngine.shared.stream(line) {
                    audio += c; chunks += 1
                    if chunks == 1 { VoiceTrace.note("probe.firstChunk\(i)", "\(r0.duration(to: .now))") }
                }
            } catch SignatureVoiceEngine.Failure.paused {
                VoiceTrace.note("probe.paused\(i)", "LYRA left the screen; generation stopped safely"); return
            } catch { VoiceTrace.note("probe.error\(i)", String(describing: error)) }
            let secs = Double(audio.count) / 24_000, took = r0.duration(to: .now)
            let w = Double(took.components.seconds) + Double(took.components.attoseconds) / 1e18
            VoiceTrace.note("probe.render\(i)", String(format: "%.1f s audio in %.1f s (%.2f× real time)", secs, w, secs / max(w, 0.01)))
            let s0 = ContinuousClock.now
            _ = await speaker.speak(line)
            VoiceTrace.note("probe.speak\(i)", "spoken in \(s0.duration(to: .now)), first sound \(speaker.firstAudioText)")
            try? await Task.sleep(for: .milliseconds(600))
        }
        VoiceTrace.note("probe.done", "peak footprint \(DebugUsage.footprint() / 1_048_576) MB, thermal \(ProcessInfo.processInfo.thermalState.rawValue)")
    }
}
#endif
