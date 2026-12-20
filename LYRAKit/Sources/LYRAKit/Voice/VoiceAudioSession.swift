import AVFoundation
import Foundation

/// One place that configures the iPhone's audio for each voice stage.
/// - Listening: play-and-record, spoken through the speaker (not the earpiece), Bluetooth headsets allowed.
/// - Speaking: playback with the spoken-audio mode, so replies play at full volume even with the ringer switch on
///   silent (the default "solo ambient" category obeys the switch, which made LYRA silent on a muted iPhone).
/// Other audio is ducked while LYRA talks and resumes afterwards.
public enum VoiceAudioSession {
    public static func forListening() throws {
        #if os(iOS)
        let s = AVAudioSession.sharedInstance()
        try s.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker, .allowBluetoothHFP, .duckOthers])
        try s.setActive(true)
        VoiceTrace.note("session.listen", route())
        #endif
    }

    /// False when iOS refuses audio (for example the app has just gone to the background): the reply isn't played.
    @discardableResult
    public static func forSpeaking() -> Bool {
        #if os(iOS)
        let s = AVAudioSession.sharedInstance()
        do {
            try s.setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
            try s.setActive(true)
            VoiceTrace.note("session.speak", route())
        } catch {
            VoiceTrace.note("session.speak.refused", String(describing: error))
            return false
        }
        #endif
        return true
    }

    public static func release() {
        #if os(iOS)
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        #endif
    }

    #if os(iOS)
    static func route() -> String {
        let s = AVAudioSession.sharedInstance()
        let out = s.currentRoute.outputs.map(\.portType.rawValue).joined(separator: "+")
        let input = s.currentRoute.inputs.map(\.portType.rawValue).joined(separator: "+")
        return "out=\(out) in=\(input) vol=\(String(format: "%.2f", s.outputVolume)) cat=\(s.category.rawValue) mode=\(s.mode.rawValue)"
    }
    #endif
}

/// A trace of the last voice turns: stage names, timings, the audio route and error types. Never what was said,
/// never audio. Kept in memory (last 200 entries); the app may install a `sink` (debug builds write it to a file).
public enum VoiceTrace {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var entries: [[String: String]] = []
    nonisolated(unsafe) public static var sink: (@Sendable ([[String: String]]) -> Void)?
    private static let start = Date()

    public static func note(_ stage: String, _ detail: String = "") {
        let entry = ["t": String(format: "%.2f", Date().timeIntervalSince(start)), "stage": stage, "detail": detail]
        let snapshot: [[String: String]] = lock.withLock {
            entries.append(entry)
            if entries.count > 200 { entries.removeFirst(entries.count - 200) }
            return entries
        }
        sink?(snapshot)
    }

    public static var recent: [[String: String]] { lock.withLock { entries } }
}
