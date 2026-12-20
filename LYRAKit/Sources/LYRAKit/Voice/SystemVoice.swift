import Accelerate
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
    private let rate: Float
    private let sentencePause: Double
    fileprivate var lastUtterance: AVSpeechUtterance?
    /// Delivery for the next reply: speed, pitch, loudness and pauses (see DeliveryStyle).
    public var style: DeliveryStyle = .warm
    // Streaming: utterances still queued, and whether the reply's last piece has arrived.
    fileprivate var queued = 0
    fileprivate var streamEnded = true
    /// Called on the main actor as each word starts, so the UI can move with the real speech.
    public var onWord: (@MainActor () -> Void)?

    /// `rateScale` multiplies Apple's default speaking rate (1 = default); it is clamped to 0.75…1.25.
    /// With `sentencePause` above zero, text is spoken one sentence at a time with that pause after each.
    public init(voiceIdentifier: String?, rateScale: Double = 1, sentencePause: Double = 0) {
        self.voiceIdentifier = voiceIdentifier
        self.sentencePause = min(max(sentencePause, 0), 1)
        let r = AVSpeechUtteranceDefaultSpeechRate * Float(min(max(rateScale, 0.75), 1.25))
        rate = min(max(r, AVSpeechUtteranceMinimumSpeechRate), AVSpeechUtteranceMaximumSpeechRate)
        proxy.owner = self
        synthesizer.delegate = proxy
    }

    public func speak(_ text: String) async -> SpeechEnd {
        finish(.interrupted)                                  // never two utterances at once
        guard !Task.isCancelled else { return .interrupted }  // barge-in arrived before speech started
        guard VoiceAudioSession.forSpeaking() else { return .interrupted }
        VoiceTrace.note("speak.apple", "\(text.count) characters, \(style.rawValue)")
        let parts = SpeechPhrasing.sentences(text)
        let utterances = (parts.isEmpty ? [text] : parts).map(utterance)
        return await withTaskCancellationHandler {
            await withCheckedContinuation { c in
                pending = c
                lastUtterance = utterances.last
                for u in utterances { synthesizer.speak(u) }
            }
        } onCancel: {
            // Runs after the continuation above is registered (both on the main actor), so stop() finds it.
            Task { @MainActor [weak self] in await self?.stop() }
        }
    }

    /// One sentence with the current style: speed, a small pitch change, loudness, and a pause that fits how it ends.
    private func utterance(_ part: String) -> AVSpeechUtterance {
        let u = AVSpeechUtterance(string: part)
        u.rate = min(max(rate * Float(style.speed), AVSpeechUtteranceMinimumSpeechRate), AVSpeechUtteranceMaximumSpeechRate)
        u.pitchMultiplier = Float(pow(2, Double(style.pitchCents) / 1200))
        u.volume = min(style.gain, 1)
        u.postUtteranceDelay = max(sentencePause, SpeechJoin.pause(after: part, style: style))
        if let voice = voiceIdentifier.flatMap({ AVSpeechSynthesisVoice(identifier: $0) }) { u.voice = voice }
        return u
    }

    /// Streaming: each piece is queued as it arrives, so speech starts before the reply is complete.
    public func speak(pieces: AsyncStream<String>) async -> SpeechEnd {
        finish(.interrupted)
        guard VoiceAudioSession.forSpeaking() else { return .interrupted }
        VoiceTrace.note("speak.apple.stream", style.rawValue)
        queued = 0; streamEnded = false
        return await withTaskCancellationHandler {
            await withCheckedContinuation { c in
                pending = c
                Task { @MainActor in
                    for await piece in pieces {
                        guard pending != nil else { break }
                        for part in SpeechPhrasing.sentences(piece).ifEmpty([piece]) {
                            queued += 1
                            synthesizer.speak(utterance(part))
                        }
                    }
                    streamEnded = true
                    if queued == 0 { finish(.finished) }
                }
            }
        } onCancel: {
            Task { @MainActor [weak self] in await self?.stop() }
        }
    }

    fileprivate func utteranceFinished(_ u: AVSpeechUtterance) {
        if !streamEnded || queued > 0 {                    // streaming mode
            queued = max(0, queued - 1)
            if streamEnded, queued == 0 { finish(.finished) }
            return
        }
        guard let last = lastUtterance, last === u else { return }
        finish(.finished)
    }

    public func setStyle(_ style: DeliveryStyle) async { self.style = style }

    public func stop() async {
        synthesizer.stopSpeaking(at: .immediate)
        queued = 0; streamEnded = true
        finish(.interrupted)
    }

    fileprivate func finish(_ end: SpeechEnd) {
        pending?.resume(returning: end)
        pending = nil
        lastUtterance = nil
    }
}

