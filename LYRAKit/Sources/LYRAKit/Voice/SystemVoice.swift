import AVFoundation
import Foundation
import Speech

// Module 2: system adapters for voice. Text-to-speech uses AVSpeechSynthesizer; speech recognition uses the
// on-device SpeechAnalyzer/SpeechTranscriber. No audio is ever written to disk, no speech asset is ever
// downloaded by LYRA, and the microphone runs only between listen() and its end (push-to-talk).

/// Installed voices, as plain descriptors.
public enum SystemVoiceCatalog {
    public static func installed() -> [VoiceDescriptor] {
        AVSpeechSynthesisVoice.speechVoices().map { v in
            let q: VoiceDescriptor.Quality = switch v.quality {
            case .premium: .premium
            case .enhanced: .enhanced
            default: .standard
            }
            return VoiceDescriptor(identifier: v.identifier, name: v.name, language: v.language, quality: q,
                                   isFemale: v.gender == .female,
                                   isNovelty: v.voiceTraits.contains(.isNoveltyVoice),
                                   isPersonalVoice: v.voiceTraits.contains(.isPersonalVoice))
        }
    }
}

/// Speaks through AVSpeechSynthesizer. `stop()` interrupts immediately (barge-in).
@MainActor
public final class SystemSpeaker: SpeechOutput {
    private let synthesizer = AVSpeechSynthesizer()
    private let voiceIdentifier: String?
    private let proxy = SpeakerDelegate()
    private var pending: CheckedContinuation<SpeechEnd, Never>?

    public init(voiceIdentifier: String?) {
        self.voiceIdentifier = voiceIdentifier
        proxy.owner = self
        synthesizer.delegate = proxy
    }

    public func speak(_ text: String) async -> SpeechEnd {
        finish(.interrupted)                                  // never two utterances at once
        guard !Task.isCancelled else { return .interrupted }  // barge-in arrived before speech started
        let utterance = AVSpeechUtterance(string: text)
        if let voiceIdentifier { utterance.voice = AVSpeechSynthesisVoice(identifier: voiceIdentifier) }
        return await withTaskCancellationHandler {
            await withCheckedContinuation { c in
                pending = c
                synthesizer.speak(utterance)
            }
        } onCancel: {
            // Runs after the continuation above is registered (both on the main actor), so stop() finds it.
            Task { @MainActor [weak self] in await self?.stop() }
        }
    }

    public func stop() async {
        synthesizer.stopSpeaking(at: .immediate)
        finish(.interrupted)
    }

    fileprivate func finish(_ end: SpeechEnd) {
        pending?.resume(returning: end)
        pending = nil
    }
}

@MainActor
private final class SpeakerDelegate: NSObject, AVSpeechSynthesizerDelegate {
    weak var owner: SystemSpeaker?
    nonisolated func speechSynthesizer(_ s: AVSpeechSynthesizer, didFinish u: AVSpeechUtterance) {
        Task { @MainActor in self.owner?.finish(.finished) }
    }
    nonisolated func speechSynthesizer(_ s: AVSpeechSynthesizer, didCancel u: AVSpeechUtterance) {
        Task { @MainActor in self.owner?.finish(.interrupted) }
    }
}

/// One utterance of on-device speech recognition, only while the user holds the talk button.
public final class OnDeviceListener: SpeechInput, @unchecked Sendable {
    // `endInput` is the only mutable state; it is guarded by `lock`.
    private let lock = NSLock()
    private var endInput: (@Sendable () -> Void)?
    private let permissions: any PermissionReading

    public init(permissions: any PermissionReading) { self.permissions = permissions }

    public func stopListening() async { lock.withLock { endInput }?() }

