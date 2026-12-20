#if os(macOS)
import AVFoundation
import Foundation
import LYRAKit
import Network
import Observation
import Speech

// LYRA on the Mac as a call endpoint. The iPhone calls it over the local network; the Mac hears the caller with
// on-device speech recognition, answers through the same DialogueSession and security pipeline as the app, and
// speaks back with the Mac's own voice, streamed as audio. Listens only while the user has turned it on and the
// LYRA app is open. One call at a time.

/// Speech recognition fed by the caller's audio from the network instead of a microphone.
final class NetworkSpeechInput: SpeechInput, @unchecked Sendable {
    private let lock = NSLock()
    private var feed: ((Data) -> Void)?          // set while a turn is listening
    private var endTurn: (() -> Void)?
    /// Set while LYRA is speaking; loud caller audio then counts as a barge-in.
    var onBargeIn: (() -> Void)?
    private var loudFrames = 0
    private var closed = false
    var lyraSpeaking = false

    /// The call ended: stop the current turn and refuse new ones. Turn ending is driven by incoming audio, so
    /// without this a turn started just after a hang-up would wait for its time limit with no audio arriving.
    func close() {
        let end = lock.withLock { closed = true; return endTurn }
        end?()
    }

    /// Called for every audio frame that arrives from the caller.
    func deliver(_ pcm: Data) {
        let (f, speaking, barge) = lock.withLock { (feed, lyraSpeaking, onBargeIn) }
        if speaking {
            // About 0.3 s of clear speech while LYRA talks interrupts her. The iPhone cancels its own echo, so
            // LYRA's voice doesn't come back loud enough to trigger this.
            let loud = CallPCM.rms(pcm) > 0.06
            let n = lock.withLock { loudFrames = loud ? loudFrames + 1 : 0; return loudFrames }
            if n == 15 { barge?() }
            return
        }
        f?(pcm)
    }

    func stopListening() async { lock.withLock { endTurn }?() }

    func listen(maxDuration: Duration) async throws(ListenError) -> String {
        guard !lock.withLock({ closed }) else { throw .nothingHeard }
        guard lock.withLock({ feed == nil }) else { throw .busy }
        guard SpeechTranscriber.isAvailable,
              let locale = await SpeechTranscriber.supportedLocale(equivalentTo: Locale(identifier: "en-US")) else { throw .unsupportedLocale }
        guard await SpeechTranscriber.installedLocales.contains(where: { $0.identifier(.bcp47) == locale.identifier(.bcp47) }) else {
            throw .assetsNotInstalled
        }
        do {
            let text = try await transcribe(locale: locale, maxDuration: maxDuration).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { throw ListenError.nothingHeard }
            return text
        } catch let e as ListenError { throw e } catch { throw .failed(String(describing: type(of: error))) }
    }

    private func transcribe(locale: Locale, maxDuration: Duration) async throws -> String {
        let transcriber = SpeechTranscriber(locale: locale, preset: .transcription)
        let analyzer = SpeechAnalyzer(modules: [transcriber])
        guard let target = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber]),
              let resampler = CallResampler(from: CallPCM.format, to: target) else { throw ListenError.failed("format") }
        let (stream, input) = AsyncStream<AnalyzerInput>.makeStream(bufferingPolicy: .bufferingNewest(256))
        var endpointer = SilenceEndpointer()
        var turnOver = false
        let endpointLock = NSLock()
        lock.withLock {
            feed = { pcm in
                if let b = CallPCM.buffer(pcm), let c = resampler.convert(b) { input.yield(AnalyzerInput(buffer: c)) }
                let (d, first) = endpointLock.withLock {
                    let d = endpointer.feed(rms: CallPCM.rms(pcm), seconds: Double(pcm.count / 2) / CallAudioFormat.sampleRate)
                    defer { if d != .keepListening { turnOver = true } }
                    return (d, !turnOver)
                }
                if d != .keepListening, first { CallLog.log.info("endpoint end of speech detected"); input.finish() }
            }
            endTurn = { input.finish() }
        }
        defer { lock.withLock { feed = nil; endTurn = nil }; input.finish() }
        try await analyzer.start(inputSequence: stream)
        // Final results are collected as they arrive. If the caller sent no audio at all (hung up at once), the
        // results stream may never end, so after the input has finished it gets at most two seconds.
        let heard = HeardText()
        let collector = Task {
            for try await r in transcriber.results where r.isFinal { heard.append(String(r.text.characters)) }
        }
        let limit = Task { try? await Task.sleep(for: maxDuration); input.finish() }
        defer { limit.cancel() }
        try await withTaskCancellationHandler { try await analyzer.finalizeAndFinishThroughEndOfInput() } onCancel: { input.finish() }
        CallLog.log.info("endpoint turn input finished")
        let grace = Task { try? await Task.sleep(for: .seconds(2)); collector.cancel() }
        _ = await collector.result
        grace.cancel()
        return heard.text
    }
}

