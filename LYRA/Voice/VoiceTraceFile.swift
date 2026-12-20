#if DEBUG
import Foundation
import LYRAKit

/// Debug builds only: writes the voice trace (stages and timings, never words or audio) to Documents/voice-trace.json
/// so a failing conversation on the iPhone can be diagnosed. Release builds keep it in memory only.
enum VoiceTraceFile {
    static func install() {
        VoiceTrace.sink = { entries in
            guard let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first,
                  let data = try? JSONSerialization.data(withJSONObject: entries, options: [.prettyPrinted]) else { return }
            try? data.write(to: dir.appendingPathComponent("voice-trace.json"), options: [.atomic, .completeFileProtection])
        }
    }
}
#endif