    public func listen(maxDuration: Duration) async throws(ListenError) -> String {
        guard lock.withLock({ endInput == nil }) else { throw .busy }
        for kind in [PermissionKind.microphone, .speechRecognition] where await permissions.state(of: kind) != .granted {
            throw .permissionMissing
        }
        guard SpeechTranscriber.isAvailable,
              let locale = await SpeechTranscriber.supportedLocale(equivalentTo: Locale(identifier: "en-US")) else {
            throw .unsupportedLocale
        }
        let installed = await SpeechTranscriber.installedLocales
        guard installed.contains(where: { $0.identifier(.bcp47) == locale.identifier(.bcp47) }) else {
            throw .assetsNotInstalled                           // never downloaded automatically
        }
        let text: String
        do { text = try await transcribe(locale: locale, maxDuration: maxDuration) }
        catch let e as ListenError { throw e }
        catch { throw .failed(String(describing: type(of: error))) }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw .nothingHeard }
        return trimmed
    }

    private func transcribe(locale: Locale, maxDuration: Duration) async throws -> String {
        let transcriber = SpeechTranscriber(locale: locale, preset: .transcription)
        let analyzer = SpeechAnalyzer(modules: [transcriber])
        guard let target = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber]) else {
            throw ListenError.failed("no audio format")
        }
        let (stream, input) = AsyncStream<AnalyzerInput>.makeStream(bufferingPolicy: .bufferingNewest(64))

        #if os(iOS)
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playAndRecord, mode: .measurement, options: [.duckOthers, .defaultToSpeaker])
        try session.setActive(true, options: .notifyOthersOnDeactivation)
        defer { try? session.setActive(false, options: .notifyOthersOnDeactivation) }
        #endif

        let engine = AVAudioEngine()
        let node = engine.inputNode
        let source = node.outputFormat(forBus: 0)
        guard let converter = AVAudioConverter(from: source, to: target) else { throw ListenError.failed("no converter") }
        let tapState = TapState(converter: converter, target: target)
        node.installTap(onBus: 0, bufferSize: 4096, format: source) { buffer, _ in
            if let converted = tapState.convert(buffer) { input.yield(AnalyzerInput(buffer: converted)) }
        }
        lock.withLock { endInput = { input.finish() } }
        defer {
            engine.stop()
            node.removeTap(onBus: 0)
            input.finish()
            lock.withLock { endInput = nil }
        }

        engine.prepare()
        try engine.start()
        try await analyzer.start(inputSequence: stream)
        let collector = Task { () throws -> String in
            var text = ""
            for try await result in transcriber.results where result.isFinal { text += String(result.text.characters) }
            return text
        }
        let limit = Task { try? await Task.sleep(for: maxDuration); input.finish() }
        defer { limit.cancel() }
        try await withTaskCancellationHandler {
            try await analyzer.finalizeAndFinishThroughEndOfInput()
        } onCancel: {
            input.finish()
        }
        return try await collector.value
    }
}

/// Audio conversion state used only from the audio tap thread.
private final class TapState: @unchecked Sendable {
    let converter: AVAudioConverter
    let target: AVAudioFormat
    init(converter: AVAudioConverter, target: AVAudioFormat) { self.converter = converter; self.target = target }

    func convert(_ buffer: AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
        let ratio = target.sampleRate / buffer.format.sampleRate
        let capacity = AVAudioFrameCount((Double(buffer.frameLength) * ratio).rounded(.up)) + 1
        guard let out = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: capacity) else { return nil }
        var supplied = false
        var error: NSError?
        converter.convert(to: out, error: &error) { _, status in
            if supplied { status.pointee = .noDataNow; return nil }
            supplied = true
            status.pointee = .haveData
            return buffer
        }
        return error == nil && out.frameLength > 0 ? out : nil
    }
}

/// Renders speech to memory only (no playback, no file). Used by the Mac voice check.
@MainActor
public enum VoiceRender {
    public static func frames(of text: String, voiceIdentifier: String) async -> (frames: Int, sampleRate: Double) {
        let synthesizer = AVSpeechSynthesizer()
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = AVSpeechSynthesisVoice(identifier: voiceIdentifier)
        let total = Counter()
        let result = await withCheckedContinuation { c in
            synthesizer.write(utterance) { buffer in
                guard let pcm = buffer as? AVAudioPCMBuffer else { return }
                if pcm.frameLength == 0 { total.finish { c.resume(returning: ($0, pcm.format.sampleRate)) } }
                else { total.add(Int(pcm.frameLength), rate: pcm.format.sampleRate) }
            }
        }
        withExtendedLifetime(synthesizer) {}                     // kept alive until rendering ends
        return result
    }

    private final class Counter: @unchecked Sendable {
        private let lock = NSLock(); private var n = 0; private var done = false
        func add(_ k: Int, rate: Double) { lock.withLock { n += k } }
        func finish(_ body: (Int) -> Void) {
            let v: Int? = lock.withLock { if done { return nil }; done = true; return n }
            if let v { body(v) }
        }
    }
}
