import AVFoundation
import CoreML
import Foundation
import LYRAKit
import LYRAVoice

/// Nicole: Kokoro-82M (Apache 2.0) with the af_nicole voice, run on this device with Core ML (docs/VOICE.md).
/// The model files live in LYRA/Nicole.bundle (git-ignored, filled by scripts/install-nicole.sh); a build without
/// them uses Apple's voice. Pronunciation comes only from verified dictionaries, regular endings and the user's names:
/// if any word isn't covered, or anything fails, the whole reply uses Apple's voice. Never half and half.
actor NicoleEngine {
    static let shared = NicoleEngine()

    nonisolated static var folder: URL? { Bundle.main.url(forResource: "Nicole", withExtension: "bundle") }
    nonisolated static var isInstalled: Bool { folder.map { FileManager.default.fileExists(atPath: $0.appending(path: "kokoro_5s.mlmodelc").path) } ?? false }
    nonisolated static let enabledKey = "voice.nicole"
    nonisolated static let namesKey = "voice.nicole.names"
    nonisolated static var isEnabled: Bool { UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? true }

    private var model: MLModel?
    private var dictionary: PronunciationDictionary?
    private var vocab: [String: Int] = [:]
    private var style: [Float] = []
    private var preparing: Task<Void, Error>?
    private(set) var health = NeuralVoicePolicy.Health(installed: NicoleEngine.isInstalled)
    private(set) var lastNote: String?

    /// Loads the dictionaries and model, then renders one short phrase to measure speed on this device. The first
    /// render after install takes several seconds while Core ML prepares the model, so this runs ahead of time.
    func prepare() async throws {
        if model != nil { return }
        if let p = preparing { return try await p.value }
        guard let dir = Self.folder, Self.isInstalled else { throw NicoleError.notInstalled }
        let t = Task.detached(priority: .utility) { () throws -> Loaded in try Loaded(dir: dir) }
        let task = Task<Void, Error> {
            let l = try await t.value
            self.install(l)
            try await self.measure()
        }
        preparing = task
        do { try await task.value } catch { preparing = nil; health.recordFailure(now: Date()); throw error }
    }

    /// The stock Kokoro voice in use (af_nicole by default; af_heart, af_bella, af_sarah are candidates).
    nonisolated static let voiceKey = "voice.neural.name"
    nonisolated static var voiceName: String { UserDefaults.standard.string(forKey: voiceKey) ?? "af_nicole" }
    nonisolated static func availableVoices() -> [String] {
        ["af_nicole", "af_heart", "af_bella", "af_sarah"].filter { v in
            folder.map { FileManager.default.fileExists(atPath: $0.appending(path: "\(v).json").path) } ?? false
        }
    }

    /// Switches the voice without reloading the model: only the 256-number style changes.
    func useVoice(_ name: String) throws {
        guard let dir = Self.folder else { throw NicoleError.notInstalled }
        style = try Loaded.style(dir: dir, voice: name)
    }

    private func install(_ l: Loaded) {
        model = l.model; vocab = l.vocab; style = l.style
        var d = l.dictionary
        for (name, phonemes) in Self.customPhonemes(d) { d.add(custom: name, phonemes: phonemes) }
        dictionary = d
    }

    private func measure() async throws {
        let ph = "ɡˈʊd mˈɔɹnɪŋ."
        _ = try render(ph, speed: 1)                       // first call: Core ML prepares the model
        let start = ContinuousClock.now
        let audio = try render(ph, speed: 1)
        let secs = Double(audio.count) / 24_000
        let compute = (ContinuousClock.now - start) / .seconds(1)
        if secs > 0 { health.realTimeFactor = compute / secs }
    }

    /// Custom names: each is spelled with dictionary words ("Yash" sounds like "yah sh"), so its pronunciation is
    /// built only from verified entries. Names whose respelling has an unknown word are skipped.
    nonisolated static func customNames() -> [String: String] {
        UserDefaults.standard.dictionary(forKey: namesKey) as? [String: String] ?? [:]
    }
    nonisolated static func customPhonemes(_ d: PronunciationDictionary) -> [String: String] {
        var out: [String: String] = [:]
        for (name, soundsLike) in customNames() {
            let parts = soundsLike.split(separator: " ").map { Pronouncer.word(String($0), d) }
            if !parts.isEmpty, parts.allSatisfy({ $0 != nil }) {
                // Joined without spaces: one word, stress kept as in the parts.
                out[name] = parts.compactMap { $0 }.joined()
            }
        }
        return out
    }
    /// Re-reads custom names after the user edits them.
    func reloadNames() {
        guard var d = dictionary else { return }
        for (name, p) in Self.customPhonemes(d) { d.add(custom: name, phonemes: p) }
        dictionary = d
    }

    /// The phoneme pieces for a reply, or why Apple's voice must be used for all of it.
    func plan(_ text: String, use: NeuralVoicePolicy.Use) async -> Result<[String], NicoleError> {
        guard Self.isEnabled else { return .failure(.off) }
        let free: Int = {
            #if os(iOS)
            Int(os_proc_available_memory() / 1_048_576)
            #else
            4096
            #endif
        }()
        if case .apple(let why) = NeuralVoicePolicy.choose(use, health: health, energy: .current(), freeMemoryMB: free, now: Date()) {
            return .failure(.policy(why))
        }
        do { try await prepare() } catch { return .failure(.notInstalled) }
        guard let d = dictionary else { return .failure(.notInstalled) }
        switch Pronouncer.plan(text, d) {
        case .nicole(let pieces): return .success(pieces)
        case .apple(let unknown): return .failure(.unknownWords(unknown))
        }
    }

    /// One piece, retried once on failure. Nil after two failures (recorded for the voice policy).
    func renderPiece(_ p: String, speed: Double, style: DeliveryStyle = .professional) -> [Float]? {
        for attempt in 0..<2 {
            // Each clip comes with its own silent lead-in and tail (about 0.4 s each): trim them and put back a pause
            // that fits the punctuation, so phrases join like natural speech.
            if let a = try? render(p, speed: speed * style.speed), !a.isEmpty {
                return SpeechJoin.trim(a) + SpeechJoin.silence(SpeechJoin.pause(after: p, style: style))
            }
            if attempt == 1 { health.recordFailure(now: Date()); lastNote = "Nicole couldn't render part of a reply." }
        }
        return nil
    }

    /// Every piece rendered before anything plays, so a failure can still hand the whole reply to Apple's voice.
    func renderAll(_ pieces: [String], speed: Double, style: DeliveryStyle = .professional) -> [Float]? {
        var out: [Float] = []
        do {
            for p in pieces {
                out += SpeechJoin.trim(try render(p, speed: speed * style.speed))
                out += SpeechJoin.silence(SpeechJoin.pause(after: p, style: style))
            }
            return out
        } catch {
            health.recordFailure(now: Date())
            lastNote = "Nicole couldn't render a reply; Apple's voice was used."
            return nil
        }
    }

    /// One model call, 24 kHz mono. A full-length result may be cut off, so it is split and rendered again.
    private func render(_ phonemes: String, speed: Double) throws -> [Float] {
        guard let model else { throw NicoleError.notInstalled }
        let ids = phonemes.unicodeScalars.compactMap { vocab[String($0)] }
        guard !ids.isEmpty, ids.count <= 126 else { throw NicoleError.tooLong }
        func array(_ shape: [Int], _ t: MLMultiArrayDataType) throws -> MLMultiArray {
            try MLMultiArray(shape: shape.map { NSNumber(value: $0) }, dataType: t)
        }
        let input = try array([1, 128], .int32), mask = try array([1, 128], .int32)
        let seq = [0] + ids + [0]
        for i in 0..<128 { input[i] = NSNumber(value: i < seq.count ? seq[i] : 0); mask[i] = NSNumber(value: i < seq.count ? 1 : 0) }
        let ref = try array([1, 256], .float32)
        for i in 0..<256 { ref[i] = NSNumber(value: style[i]) }
        let sp = try array([1], .float32); sp[0] = NSNumber(value: min(max(speed, 0.8), 1.2))
        let phases = try array([1, 9], .float32)
        for i in 0..<9 { phases[i] = NSNumber(value: Float.random(in: 0..<(2 * .pi))) }
        let out = try model.prediction(from: MLDictionaryFeatureProvider(dictionary: [
            "input_ids": input, "attention_mask": mask, "ref_s": ref, "speed": sp, "random_phases": phases]))
        guard let audio = out.featureValue(for: "audio")?.multiArrayValue,
              let len = out.featureValue(for: "audio_length_samples")?.multiArrayValue else { throw NicoleError.badOutput }
        let n = min(len[0].intValue, KokoroLimits.maxSamples, audio.count)
        if KokoroLimits.isPossiblyTruncated(samples: n) {
            guard let (a, b) = KokoroLimits.halves(phonemes) else { throw NicoleError.tooLong }
            return try render(a, speed: speed) + render(b, speed: speed)
        }
        return (0..<n).map { audio[$0].floatValue }
    }

    /// Phone and LYRA calls: 16 kHz Int16 PCM, or nil for Apple's voice.
    func callPCM(_ text: String, speed: Double) async -> Data? {
        if SignatureVoice.isInstalled {                       // the same signature voice on calls
            guard await SignatureVoice.ready(), let audio = try? await SignatureVoiceEngine.shared.render(text) else { return nil }
            return Self.pcm16(Resample24to16.convert(audio))
        }
        guard case .success(let pieces) = await plan(text, use: .telephone), let audio = renderAll(pieces, speed: speed) else { return nil }
        return Self.pcm16(Resample24to16.convert(audio))
    }

    nonisolated static func pcm16(_ samples: [Float]) -> Data {
        var d = Data(capacity: samples.count * 2)
        for s in samples {
            var v = Int16(max(-1, min(1, s)) * 32_767).littleEndian
            withUnsafeBytes(of: &v) { d.append(contentsOf: $0) }
        }
        return d
    }

    #if DEBUG
    /// Device measurement only (launch argument -debugNicole YES): prepare, plan, render and speak one sentence,
    /// printing timings to the console. Not in release builds.
    static func debugMeasure(speaker: NicoleSpeaker) async {
        let t0 = ContinuousClock.now
        do { try await shared.prepare() } catch { print("NICOLE prepare failed: \(error)"); return }
        let prep = (ContinuousClock.now - t0) / .seconds(1)
        let rtf = await shared.health.realTimeFactor ?? -1
        let text = "Good morning. You have three meetings today, and it will be sunny this afternoon, with a high of 4 degrees."
        let t1 = ContinuousClock.now
        guard case .success(let pieces) = await shared.plan(text, use: .conversation) else { print("NICOLE plan fell back to Apple"); return }
        let audio = await shared.renderAll(pieces, speed: 1) ?? []
        let render = (ContinuousClock.now - t1) / .seconds(1)
        print(String(format: "NICOLE prepare %.2f s, measured RTF %.3f, %d pieces, %.2f s audio rendered in %.3f s",
                     prep, rtf, pieces.count, Double(audio.count) / 24_000, render))
        let t2 = ContinuousClock.now
        _ = await speaker.speak(text)
        print(String(format: "NICOLE spoke: nicole=%@ first audio %.3f s, total %.2f s note=%@", speaker.lastUsedNicole ? "yes" : "no",
                     (speaker.firstAudio ?? .zero) / .seconds(1), (ContinuousClock.now - t2) / .seconds(1), speaker.lastNote ?? "-"))
        // Interruption: start a long reply and stop it after 1 s.
        let long = String(repeating: "This is a longer answer with several sentences, so it takes a while to say. ", count: 4)
        let t3 = ContinuousClock.now
        let task = Task { await speaker.speak(long) }
        try? await Task.sleep(for: .seconds(1))
        await speaker.stop()
        let r = await task.value
        print(String(format: "NICOLE interrupt: result=%@ after %.2f s, first audio %.3f s", r == .interrupted ? "interrupted" : "\(r)",
                     (ContinuousClock.now - t3) / .seconds(1), (speaker.firstAudio ?? .zero) / .seconds(1)))
    }
    #endif

    private struct Loaded: @unchecked Sendable {
        let model: MLModel, dictionary: PronunciationDictionary, vocab: [String: Int], style: [Float]
        init(dir: URL) throws {
            func json(_ f: String) throws -> Any { try JSONSerialization.jsonObject(with: Data(contentsOf: dir.appending(path: f))) }
            guard let v = (try json("vocab_index.json") as? [String: Any])?["vocab"] as? [String: Int],
                  let gold = try json("us_gold.json") as? [String: Any], let silver = try json("us_silver.json") as? [String: Any] else { throw NicoleError.badOutput }
            // Never the GPU: on iPhone 18 Pro (iOS 27.2.1) the GPU compiler aborts the process on this model
            // ("axes in perm tensor must be unique", a failed assertion that can't be caught). CPU + Neural Engine only.
            // CPU only: Apple's on-device language model runs on the Neural Engine, and sharing it made Nicole wait
            // for the whole reply to be written (measured on the iPhone: first audio only after the reply ended).
            // On the CPU she renders while the model is still writing.
            let cfg = MLModelConfiguration(); cfg.computeUnits = .cpuOnly
            model = try MLModel(contentsOf: dir.appending(path: "kokoro_5s.mlmodelc"), configuration: cfg)
            dictionary = PronunciationDictionary(gold: gold, silver: silver)
            vocab = v; style = try Self.style(dir: dir, voice: NicoleEngine.voiceName)
        }

        static func style(dir: URL, voice: String) throws -> [Float] {
            let file = dir.appending(path: "\(voice).json")
            guard let obj = try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any],
                  let e = obj["embedding"] as? [Double], e.count == 256 else { throw NicoleError.badOutput }
            return e.map(Float.init)
        }
    }
}

