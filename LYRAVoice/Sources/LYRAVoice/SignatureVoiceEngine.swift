import Foundation
import MLX
import MLXAudioCore
import MLXAudioTTS

/// LYRA's one voice. The model and the private reference clip are installed into the app by
/// scripts/install-signature-voice.sh (never committed). Everything runs on the device: no network, no account.
public actor SignatureVoiceEngine {
    public static let shared = SignatureVoiceEngine()

    public enum Failure: Error, Sendable { case notInstalled, loadFailed(String), renderFailed(String) }

    /// Folder holding `model/` (Qwen3-TTS files), `reference.wav` and `reference.txt`.
    public struct Assets: Sendable {
        public let folder: URL
        public init(folder: URL) { self.folder = folder }
        var model: URL { folder.appendingPathComponent("model") }
        var referenceAudio: URL { folder.appendingPathComponent("reference.wav") }
        var referenceText: URL { folder.appendingPathComponent("reference.txt") }
        public var isComplete: Bool {
            let fm = FileManager.default
            return fm.fileExists(atPath: model.appendingPathComponent("config.json").path)
                && fm.fileExists(atPath: referenceAudio.path) && fm.fileExists(atPath: referenceText.path)
        }
    }

    private var model: SpeechGenerationModel?
    private var refAudio: MaterializedArray?
    private var refText = ""
    public private(set) var sampleRate = 24_000

    public init() {}

    public var isLoaded: Bool { model != nil }

    /// Loads the model and reference once (a few seconds); later calls return immediately.
    public func load(_ assets: Assets) async throws {
        if model != nil { return }
        guard assets.isComplete else { throw Failure.notInstalled }
        do {
            let m = try await TTS.loadModel(modelRepo: assets.model.path)
            let (_, audio) = try loadAudioArray(from: assets.referenceAudio, sampleRate: m.sampleRate)
            refText = try String(contentsOf: assets.referenceText, encoding: .utf8)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            refAudio = audio
            sampleRate = m.sampleRate
            model = m
        } catch { throw Failure.loadFailed(String(describing: error)) }
    }

    /// Streams audio for one piece of text: each chunk is mono Float PCM at `sampleRate`.
    /// Optional progress report (generated token count), for device measurements.
    public var onProgress: (@Sendable (String) -> Void)?
    public func setProgress(_ f: (@Sendable (String) -> Void)?) { onProgress = f }

    public func stream(_ text: String, chunkSeconds: Double = 0.48) -> AsyncThrowingStream<[Float], Error> {
        guard let model, let refAudio else {
            return AsyncThrowingStream { $0.finish(throwing: Failure.notInstalled) }
        }
        let refText = self.refText
        let progress = onProgress
        progress?("stream.begin")
        let events = model.generateStream(text: text, voice: nil, refAudio: refAudio, refText: refText,
                                          language: "English", generationParameters: model.defaultGenerationParameters,
                                          streamingInterval: chunkSeconds)
        return AsyncThrowingStream { c in
            let task = Task {
                do {
                    var tokens = 0
                    for try await e in events {
                        if Task.isCancelled { break }
                        switch e {
                        case .audio(let chunk): c.yield(chunk.asArray(Float.self))
                        case .token: tokens += 1; if tokens == 1 || tokens % 20 == 0 { progress?("token \(tokens)") }
                        case .info(let i): progress?("info \(i)")
                        default: break
                        }
                    }
                    c.finish()
                } catch { c.finish(throwing: Failure.renderFailed(String(describing: error))) }
            }
            c.onTermination = { _ in task.cancel() }
        }
    }

    /// The whole clip for one piece of text (briefings, notifications, calls).
    public func render(_ text: String) async throws -> [Float] {
        var all: [Float] = []
        for try await chunk in stream(text, chunkSeconds: 2.0) { all += chunk }
        return all
    }

    /// Frees the model (about 1–2 GB) when LYRA goes to the background or memory runs low.
    public func unload() { model = nil; refAudio = nil }
}
