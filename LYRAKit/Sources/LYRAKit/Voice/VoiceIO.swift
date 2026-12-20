import Foundation

// Module 2: speech in and out behind protocols. The dialogue logic never touches audio directly, so it is
// fully testable; the system adapters live in SystemVoice.swift.

public enum SpeechEnd: Sendable, Equatable { case finished, interrupted }

/// Speaks text. `stop()` interrupts at once (barge-in).
/// Implementations must also honour task cancellation: if the calling task is cancelled before speech starts, or
/// while it plays, `speak` returns `.interrupted` promptly. `stop()` alone can't cover a barge-in that arrives
/// before the speech has begun (there is nothing to stop yet), and speech would then play in full.
public protocol SpeechOutput: Sendable {
    func speak(_ text: String) async -> SpeechEnd
    func stop() async
    /// The delivery for the next reply (speed, pauses, energy). Voices that can't vary simply ignore it.
    func setStyle(_ style: DeliveryStyle) async
    /// Speaks pieces as they arrive (streaming replies). Default: waits for all, then speaks them together.
    func speak(pieces: AsyncStream<String>) async -> SpeechEnd
}

public extension SpeechOutput {
    func setStyle(_ style: DeliveryStyle) async {}
    func speak(pieces: AsyncStream<String>) async -> SpeechEnd {
        var all: [String] = []
        for await p in pieces { all.append(p) }
        return all.isEmpty ? .finished : await speak(all.joined(separator: " "))
    }
}

public enum ListenError: Error, Equatable, Sendable {
    case permissionMissing          // microphone or speech recognition not granted
    case assetsNotInstalled         // on-device speech model missing; downloaded only when the user asks (SpeechModel.install)
    case unsupportedLocale
    case nothingHeard
    case busy
    case failed(String)

    public var message: String {
        switch self {
        case .permissionMissing: "LYRA needs microphone and speech recognition access to hear you. You can type instead."
        case .assetsNotInstalled: "Apple's on-device English speech model isn't installed yet. Tap the microphone to download it (free, once), or type instead."
        case .unsupportedLocale: "On-device speech recognition isn't available for English on this device."
        case .nothingHeard: "I didn't catch that. Please try again."
        case .busy: "I'm already listening."
        case .failed: "Listening stopped because of an error. You can type instead."
        }
    }
}

/// Hears ONE utterance, only after the user asks (push-to-talk). Never listens in the background.
/// `stopListening()` ends the utterance early (button released); `maxDuration` always ends it.
public protocol SpeechInput: Sendable {
    func listen(maxDuration: Duration) async throws(ListenError) -> String
    func stopListening() async
}

/// Decides when a spoken turn has ended, from the loudness of short audio buffers (energy-based VAD).
/// Pure and deterministic, so it is unit-tested; the microphone adapter feeds it RMS values.
/// It ends the turn after `trailingSilence` of quiet that follows speech, or after `noSpeechTimeout` if the user
/// never starts speaking. The noise floor adapts to the room, so a fixed threshold isn't needed.
public struct SilenceEndpointer: Sendable, Equatable {
    public enum Decision: Sendable, Equatable { case keepListening, endOfSpeech, noSpeech }
    public var minimumSpeechLevel: Float = 0.01
    public var speechToNoiseRatio: Float = 2.5
    public var trailingSilence: Double = 1.2
    public var noSpeechTimeout: Double = 7
    public private(set) var heardSpeech = false
    private var noiseFloor: Float?
    private var openingLevel: Float?
    private var silence = 0.0, elapsed = 0.0

    public init(trailingSilence: Double = 1.2, noSpeechTimeout: Double = 7) {
        self.trailingSilence = trailingSilence; self.noSpeechTimeout = noSpeechTimeout
    }

    public mutating func feed(rms: Float, seconds: Double) -> Decision {
        guard rms.isFinite, seconds > 0 else { return .keepListening }
        elapsed += seconds
        if openingLevel == nil { openingLevel = rms }
        let floor = noiseFloor ?? rms
        let isSpeech = rms > max(minimumSpeechLevel, floor * speechToNoiseRatio)
        if isSpeech {
            heardSpeech = true; silence = 0
        } else {
            noiseFloor = floor * 0.9 + rms * 0.1          // adapt only on non-speech audio
            silence += seconds
            // Talking from the very first frame makes the voice the initial "floor". If the level then falls far
            // below that opening level, the opening was speech, not noise. Steady noise (a fan) never falls.
            if !heardSpeech, let opening = openingLevel, opening > minimumSpeechLevel, rms * speechToNoiseRatio < opening {
                heardSpeech = true; noiseFloor = rms; silence = seconds
            }
        }
        if heardSpeech, silence + 1e-9 >= trailingSilence { return .endOfSpeech }   // tolerate summed rounding
        if !heardSpeech, elapsed + 1e-9 >= noSpeechTimeout { return .noSpeech }
        return .keepListening
    }
}