enum NicoleError: Error, Equatable {
    case notInstalled, off, tooLong, badOutput
    case policy(String)
    case unknownWords([String])

    var note: String {
        switch self {
        case .notInstalled: "Nicole isn't installed in this build."
        case .off: "Nicole is turned off."
        case .tooLong, .badOutput: "Nicole couldn't render this."
        case .policy(let why): why
        case .unknownWords(let w): "Nicole doesn't know how to say " + w.prefix(3).map { "\u{201C}\($0)\u{201D}" }.joined(separator: ", ") + ". Add it under Names."
        }
    }
}

/// Speaks a reply with Nicole when every word is covered and the device allows it, otherwise with Apple's voice.
final class NicoleSpeaker: SpeechOutput, @unchecked Sendable {
    let apple: SystemSpeaker
    let use: NeuralVoicePolicy.Use
    private let speed: Double
    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private let pitch = AVAudioUnitTimePitch()
    /// Delivery for the next reply: speed and pauses at rendering, loudness and a small pitch offset at playback.
    nonisolated(unsafe) var style: DeliveryStyle = .professional
    private let lock = NSLock()
    private var stopped = false
    private var finish: CheckedContinuation<SpeechEnd, Never>?
    /// What the last reply used, for the preview and System Health.
    private(set) var lastUsedNicole = false
    private(set) var lastNote: String?