/// Final recognition results of one turn, appended from the results task.
private final class HeardText: @unchecked Sendable {
    private let lock = NSLock()
    private var value = ""
    func append(_ s: String) { lock.withLock { value += s } }
    var text: String { lock.withLock { value } }
}

/// Speech synthesis streamed to the caller in real time, 20 ms per frame, with captions. `stop()` cuts it at once.
final class NetworkSpeechOutput: SpeechOutput, @unchecked Sendable {
    private let send: @Sendable (CallFrame) -> Void       // the call link, or the telephone line's audio
    private let voiceIdentifier: String?
    private let rateScale: Double
    private let lock = NSLock()
    private var stopped = false
    private var sequence: UInt32 = 0
    weak var input: NetworkSpeechInput?

    init(send: @escaping @Sendable (CallFrame) -> Void, voiceIdentifier: String?, rateScale: Double) {
        self.send = send; self.voiceIdentifier = voiceIdentifier; self.rateScale = rateScale
    }

    func stop() async { lock.withLock { stopped = true } }

    func speak(_ text: String) async -> SpeechEnd {
        lock.withLock { stopped = false }
        guard !Task.isCancelled else { return .interrupted }
        let renderStart = ContinuousClock.now
        // Nicole when she can say all of it and is fast enough for a call; otherwise Apple's voice for all of it.
        let pcm: Data
        if let n = await NicoleEngine.shared.callPCM(text, speed: rateScale) { pcm = n }
        else if SignatureVoice.isInstalled { return .finished }          // no other voice is substituted on calls
        else { pcm = await Self.render(text, voice: voiceIdentifier, rateScale: rateScale) }
        let renderTime = ContinuousClock.now - renderStart
        CallLog.log.info("endpoint rendered \(pcm.count / 32, privacy: .public) ms of speech in \(renderTime.components.attoseconds / 1_000_000_000_000_000 + renderTime.components.seconds * 1000, privacy: .public) ms")
        input?.lyraSpeaking = true
        defer { input?.lyraSpeaking = false; send(.control(.speakingEnded)) }
        send(.control(.speakingStarted))
        send(.caption(text))
        let clock = ContinuousClock(), start = clock.now
        var offset = 0, n = 0
        while offset < pcm.count {
            if Task.isCancelled || lock.withLock({ stopped }) { return .interrupted }
            let end = min(offset + CallAudioFormat.bytesPerFrame, pcm.count)
            let seq = lock.withLock { sequence &+= 1; return sequence }
            send(.audio(sequence: seq, pcm: pcm.subdata(in: offset..<end)))
            offset = end; n += 1
            if offset >= pcm.count { CallLog.log.info("endpoint sent \(n, privacy: .public) audio frames") }
            // Real-time pacing against the clock (no drift); stays one frame ahead to cover network jitter.
            try? await clock.sleep(until: start.advanced(by: .milliseconds(20 * (n - 1))))
        }
        return .finished
    }