@MainActor
private final class SpeakerDelegate: NSObject, AVSpeechSynthesizerDelegate {
    weak var owner: SystemSpeaker?
    nonisolated func speechSynthesizer(_ s: AVSpeechSynthesizer, didFinish u: AVSpeechUtterance) {
        nonisolated(unsafe) let utterance = u
        Task { @MainActor in self.owner?.utteranceFinished(utterance) }
    }
    nonisolated func speechSynthesizer(_ s: AVSpeechSynthesizer, willSpeakRangeOfSpeechString r: NSRange, utterance u: AVSpeechUtterance) {
        Task { @MainActor in self.owner?.onWord?() }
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

    private let endpointer: SilenceEndpointer?
    private let onLevel: (@Sendable (Float) -> Void)?

    /// With an `endpointer`, listening also ends by itself when the user stops talking (or never starts).
    /// `onLevel` receives the microphone loudness (0…1, about 10 times a second) for a level display.
    public init(permissions: any PermissionReading, endpointer: SilenceEndpointer? = nil,
                onLevel: (@Sendable (Float) -> Void)? = nil) {
        self.permissions = permissions; self.endpointer = endpointer; self.onLevel = onLevel
    }

    public func stopListening() async {
        guard let end = lock.withLock({ endInput }) else { return }
        VoiceTrace.note("listen.stopped", "ended by the app (tap, screen closed or background)")
        end()
    }

    public func listen(maxDuration: Duration) async throws(ListenError) -> String {
        guard lock.withLock({ endInput == nil }) else { throw .busy }
        for kind in [PermissionKind.microphone, .speechRecognition] where await permissions.state(of: kind) != .granted {
            throw .permissionMissing
        }
        guard SpeechTranscriber.isAvailable,
              let locale = await SpeechTranscriber.supportedLocale(equivalentTo: Locale(identifier: "en-US")) else {
            throw .unsupportedLocale
        }
        // The model this transcriber needs, not just the locale (seen on an iPhone: en-US listed as installed while
        // the transcription asset itself was only "supported"). Downloaded only on request, by SpeechModel.install().
        guard await SpeechModel.isInstalled(locale: locale) else { throw .assetsNotInstalled }
        let text: String
        do { text = try await transcribe(locale: locale, maxDuration: maxDuration) }
        catch let e as ListenError { VoiceTrace.note("listen.error", "\(e)"); throw e }
        catch { VoiceTrace.note("listen.error", String(describing: error)); throw .failed(String(describing: type(of: error))) }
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

        do { try VoiceAudioSession.forListening() } catch {
            VoiceTrace.note("listen.session.error", String(describing: error)); throw ListenError.failed("audio session")
        }
        VoiceTrace.note("listen.start", "locale=\(locale.identifier)")

        let engine = AVAudioEngine()
        let node = engine.inputNode
        #if os(iOS)
        // Apple's voice processing: echo cancellation (Nicole's voice isn't heard as the user), automatic gain for
        // quiet or distant speech, and noise suppression. Read the format after enabling: it can change.
        do { try node.setVoiceProcessingEnabled(true) } catch { VoiceTrace.note("listen.voiceProcessing.off", String(describing: error)) }
        #endif
        let source = node.outputFormat(forBus: 0)
        VoiceTrace.note("listen.input", "\(Int(source.sampleRate)) Hz, \(source.channelCount) ch")
        guard source.sampleRate > 0, source.channelCount > 0 else { throw ListenError.failed("no microphone input") }
        guard let converter = AVAudioConverter(from: source, to: target) else { throw ListenError.failed("no converter") }
        let tapState = TapState(converter: converter, target: target, endpointer: endpointer)
        let onLevel = self.onLevel
        node.installTap(onBus: 0, bufferSize: 4096, format: source) { buffer, _ in
            guard !tapState.ended else { return }
            if let converted = tapState.convert(buffer) { input.yield(AnalyzerInput(buffer: converted)) }
            let rms = TapState.rms(buffer)
            onLevel?(min(rms * 8, 1))
            if tapState.endpoint(rms: rms, seconds: Double(buffer.frameLength) / buffer.format.sampleRate) {
                input.finish()                                  // the user stopped talking
            }
        }
        lock.withLock { endInput = { input.finish() } }
        defer {
            engine.stop()
            node.removeTap(onBus: 0)
            input.finish()
            lock.withLock { endInput = nil }
        }

        engine.prepare()
        do { try engine.start() } catch { VoiceTrace.note("listen.engine.error", String(describing: error)); throw error }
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
        let heard = try await collector.value
        VoiceTrace.note("listen.done", "\(heard.count) characters, peak level \(String(format: "%.2f", tapState.peak))")
        return heard
    }
}

/// Apple's on-device English speech model for SpeechTranscriber. Installed through AssetInventory (Apple's supported
/// mechanism: a free download from Apple, stored and shared by the system); after that, listening works offline.
public enum SpeechModel {
    public static func locale() async -> Locale? {
        await SpeechTranscriber.supportedLocale(equivalentTo: Locale(identifier: "en-US"))
    }
    public static func isInstalled(locale: Locale? = nil) async -> Bool {
        var resolved = locale
        if resolved == nil { resolved = await self.locale() }
        guard let l = resolved else { return false }
        return await AssetInventory.status(forModules: [SpeechTranscriber(locale: l, preset: .transcription)]) == .installed
    }
    /// Downloads and installs the model if it isn't already. Throws if the device can't get it (offline, unsupported).
    public static func install(progress: (@Sendable (Double) -> Void)? = nil) async throws {
        guard let l = await locale() else { throw ListenError.unsupportedLocale }
        guard let request = try await AssetInventory.assetInstallationRequest(supporting: [SpeechTranscriber(locale: l, preset: .transcription)]) else {
            return                                               // nothing to download: already installed
        }
        let watcher = Task {
            while !Task.isCancelled {
                progress?(request.progress.fractionCompleted)
                try? await Task.sleep(for: .milliseconds(400))
            }
        }
        defer { watcher.cancel() }
        try await request.downloadAndInstall()
        progress?(1)
    }
}

/// Audio conversion state used only from the audio tap thread.
private final class TapState: @unchecked Sendable {
    let converter: AVAudioConverter
    let target: AVAudioFormat
    private var endpointer: SilenceEndpointer?
    private(set) var ended = false
    private(set) var peak: Float = 0
    init(converter: AVAudioConverter, target: AVAudioFormat, endpointer: SilenceEndpointer?) {
        self.converter = converter; self.target = target; self.endpointer = endpointer
    }

    /// True once the endpointer decides the turn is over.
    func endpoint(rms: Float, seconds: Double) -> Bool {
        peak = max(peak, rms)
        guard var e = endpointer else { return false }
        let d = e.feed(rms: rms, seconds: seconds)
        endpointer = e
        if d != .keepListening { ended = true; VoiceTrace.note("listen.endpoint", "\(d), peak \(String(format: "%.3f", peak))") }
        return ended
    }

    static func rms(_ buffer: AVAudioPCMBuffer) -> Float {
        guard let data = buffer.floatChannelData, buffer.frameLength > 0 else { return 0 }
        var r: Float = 0
        vDSP_rmsqv(data[0], 1, &r, vDSP_Length(buffer.frameLength))
        return r
    }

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

private extension Array {
    func ifEmpty(_ fallback: [Element]) -> [Element] { isEmpty ? fallback : self }
}