    @MainActor var onWord: (@MainActor () -> Void)? { didSet { apple.onWord = onWord } }

    init(apple: SystemSpeaker, use: NeuralVoicePolicy.Use, speed: Double) {
        self.apple = apple; self.use = use; self.speed = speed
        engine.attach(player)
        engine.attach(pitch)
        engine.connect(player, to: pitch, format: Self.format)
        engine.connect(pitch, to: engine.mainMixerNode, format: Self.format)
    }

    static let format = AVAudioFormat(standardFormatWithSampleRate: 24_000, channels: 1)!

    /// Plans the whole reply first (any word Nicole can't say → Apple's voice for all of it), renders the first piece,
    /// starts playing, and renders the rest while she speaks, so long replies start as quickly as short ones.
    /// A piece that fails is retried once; if it fails again Nicole stops there (recorded in System Health) rather
    /// than switching voices mid-reply.
    func speak(_ text: String) async -> SpeechEnd {
        if SignatureVoice.isInstalled {
            let parts = SpeechPhrasing.sentences(text)
            return await speakSignature(AsyncStream { c in for p in (parts.isEmpty ? [text] : parts) { c.yield(p) }; c.finish() })
        }
        let style = self.style
        await MainActor.run { apple.style = style }
        lock.withLock { stopped = false; pending = 0; allScheduled = false }
        let t0 = ContinuousClock.now
        let pieces: [String]
        switch await NicoleEngine.shared.plan(text, use: use) {
        case .success(let p) where !p.isEmpty: pieces = p
        case .success: return .finished
        case .failure(let e):
            lastUsedNicole = false; lastNote = e.note
            VoiceTrace.note("speak.nicole.fallback", e.note)
            return await apple.speak(text)
        }
        pitch.pitch = style.pitchCents
        player.volume = min(style.gain, 1)
        VoiceTrace.note("speak.style", style.rawValue)
        guard let first = await NicoleEngine.shared.renderPiece(pieces[0], speed: speed, style: style) else {
            lastUsedNicole = false; lastNote = "Nicole couldn't render this reply."
            VoiceTrace.note("speak.nicole.renderFailed")
            return await apple.speak(text)                      // nothing has played yet: whole reply in Apple's voice
        }
        if lock.withLock({ stopped }) { return .interrupted }
        guard VoiceAudioSession.forSpeaking() else { return .interrupted }
        do { if !engine.isRunning { try engine.start() } } catch {
            lastUsedNicole = false; lastNote = "Audio output wasn't available."
            VoiceTrace.note("speak.nicole.engineError", String(describing: error))
            return await apple.speak(text)
        }
        VoiceTrace.note("speak.nicole", "\(pieces.count) pieces, first audio after \(t0.duration(to: .now))")
        lastUsedNicole = true; lastNote = nil
        Task { @MainActor in self.onWord?() }
        return await withCheckedContinuation { c in
            player.stop()                 // restart the player's clock at this reply's first sample (before `finish` is set)
            lock.withLock { pending = 0; finish = c; envelope = [] }
            schedule(first)
            player.play()
            firstAudio = ContinuousClock.now - t0
            Task.detached { [self] in
                for p in pieces.dropFirst() {
                    if lock.withLock({ stopped }) { break }
                    guard let a = await NicoleEngine.shared.renderPiece(p, speed: speed, style: style) else {
                        lastNote = "Nicole stopped early: part of the reply couldn't be rendered."
                        break
                    }
                    schedule(a)
                }
                let done = lock.withLock { allScheduled = true; return pending == 0 }
                if done { end(.finished) }
            }
        }
    }