    /// Renders text to 16 kHz Int16 PCM in memory with the chosen Apple voice. Nothing is played or saved.
    @MainActor
    static func render(_ text: String, voice: String?, rateScale: Double) async -> Data {
        let synthesizer = AVSpeechSynthesizer()
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = voice.flatMap { AVSpeechSynthesisVoice(identifier: $0) }
        utterance.rate = min(max(AVSpeechUtteranceDefaultSpeechRate * Float(min(max(rateScale, 0.75), 1.25)),
                                 AVSpeechUtteranceMinimumSpeechRate), AVSpeechUtteranceMaximumSpeechRate)
        let sink = RenderSink()
        let data: Data = await withCheckedContinuation { c in
            synthesizer.write(utterance) { buffer in
                guard let pcm = buffer as? AVAudioPCMBuffer else { return }
                if pcm.frameLength == 0 { sink.finish { c.resume(returning: $0) } } else { sink.add(pcm) }
            }
        }
        withExtendedLifetime(synthesizer) {}
        return data
    }

    private final class RenderSink: @unchecked Sendable {
        private let lock = NSLock()
        private var out = Data(), done = false
        private var resampler: CallResampler?
        func add(_ b: AVAudioPCMBuffer) {
            lock.withLock {
                if resampler == nil { resampler = CallResampler(from: b.format, to: CallPCM.format) }
                if let c = resampler?.convert(b) { out.append(CallPCM.data(c)) }
            }
        }
        func finish(_ body: (Data) -> Void) {
            let d: Data? = lock.withLock { if done { return nil }; done = true; return out }
            if let d { body(d) }
        }
    }
}

/// Settings → Calls on the Mac: the listener, the pairing code, and the call in progress.
@MainActor @Observable
final class LYRAEndpoint {
    static let shared = LYRAEndpoint()

    enum Status: Equatable { case off, waiting, inCall(String), failed(String) }
    private(set) var status: Status = .off
    private(set) var pairing: PairingCode? = CallKeychain.load()
    private(set) var captions: [String] = []
    private var listener: NWListener?
    private var current: Task<Void, Never>?

    func newPairingCode() {
        let c = PairingCode.random()
        CallKeychain.save(c)
        pairing = c
        if listener != nil { stop(); start() }        // the old code stops working at once
    }

    #if DEBUG
    func debugUse(_ code: PairingCode) { stop(); pairing = code; start() }
    #endif

    func forgetPairing() { stop(); CallKeychain.delete(); pairing = nil }

    /// Starts listening on the local network. Only while LYRA is open; `stop()` ends any call and the listener.
    func start() {
        guard listener == nil else { return }
        guard let code = pairing else { status = .failed("Create a pairing code first."); return }
        do {
            let l = try NWListener(using: CallTLS.parameters(code))
            l.service = NWListener.Service(name: "LYRA", type: CallService.bonjourType)
            l.newConnectionHandler = { [weak self] conn in Task { @MainActor in self?.accept(conn, code: code) } }
            l.stateUpdateHandler = { [weak self] s in
                Task { @MainActor in
                    if case .failed = s { self?.status = .failed("The Mac couldn't listen for calls."); self?.listener = nil }
                }
            }
            l.start(queue: .main)
            listener = l
            status = .waiting
            CallLog.log.info("endpoint listening")
        } catch {
            status = .failed("The Mac couldn't listen for calls.")
        }
    }

    func stop() {
        current?.cancel(); current = nil
        listener?.cancel(); listener = nil
        status = .off
    }

    private var throttle = HandshakeThrottle()

    private func accept(_ connection: NWConnection, code: PairingCode) {
        guard throttle.allows(at: .now) else { connection.cancel(); return }   // too many failed attempts
        let link = CallLink(connection)
        guard current == nil else {                    // one call at a time
            link.start { [weak self] s in
                if s == .ready { link.send(.control(.hangUp)) } else { Task { @MainActor in self?.throttle.recordFailure(at: .now) } }
                link.close()
            }
            return
        }
        current = Task { [weak self] in
            await self?.run(link)
            await MainActor.run { self?.current = nil; if self?.listener != nil { self?.status = .waiting } }
        }
    }

