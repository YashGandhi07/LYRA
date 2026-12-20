#if os(iOS)
import AVFoundation
import CallKit
import Foundation
import LYRAKit
import Network
import Observation
import UIKit

// Calling LYRA from the iPhone: a genuine VoIP call over the local network to LYRA on the user's Mac. CallKit shows
// it like any call (lock screen, Recents, audio routes) and owns the audio session. The microphone runs only
// while the call is active, through Apple's voice processing (echo cancellation), so LYRA doesn't hear itself.
// This is not a telephone call and has no phone number; see docs/COMMUNICATION.md.

@MainActor @Observable
final class LYRACallClient: NSObject {
    static let shared = LYRACallClient()
    static let handle = "LYRA"

    private(set) var state: CallState = .idle {
        didSet { if state != oldValue { CallLog.log.info("client state \(String(describing: self.state), privacy: .public)") } }
    }
    /// False only for the Simulator transport test, where CallKit isn't available.
    @ObservationIgnored private var usesCallKit = true
    @ObservationIgnored private var framesIn = 0
    @ObservationIgnored private var captionsIn = 0
    private(set) var caption = ""
    private(set) var lyraSpeaking = false
    private(set) var pairing: PairingCode? = CallKeychain.load()
    var isMuted = false

    private let provider: CXProvider
    private let controller = CXCallController()
    private var callID: UUID?
    private var link: CallLink?
    private var browser: NWBrowser?
    private var audio: CallAudioEngine?
    private var receiver: Task<Void, Never>?
    private var timeout: Task<Void, Never>?

    override init() {
        let config = CXProviderConfiguration()
        config.supportsVideo = false
        config.maximumCallGroups = 1
        config.maximumCallsPerCallGroup = 1
        config.supportedHandleTypes = [.generic]
        config.includesCallsInRecents = true                  // call LYRA back from Phone → Recents
        if let image = UIImage(named: "CallIcon"), let data = image.pngData() { config.iconTemplateImageData = data }
        provider = CXProvider(configuration: config)
        super.init()
        provider.setDelegate(self, queue: nil)
    }

    var isPaired: Bool { pairing != nil }
    var pairingCode: PairingCode? { pairing }

    func pair(_ typed: String) -> Bool {
        guard let code = PairingCode(typed: typed) else { return false }
        CallKeychain.save(code); pairing = code
        return true
    }

    func forget() { CallKeychain.delete(); pairing = nil }

    /// Why the user is calling, when LYRA asked them to (sent to the Mac as the first frame).
    @ObservationIgnored private var purpose: CallReason.Kind?

    /// Starts a call through CallKit. The system then asks the delegate to perform it.
    func call(purpose: CallReason.Kind? = nil) {
        guard isPaired, callID == nil else { return }
        self.purpose = purpose
        let id = UUID()
        callID = id
        state = CallMachine.next(.idle, .dial)
        let action = CXStartCallAction(call: id, handle: CXHandle(type: .generic, value: Self.handle))
        action.isVideo = false
        controller.request(CXTransaction(action: action)) { [weak self] error in
            if let error {
                CallLog.log.error("CallKit refused the call: \(String(describing: error), privacy: .public)")
                Task { @MainActor in self?.finish(.endpointUnreachable) }
            }
        }
    }

    #if DEBUG && targetEnvironment(simulator)
    /// Simulator only: CallKit is unavailable there, so this tests discovery, TLS, framing and LYRA's audio
    /// without CallKit and without a microphone. It is a transport test, not a phone-call test.
    func debugTransportCall(purpose: CallReason.Kind? = nil) {
        guard isPaired, callID == nil else { return }
        self.purpose = purpose
        callID = UUID()
        usesCallKit = false
        state = CallMachine.next(.idle, .dial)
        connect()
    }

    /// Simulator only: recorded questions (16 kHz mono Int16 files in Documents) played into the call one per
    /// turn, each after LYRA finishes speaking, to test recognition, the dialogue and reply latency without a mic.
    @ObservationIgnored private var debugUtterances: [Data] = []
    @ObservationIgnored private var debugUtteranceEnded: ContinuousClock.Instant?
    @ObservationIgnored private var debugSeq: UInt32 = 0

    func debugQueue(_ files: [URL]) { debugUtterances = files.compactMap { try? Data(contentsOf: $0) } }