    private var pending = 0, allScheduled = false

    /// Streaming: each checked piece of the reply is planned, rendered and queued as it arrives, so Nicole starts
    /// talking before the reply is fully written. A piece Nicole can't pronounce is said in Apple's voice once the
    /// audio before it has played (streaming makes an occasional mix unavoidable; it is recorded in the trace).
    func speak(pieces: AsyncStream<String>) async -> SpeechEnd {
        if SignatureVoice.isInstalled { return await speakSignature(pieces) }
        if !NicoleEngine.isEnabled {                          // an Apple voice (e.g. Ava Premium) is the chosen voice
            await MainActor.run { apple.style = style }
            return await apple.speak(pieces: pieces)
        }
        lock.withLock { stopped = false; pending = 0; allScheduled = false }
        let t0 = ContinuousClock.now
        let style = self.style
        pitch.pitch = style.pitchCents
        player.volume = min(style.gain, 1)
        guard VoiceAudioSession.forSpeaking() else { return .interrupted }
        do { if !engine.isRunning { try engine.start() } } catch {
            VoiceTrace.note("speak.nicole.engineError", String(describing: error))
            var all: [String] = []
            for await p in pieces { all.append(p) }
            return await apple.speak(all.joined(separator: " "))
        }
        VoiceTrace.note("speak.stream.start", style.rawValue)
        lastUsedNicole = true; lastNote = nil
        return await withCheckedContinuation { c in
            player.stop()
            lock.withLock { pending = 0; finish = c; envelope = [] }
            firstAudio = nil
            Task.detached { [self] in
                var started = false, count = 0
                for await text in pieces {
                    if lock.withLock({ stopped }) { break }
                    count += 1
                    switch await NicoleEngine.shared.plan(text, use: use) {
                    case .success(let parts):
                        for part in parts {
                            if lock.withLock({ stopped }) { break }
                            guard let a = await NicoleEngine.shared.renderPiece(part, speed: speed, style: style) else { continue }
                            schedule(a)
                            if !started {
                                started = true; player.play(); firstAudio = ContinuousClock.now - t0
                                VoiceTrace.note("speak.stream.firstAudio", "\(t0.duration(to: .now))")
                                Task { @MainActor in self.onWord?() }
                            }
                        }
                    case .failure(let e):
                        VoiceTrace.note("speak.stream.applePiece", e.note)
                        while lock.withLock({ pending > 0 && !stopped }) { try? await Task.sleep(for: .milliseconds(40)) }
                        if lock.withLock({ stopped }) { break }
                        _ = await apple.speak(text)
                    }
                }
                VoiceTrace.note("speak.stream.end", "\(count) pieces")
                let done = lock.withLock { allScheduled = true; return pending == 0 }
                if done { end(lock.withLock { stopped } ? .interrupted : .finished) }
            }
        }
    }