    private func run(_ link: CallLink) async {
        // TLS succeeds only with the pairing key; then both sides introduce themselves.
        let ready: Bool = await withCheckedContinuation { c in
            let once = OnceFlag()
            link.start { s in if once.set() { c.resume(returning: s == .ready) } }
        }
        guard ready else {
            throttle.recordFailure(at: .now); link.close()
            CallLog.log.info("endpoint refused a connection that failed authentication")
            return
        }
        throttle.recordSuccess()
        link.send(.hello(version: CallFrame.protocolVersion, role: .toLYRA, name: Host.current().localizedName ?? "Mac"))
        let input = NetworkSpeechInput()
        let settings = AppSettings.shared
        let output = NetworkSpeechOutput(send: { link.send($0) }, voiceIdentifier: settings.resolvedVoice().identifier, rateScale: settings.speechRate)
        output.input = input
        let session = DialogueSession(responder: OnDeviceConversation(), pipeline: Pipeline.forApp(confirmer: NoConfirmation()),
                                      executor: AppExecution.executor())
        let conversation = VoiceConversation(session: session, input: input, output: output)
        input.onBargeIn = { Task { await conversation.interrupt() } }

        var callerName = "iPhone", hungUp = false
        var purpose: CallReason.Kind?
        var relayed = false
        // The greeting waits for the caller's hello (at most a second), so it can say why LYRA asked them to call.
        let helloArrived = OnceFlag()
        var helloWaiter: CheckedContinuation<Void, Never>?
        let receiver = Task {
            for await frame in link.frames {
                switch frame {
                case .purpose(let k): purpose = k
                case .phoneMe(let r):
                    // A paired iPhone asks the Mac to ring the user's phone. The Mac's own policy decides.
                    relayed = true
                    let placed = await TelephoneService.shared.consider(r)
                    link.send(.phoneMeResult(placed: placed))
                    if helloArrived.set() { helloWaiter?.resume(); helloWaiter = nil }
                case .hello(let v, _, let name):
                    if helloArrived.set() { helloWaiter?.resume(); helloWaiter = nil }
                    if v != CallFrame.protocolVersion { link.close() }
                    let n = UserName.normalized(name, limit: 30); callerName = n.isEmpty ? "iPhone" : n
                case .audio(_, let pcm): input.deliver(pcm)
                case .control(.hangUp): hungUp = true; input.close(); await output.stop(); link.close()
                case .control(.bargeIn): await conversation.interrupt()
                default: break
                }
            }
            hungUp = true
            input.close(); await output.stop()
        }
        status = .inCall(callerName)
        CallLog.log.info("endpoint call started")
        captions = []
        defer {
            receiver.cancel(); link.close(); Task { await conversation.end() }; captions = []
            CallLog.log.info("endpoint call ended")
        }

        await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in
            if helloArrived.isSet { c.resume(); return }
            helloWaiter = c
            Task { try? await Task.sleep(for: .seconds(1)); if helloArrived.set() { helloWaiter?.resume(); helloWaiter = nil } }
        }
        if relayed {                                  // not a conversation: the reply is sent, the iPhone hangs up
            try? await Task.sleep(for: .seconds(2))
            return
        }
        let greeting = purpose.map(CallReason.requestedCallGreeting) ?? "Hi, it's LYRA, your AI assistant. What can I do for you?"
        captions.append("LYRA: " + greeting)
        _ = await output.speak(greeting)
        let started = ContinuousClock.now
        var silentTurns = 0
        while !hungUp, !Task.isCancelled, ContinuousClock.now - started < CallMachine.maxDuration {
            let r = await conversation.talk()
            if let heard = await conversation.lastHeard {
                silentTurns = 0
                captions.append("Caller: " + heard)
                if let r { captions.append("LYRA: " + r.text) }
                await conversation.speechFinished()
            } else {
                silentTurns += 1
                if silentTurns >= 2 { _ = await output.speak("I'll let you go. Call me any time."); break }
            }
            if captions.count > 12 { captions.removeFirst(captions.count - 12) }
        }
        link.send(.control(.hangUp))
    }
}

#endif