    private func debugSpeakNext() {
        guard let link, !debugUtterances.isEmpty else { return }
        let pcm = debugUtterances.removeFirst() + Data(count: Int(CallAudioFormat.sampleRate) * 2 * 2)   // + 2 s silence
        let speechEnd = pcm.count - Int(CallAudioFormat.sampleRate) * 2 * 2
        Task { @MainActor in
            let clock = ContinuousClock(), start = clock.now
            var offset = 0, n = 0
            while offset < pcm.count, self.link != nil {
                let end = min(offset + CallAudioFormat.bytesPerFrame, pcm.count)
                self.debugSeq &+= 1
                link.send(.audio(sequence: self.debugSeq, pcm: pcm.subdata(in: offset..<end)))
                if offset < speechEnd, end >= speechEnd { self.debugUtteranceEnded = clock.now }
                offset = end; n += 1
                try? await clock.sleep(until: start.advanced(by: .milliseconds(20 * n)))
            }
        }
    }
    #endif

    func hangUp() {
        #if DEBUG && targetEnvironment(simulator)
        if callID != nil { finish(.localHangUp); return }
        #endif
        guard let id = callID else { return }
        controller.request(CXTransaction(action: CXEndCallAction(call: id))) { _ in }
    }

    /// Interrupts LYRA mid-sentence.
    func interrupt() { link?.send(.control(.bargeIn)) }

    // MARK: Connecting

    private func connect() {
        guard let code = pairing else { finish(.endpointUnreachable); return }
        let b = NWBrowser(for: .bonjour(type: CallService.bonjourType, domain: nil), using: CallTLS.parameters(code))
        b.browseResultsChangedHandler = { [weak self] results, _ in
            guard let endpoint = results.first?.endpoint else { return }
            Task { @MainActor in self?.open(endpoint, code: code) }
        }
        b.start(queue: .main)
        browser = b
        timeout = Task { [weak self] in
            try? await Task.sleep(for: CallMachine.connectTimeout)
            // Still searching means the Mac isn't there (off, asleep, LYRA closed, other network).
            if self?.state == .dialing { self?.finish(.endpointUnreachable) }
            else if self?.state == .authenticating { self?.finish(.connectTimeout) }
        }
    }

    private func open(_ endpoint: NWEndpoint, code: PairingCode) {
        guard link == nil else { return }
        browser?.cancel(); browser = nil
        let l = CallLink(NWConnection(to: endpoint, using: CallTLS.parameters(code)))
        link = l
        state = CallMachine.next(state, .transportReady)          // TLS handshake = authentication
        l.start { [weak self] status in
            Task { @MainActor in
                switch status {
                case .ready: self?.connected()
                case .failed: self?.finish(self?.state == .active ? .transportLost : .authenticationFailed)
                case .closed: self?.finish(.transportLost)        // closed without a goodbye frame
                }
            }
        }
    }

    private func connected() {
        guard let link, let id = callID else { return }
        state = CallMachine.next(state, .authenticated)
        timeout?.cancel()
        if usesCallKit { provider.reportOutgoingCall(with: id, connectedAt: Date()) }
        if let purpose { link.send(.purpose(purpose)) }        // before hello, so the Mac knows it before greeting
        link.send(.hello(version: CallFrame.protocolVersion, role: .toLYRA, name: "iPhone"))
        receiver = Task { [weak self] in
            for await frame in link.frames {
                guard let self else { return }
                switch frame {
                case .audio(let seq, let pcm):
                    self.framesIn += 1; self.audio?.play(sequence: seq, pcm: pcm)
                    #if DEBUG && targetEnvironment(simulator)
                    if let sent = self.debugUtteranceEnded {
                        self.debugUtteranceEnded = nil
                        let ms = (ContinuousClock.now - sent).components
                        CallLog.log.info("client first reply audio \(ms.seconds * 1000 + ms.attoseconds / 1_000_000_000_000_000, privacy: .public) ms after the caller stopped speaking")
                    }
                    #endif
                case .caption(let text): self.captionsIn += 1; self.caption = text
                case .control(.speakingStarted): self.lyraSpeaking = true
                case .control(.speakingEnded):
                    self.lyraSpeaking = false; self.audio?.flush()
                    #if DEBUG && targetEnvironment(simulator)
                    self.debugSpeakNext()
                    #endif
                case .control(.hangUp): self.finish(.remoteHangUp)
                default: break
                }
            }
        }
    }

    /// Ends everything once: network, audio, CallKit.
    private func finish(_ event: CallEvent) {
        guard callID != nil else { return }
        state = CallMachine.next(state, event)
        if let id = callID {
            let reason: CXCallEndedReason = switch event {
            case .remoteHangUp, .localHangUp: .remoteEnded
            case .endpointUnreachable, .connectTimeout, .authenticationFailed, .endpointBusy: .unanswered
            default: .failed
            }
            if usesCallKit, event != .localHangUp { provider.reportCall(with: id, endedAt: Date(), reason: reason) }
        }
        link?.send(.control(.hangUp))
        cleanUp()
    }