    /// The signature voice: each piece is rendered as a stream of short chunks and queued as they arrive, so she
    /// starts talking after the first half-second of audio is ready. Her pitch is never shifted (her identity stays
    /// the same in every mood); the mood changes the wording, her loudness a little, and the pauses between pieces.
    private func speakSignature(_ pieces: AsyncStream<String>) async -> SpeechEnd {
        lock.withLock { stopped = false; pending = 0; allScheduled = false }
        let t0 = ContinuousClock.now
        let style = self.style
        guard await SignatureVoice.ready() else {
            lastUsedNicole = false; lastNote = "LYRA's voice couldn't load; the reply is shown as text."
            for await _ in pieces {}
            return .finished
        }
        pitch.pitch = 0
        player.volume = min(0.92 * style.gain, 1)
        guard VoiceAudioSession.forSpeaking() else { return .interrupted }
        do { if !engine.isRunning { try engine.start() } } catch {
            VoiceTrace.note("speak.signature.engineError", String(describing: error))
            for await _ in pieces {}
            return .interrupted
        }
        VoiceTrace.note("speak.signature.start", style.rawValue)
        lastUsedNicole = true; lastNote = nil
        return await withCheckedContinuation { c in
            player.stop()
            lock.withLock { pending = 0; finish = c; envelope = [] }
            firstAudio = nil
            Task.detached { [self] in
                var started = false, count = 0
                for await text in pieces {
                    if lock.withLock({ stopped }) { break }
                    count += 1
                    do {
                        for try await chunk in await SignatureVoiceEngine.shared.stream(text) {
                            if lock.withLock({ stopped }) { break }
                            schedule(chunk)
                            if !started {
                                started = true; player.play(); firstAudio = ContinuousClock.now - t0
                                VoiceTrace.note("speak.signature.firstAudio", "\(t0.duration(to: .now))")
                                Task { @MainActor in self.onWord?() }
                            }
                        }
                        let gap = Int(SpeechJoin.pause(after: text, style: style) * 24_000)
                        if gap > 0, !lock.withLock({ stopped }) { schedule([Float](repeating: 0, count: gap)) }
                    } catch {
                        lastNote = "Part of the reply couldn't be spoken."
                        VoiceTrace.note("speak.signature.renderFailed", String(describing: error))
                    }
                }
                VoiceTrace.note("speak.signature.end", "\(count) pieces in \(t0.duration(to: .now))")
                let done = lock.withLock { allScheduled = true; return pending == 0 }
                if done { end(lock.withLock { stopped } ? .interrupted : .finished) }
            }
        }
    }

