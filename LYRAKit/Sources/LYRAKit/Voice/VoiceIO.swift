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
}

public enum ListenError: Error, Equatable, Sendable {
    case permissionMissing          // microphone or speech recognition not granted
    case assetsNotInstalled         // on-device speech model missing; LYRA never downloads it by itself
    case unsupportedLocale
    case nothingHeard
    case busy
    case failed(String)

    public var message: String {
        switch self {
        case .permissionMissing: "LYRA needs microphone and speech recognition access to hear you. You can type instead."
        case .assetsNotInstalled: "The on-device English speech model isn't installed yet. You can type instead."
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