    private func cleanUp() {
        if framesIn + captionsIn > 0 {
            CallLog.log.info("client received \(self.framesIn, privacy: .public) audio frames, \(self.captionsIn, privacy: .public) captions")
        }
        framesIn = 0; captionsIn = 0
        timeout?.cancel(); receiver?.cancel()
        browser?.cancel(); browser = nil
        link?.close(); link = nil
        audio?.stop(); audio = nil
        callID = nil; lyraSpeaking = false; caption = ""; usesCallKit = true; purpose = nil
    }
}

// The provider's delegate queue is nil, which CallKit documents as the main queue.
extension LYRACallClient: CXProviderDelegate {
    nonisolated func providerDidReset(_ provider: CXProvider) {
        MainActor.assumeIsolated { guard usesCallKit else { return }; cleanUp(); state = .idle }
    }

    nonisolated func provider(_ provider: CXProvider, perform action: CXStartCallAction) {
        let id = action.callUUID
        MainActor.assumeIsolated {
            self.provider.reportOutgoingCall(with: id, startedConnectingAt: Date())
            connect()
        }
        action.fulfill()
    }

    nonisolated func provider(_ provider: CXProvider, perform action: CXEndCallAction) {
        MainActor.assumeIsolated { finish(.localHangUp) }
        action.fulfill()
    }

    nonisolated func provider(_ provider: CXProvider, perform action: CXSetMutedCallAction) {
        let muted = action.isMuted
        MainActor.assumeIsolated { isMuted = muted; audio?.muted = muted }
        action.fulfill()
    }

    /// CallKit activated the audio session: only now does the microphone start.
    nonisolated func provider(_ provider: CXProvider, didActivate audioSession: AVAudioSession) {
        MainActor.assumeIsolated {
            guard let link else { return }
            let engine = CallAudioEngine { pcm, seq in link.send(.audio(sequence: seq, pcm: pcm)) }
            engine.muted = isMuted
            if engine.start() { audio = engine } else { finish(.transportLost) }
        }
    }

    nonisolated func provider(_ provider: CXProvider, didDeactivate audioSession: AVAudioSession) {
        MainActor.assumeIsolated { audio?.stop(); audio = nil }
    }
}

/// Microphone in, LYRA's voice out, for one call. Voice processing gives echo cancellation and noise suppression.
final class CallAudioEngine: @unchecked Sendable {
    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private let send: @Sendable (Data, UInt32) -> Void
    private let lock = NSLock()
    private var sequence: UInt32 = 0
    private var jitter = JitterBuffer()
    private var started = false
    var muted = false

    init(send: @escaping @Sendable (Data, UInt32) -> Void) { self.send = send }

    func start() -> Bool {
        do {
            try engine.inputNode.setVoiceProcessingEnabled(true)
            let input = engine.inputNode, source = input.outputFormat(forBus: 0)
            guard let toWire = CallResampler(from: source, to: CallPCM.format) else { return false }
            engine.attach(player)
            engine.connect(player, to: engine.mainMixerNode, format: CallPCM.format)
            input.installTap(onBus: 0, bufferSize: 1_024, format: source) { [weak self] buffer, _ in
                guard let self, let b = toWire.convert(buffer) else { return }
                // Muted still sends silence, so LYRA's end-of-speech detection keeps running.
                let data = self.muted ? Data(count: CallPCM.data(b).count) : CallPCM.data(b)
                var offset = 0
                while offset < data.count {
                    let end = min(offset + CallAudioFormat.bytesPerFrame, data.count)
                    let seq = self.lock.withLock { self.sequence &+= 1; return self.sequence }
                    self.send(data.subdata(in: offset..<end), seq)
                    offset = end
                }
            }
            engine.prepare()
            try engine.start()
            player.play()
            lock.withLock { started = true }
            return true
        } catch {
            return false
        }
    }

    /// Reorders incoming frames briefly, then schedules them for playback.
    func play(sequence: UInt32, pcm: Data) {
        let ready: [Data] = lock.withLock {
            guard started else { return [] }
            jitter.insert(sequence: sequence, pcm: pcm)
            var out: [Data] = []
            while jitter.count > 2, let f = jitter.pop() { out.append(f) }   // keep 40 ms to reorder late frames
            return out
        }
        for f in ready { if let b = CallPCM.buffer(f) { player.scheduleBuffer(b) } }
    }

    /// Plays what is still held back (LYRA finished a sentence).
    func flush() {
        let rest: [Data] = lock.withLock { var out: [Data] = []; while let f = jitter.pop() { out.append(f) }; return out }
        for f in rest { if let b = CallPCM.buffer(f) { player.scheduleBuffer(b) } }
    }

    func stop() {
        lock.withLock { started = false }
        engine.inputNode.removeTap(onBus: 0)
        player.stop()
        engine.stop()
    }
}
#endif