    // Loudness of the reply as it is heard: one RMS value per 20 ms of audio, appended as each piece is
    // scheduled, read back at the player's current sample position. Drives the waveform only; costs one pass
    // over samples that were already rendered.
    private static let window = 480                                 // 20 ms at 24 kHz
    private var envelope: [Float] = []

    /// How loud Nicole is at this moment, 0…1; nil when she isn't the one speaking (Apple's voice, or silence).
    func playbackLevel() -> Float? {
        guard lastUsedNicole, player.isPlaying, let node = player.lastRenderTime, node.isSampleTimeValid,
              let t = player.playerTime(forNodeTime: node), t.sampleTime >= 0 else { return nil }
        let i = Int(t.sampleTime) / Self.window
        return lock.withLock { i < envelope.count ? envelope[i] : 0 }
    }

    static func envelope(of samples: [Float], window: Int = window) -> [Float] {
        stride(from: 0, to: samples.count, by: window).map { start in
            let end = min(start + window, samples.count)
            var sum: Float = 0
            for i in start..<end { sum += samples[i] * samples[i] }
            return min(1, (sum / Float(end - start)).squareRoot() * 4)      // speech RMS sits near 0.05–0.25
        }
    }
    /// Time from speak() to the first sound, for measurements.
    private(set) var firstAudio: Duration?
    var firstAudioText: String { firstAudio.map { "\($0)" } ?? "none" }

    private func schedule(_ samples: [Float]) {
        let pad = samples                                             // pauses already added by renderPiece
        let env = Self.envelope(of: pad)
        lock.withLock { envelope += env }
        guard let buf = AVAudioPCMBuffer(pcmFormat: Self.format, frameCapacity: AVAudioFrameCount(pad.count)) else { return }
        buf.frameLength = AVAudioFrameCount(pad.count)
        pad.withUnsafeBufferPointer { buf.floatChannelData![0].update(from: $0.baseAddress!, count: pad.count) }
        lock.withLock { pending += 1 }
        player.scheduleBuffer(buf, completionCallbackType: .dataPlayedBack) { [weak self] _ in
            guard let self else { return }
            let done = self.lock.withLock { self.pending -= 1; return self.pending == 0 && self.allScheduled }
            if done { self.end(.finished) }
        }
    }

    private func end(_ e: SpeechEnd) {
        let c: CheckedContinuation<SpeechEnd, Never>? = lock.withLock { let c = finish; finish = nil; return c }
        c?.resume(returning: e)
    }

    func stop() async {
        lock.withLock { stopped = true }
        end(.interrupted)          // first: stopping the player fires buffer callbacks that would report "finished"
        player.stop()
        await apple.stop()
    }
}
