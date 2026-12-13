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

    private(set) var state: CallState = .idle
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
        if let image = UIImage(named: "Orb"), let data = image.pngData() { config.iconTemplateImageData = data }
        provider = CXProvider(configuration: config)
        super.init()
        provider.setDelegate(self, queue: nil)
    }

    var isPaired: Bool { pairing != nil }

    func pair(_ typed: String) -> Bool {
        guard let code = PairingCode(typed: typed) else { return false }
        CallKeychain.save(code); pairing = code
        return true
    }

    func forget() { CallKeychain.delete(); pairing = nil }

    /// Starts a call through CallKit. The system then asks the delegate to perform it.
    func call() {
        guard isPaired, callID == nil else { return }
        let id = UUID()
        callID = id
        state = CallMachine.next(.idle, .dial)
        let action = CXStartCallAction(call: id, handle: CXHandle(type: .generic, value: Self.handle))
        action.isVideo = false
        controller.request(CXTransaction(action: action)) { [weak self] error in
            if error != nil { Task { @MainActor in self?.finish(.endpointUnreachable) } }
        }
    }

    func hangUp() {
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
            if self?.state == .dialing || self?.state == .authenticating { self?.finish(.connectTimeout) }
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
                case .closed: self?.finish(.remoteHangUp)
                }
            }
        }
    }

    private func connected() {
        guard let link, let id = callID else { return }
        state = CallMachine.next(state, .authenticated)
        timeout?.cancel()
        provider.reportOutgoingCall(with: id, connectedAt: Date())
        link.send(.hello(version: CallFrame.protocolVersion, role: .toLYRA, name: "iPhone"))
        receiver = Task { [weak self] in
            for await frame in link.frames {
                guard let self else { return }
                switch frame {
                case .audio(let seq, let pcm): self.audio?.play(sequence: seq, pcm: pcm)
                case .caption(let text): self.caption = text
                case .control(.speakingStarted): self.lyraSpeaking = true
                case .control(.speakingEnded): self.lyraSpeaking = false; self.audio?.flush()
                case .control(.hangUp): self.hangUp()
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
            case .remoteHangUp: .remoteEnded
            case .localHangUp: .remoteEnded
            case .endpointUnreachable, .connectTimeout, .authenticationFailed, .endpointBusy: .unanswered
            default: .failed
            }
            if event != .localHangUp { provider.reportCall(with: id, endedAt: Date(), reason: reason) }
        }
        link?.send(.control(.hangUp))
        cleanUp()
    }

    private func cleanUp() {
        timeout?.cancel(); receiver?.cancel()
        browser?.cancel(); browser = nil
        link?.close(); link = nil
        audio?.stop(); audio = nil
        callID = nil; lyraSpeaking = false; caption = ""
    }
}

// The provider's delegate queue is nil, which CallKit documents as the main queue.
extension LYRACallClient: CXProviderDelegate {
    nonisolated func providerDidReset(_ provider: CXProvider) {
        MainActor.assumeIsolated { cleanUp(); state = .idle }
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
                guard let self, !self.muted, let b = toWire.convert(buffer) else { return }
                let data = CallPCM.data(b)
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
