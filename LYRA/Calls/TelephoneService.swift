#if os(macOS)
import AppKit
import Foundation
import LYRAKit
import Network
import Observation
import os
import Security
import UserNotifications

// LYRA's telephone line on the Mac. A SIP carrier gives LYRA a real phone number; the Mac keeps one outbound TLS
// connection to the carrier, so no port on the home network is opened. Calls in both directions use SRTP for the
// audio between the Mac and the carrier. The carrier and the telephone network beyond it can hear the call: a phone
// call is never end-to-end encrypted.
//
// Nothing here runs until the user has entered a carrier account and turned the line on. It has been tested with
// the simulated carrier in LYRAKit's tests only; no real carrier account exists yet.

/// Telephone secrets and settings, in the Keychain only (this Mac, after first unlock). Never in UserDefaults or files.
enum TelephoneKeychain {
    private static let service = "app.lyra.telephone"
    enum Account: String, CaseIterable { case configuration, password, passphrase }

    static func data(_ a: Account) -> Data? {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                kSecAttrAccount as String: a.rawValue, kSecReturnData as String: true]
        var out: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess else { return nil }
        return out as? Data
    }

    @discardableResult
    static func save(_ d: Data, _ a: Account) -> Bool {
        delete(a)
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                kSecAttrAccount as String: a.rawValue, kSecValueData as String: d,
                                kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]
        return SecItemAdd(q as CFDictionary, nil) == errSecSuccess
    }

    static func delete(_ a: Account) {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                kSecAttrAccount as String: a.rawValue]
        SecItemDelete(q as CFDictionary)
    }

    static func configuration() -> TelephonyConfiguration? {
        guard let d = data(.configuration) else { return nil }
        guard let c = try? JSONDecoder().decode(TelephonyConfiguration.self, from: d), let v = try? c.validated() else {
            HealthLog.shared.record("Telephone", "Saved carrier settings couldn't be read. Enter them again in Settings → Calls.")
            return nil
        }
        return v
    }
    static func password() -> String? { data(.password).flatMap { String(data: $0, encoding: .utf8) } }
    /// A damaged record fails closed: no verifier means no personal information on calls.
    static func verifier() -> PassphraseVerifier? {
        guard let d = data(.passphrase) else { return nil }
        guard let v = try? JSONDecoder().decode(PassphraseVerifier.self, from: d) else {
            HealthLog.shared.record("Telephone", "The phone passphrase couldn't be read, so calls won't use personal information. Set it again.")
            return nil
        }
        return v
    }
    static func forgetAll() { Account.allCases.forEach(delete) }
}

/// SIP over TLS to the carrier, framed with LYRAKit's strict parser. The carrier's certificate is checked against
/// the system's trusted roots for the registrar's name; there is no override. TLS 1.2 is the minimum.
final class SIPTLSConnection: @unchecked Sendable {
    enum Event: Sendable { case ready(host: String, port: Int, suite: UInt16), message(SIPMessage), closed(String) }

    private let connection: NWConnection
    private let queue = DispatchQueue(label: "app.lyra.sip")
    private var buffer = Data()
    private var finished = false
    private let onEvent: @Sendable (Event) -> Void

    init(host: String, port: Int, onEvent: @escaping @Sendable (Event) -> Void) {
        let tls = NWProtocolTLS.Options()
        sec_protocol_options_set_min_tls_protocol_version(tls.securityProtocolOptions, .TLSv12)
        let tcp = NWProtocolTCP.Options()
        tcp.enableKeepalive = true
        tcp.keepaliveIdle = 30
        connection = NWConnection(host: NWEndpoint.Host(host), port: NWEndpoint.Port(integerLiteral: UInt16(clamping: port)),
                                  using: NWParameters(tls: tls, tcp: tcp))
        self.onEvent = onEvent
    }

    func start() {
        // Wi-Fi lost or changed: the connection can't recover by itself, so report it closed and let the service
        // reconnect on the new path.
        connection.viabilityUpdateHandler = { [weak self] viable in
            if !viable { self?.finish("network unavailable"); self?.connection.cancel() }
        }
        connection.betterPathUpdateHandler = { [weak self] better in
            if better { self?.finish("a better network is available"); self?.connection.cancel() }
        }
        connection.stateUpdateHandler = { [weak self] s in
            guard let self else { return }
            switch s {
            case .ready:
                if case .hostPort(let h, let p)? = self.connection.currentPath?.localEndpoint {
                    let host: String = switch h {
                    case .ipv4(let a): "\(a)"
                    case .ipv6(let a): "[\(a)]"
                    case .name(let n, _): n
                    @unknown default: "invalid"
                    }
                    var suite: UInt16 = 0
                    if let m = self.connection.metadata(definition: NWProtocolTLS.definition) as? NWProtocolTLS.Metadata {
                        suite = sec_protocol_metadata_get_negotiated_tls_ciphersuite(m.securityProtocolMetadata).rawValue
                    }
                    self.onEvent(.ready(host: host, port: Int(p.rawValue), suite: suite))
                }
                self.receive()
            case .failed(let e): self.finish("connection failed: \(e.debugDescription)")
            case .cancelled: self.finish("closed")
            default: break
            }
        }
        connection.start(queue: queue)
    }

    func send(_ m: SIPMessage) { connection.send(content: m.encoded(), completion: .contentProcessed { _ in }) }

    /// RFC 5626 keep-alive: keeps NAT and the carrier's connection state fresh.
    func keepAlive() { connection.send(content: Data("\r\n\r\n".utf8), completion: .contentProcessed { _ in }) }

    func close() { connection.cancel() }

    private func receive() {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { [weak self] data, _, complete, error in
            guard let self else { return }
            if let data { self.buffer.append(data) }
            do {
                for m in try SIPMessage.split(from: &self.buffer) { self.onEvent(.message(m)) }
            } catch {
                self.finish("unreadable SIP from the carrier"); self.connection.cancel(); return
            }
            if complete || error != nil { self.finish("closed by the carrier"); self.connection.cancel(); return }
            self.receive()
        }
    }

    private func finish(_ why: String) {
        guard !finished else { return }
        finished = true
        onEvent(.closed(why))
    }
}

/// SRTP audio between the Mac and the carrier over UDP. The Mac sends first from its media port (symmetric RTP), so
/// the home router lets the carrier's replies back in without any port forwarding.
final class TelephoneMediaChannel: @unchecked Sendable {
    private let connection: NWConnection
    private let lock = NSLock()
    private var sender: TelephoneMediaSender
    private var receiver: TelephoneMediaReceiver
    private let onAudio: @Sendable (Data) -> Void

    init?(plan: MediaPlan, localPort: Int, onAudio: @escaping @Sendable (Data) -> Void) {
        guard let port = NWEndpoint.Port(rawValue: UInt16(clamping: plan.remote.port)), plan.remote.port > 0 else { return nil }
        let params = NWParameters.udp
        params.requiredLocalEndpoint = .hostPort(host: .ipv4(.any), port: NWEndpoint.Port(integerLiteral: UInt16(clamping: localPort)))
        params.allowLocalEndpointReuse = true
        connection = NWConnection(host: NWEndpoint.Host(plan.remote.address), port: port, using: params)
        sender = TelephoneMediaSender(key: plan.sendKey)
        receiver = TelephoneMediaReceiver(key: plan.receiveKey)
        self.onAudio = onAudio
    }

    func start() {
        connection.stateUpdateHandler = { [weak self] s in if case .ready = s { self?.receive() } }
        connection.start(queue: DispatchQueue(label: "app.lyra.rtp"))
        send(pcm: Data(count: CallAudioFormat.bytesPerFrame))      // one silent packet opens the NAT mapping
    }

    /// 16 kHz Int16 little-endian PCM from LYRA's voice.
    func send(pcm: Data) {
        let samples = pcm.withUnsafeBytes { Array($0.bindMemory(to: Int16.self)) }
        let packets = lock.withLock { sender.packets(for: samples) }
        for p in packets { connection.send(content: p, completion: .idempotent) }
    }

    var counts: (accepted: Int, rejected: Int) { lock.withLock { (receiver.accepted, receiver.rejected) } }

    func close() { connection.cancel() }

    private func receive() {
        connection.receiveMessage { [weak self] data, _, _, error in
            guard let self else { return }
            if let data {
                let pcm = self.lock.withLock { self.receiver.audio(from: data) }
                if !pcm.isEmpty { self.onAudio(pcm.withUnsafeBufferPointer { Data(buffer: $0) }) }
            }
            if error == nil { self.receive() }
        }
    }
}

/// Whether personal information may be used on the current call. Read by `PhoneCallExecutor` from any thread.
final class PersonalFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false
    var isOn: Bool { get { lock.withLock { value } } set { lock.withLock { value = newValue } } }
}

/// The telephone line and LYRA's proactive phone calls.
@MainActor @Observable
final class TelephoneService {
    static let shared = TelephoneService()

    enum Status: Equatable { case off, notConfigured, connecting, registered, inCall(String), failed(String) }
    private(set) var status: Status = .off
    private(set) var lastDecision: String?
    /// Plain-language connection history for Settings: states and times only, no numbers or credentials.
    private(set) var diagnostics: [String] = []
    private(set) var registeredAt: Date?

    @ObservationIgnored private var line: TelephoneLine?
    @ObservationIgnored private var sip: SIPTLSConnection?
    @ObservationIgnored private var media: TelephoneMediaChannel?
    @ObservationIgnored private var mediaPort = Int.random(in: 20_000...39_998) & ~1
    @ObservationIgnored private var refresh: Task<Void, Never>?
    @ObservationIgnored private var keepAlive: Task<Void, Never>?
    @ObservationIgnored private var reconnect: Task<Void, Never>?
    @ObservationIgnored private var callLoop: Task<Void, Never>?
    @ObservationIgnored private var queue: [Step] = []
    @ObservationIgnored private var failures = 0
    /// True while the user has the line turned on (connecting, registered, or waiting to retry).
    /// The user's line on/off choice, kept across restarts and crashes. Stops forced by policy (a carrier refusing
    /// the password, TLS without forward secrecy) save "off" too, so a restart never retries a broken setup.
    private(set) var wanted = UserDefaults.standard.bool(forKey: "telephone.lineOn") {
        didSet { if wanted != oldValue { UserDefaults.standard.set(wanted, forKey: "telephone.lineOn") } }
    }

    /// At launch: turn the line back on only if the user left it on.
    func restoreAfterLaunch() {
        guard wanted, sip == nil else { return }
        note("Line was on before LYRA quit: reconnecting")
        start()
    }
    @ObservationIgnored private let personal = PersonalFlag()
    @ObservationIgnored private var input: NetworkSpeechInput?
    @ObservationIgnored private var output: NetworkSpeechOutput?
    @ObservationIgnored private var triggers: Task<Void, Never>?

    private func note(_ s: String) {
        diagnostics.append("\(Date().formatted(date: .omitted, time: .shortened))  \(s)")
        if diagnostics.count > 20 { diagnostics.removeFirst(diagnostics.count - 20) }
    }

    private enum Step { case say(String), converse(String), endAfterSpeaking }

    @ObservationIgnored private var pathMonitor: NWPathMonitor?
    @ObservationIgnored private var generation = 0           // events from an older connection are ignored
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var watchdog: Task<Void, Never>?

    private init() {
        // Sleep ends any call and drops the connection cleanly; wake and a returning network reconnect at once
        // (instead of waiting for the backoff), but only if the user has the line on.
        let ws = NSWorkspace.shared.notificationCenter
        observers.append(ws.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { TelephoneService.shared.suspendForSleep() }
        })
        observers.append(ws.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { TelephoneService.shared.reconnectNow("Mac woke up") }
        })
        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { path in
            guard path.status == .satisfied else { return }
            Task { @MainActor in TelephoneService.shared.reconnectNow("network available") }
        }
        monitor.start(queue: DispatchQueue(label: "app.lyra.path"))
        pathMonitor = monitor
    }

    private func suspendForSleep() {
        guard wanted else { return }
        note("Mac going to sleep: line paused")
        hangUp()
        if var l = line { let ev = l.stop(now: Date()); line = l; for case .send(let m) in ev { sip?.send(m) } }
        tearDownCall()
        refresh?.cancel(); keepAlive?.cancel(); reconnect?.cancel(); triggers?.cancel(); triggers = nil
        generation += 1
        sip?.close(); sip = nil; line = nil; registeredAt = nil
        status = .failed("Paused while the Mac sleeps. LYRA's number can't be reached.")
    }

    /// Reconnects promptly after wake or a network change, if the line should be on and isn't connected.
    private func reconnectNow(_ why: String) {
        guard wanted, sip == nil else { return }
        note("Reconnecting: \(why)")
        reconnect?.cancel()
        failures = 0
        start()
    }

    var isConfigured: Bool { TelephoneKeychain.configuration() != nil && TelephoneKeychain.password() != nil }
    var hasPassphrase: Bool { TelephoneKeychain.verifier() != nil }

    // MARK: Line on and off

    func start() {
        wanted = true
        guard let config = TelephoneKeychain.configuration(), let password = TelephoneKeychain.password() else {
            status = .notConfigured; return
        }
        guard sip == nil else { return }
        status = .connecting
        note("Connecting to \(config.registrar) over TLS")
        generation += 1
        let gen = generation
        let conn = SIPTLSConnection(host: config.registrar, port: config.port) { [weak self] e in
            Task { @MainActor in
                guard let self, self.generation == gen else { return }
                self.connectionEvent(e, config: config, password: password)
            }
        }
        sip = conn
        conn.start()
    }

    func stop() {
        wanted = false
        generation += 1
        if var l = line { let ev = l.stop(now: Date()); line = l; handle(ev) }
        tearDownCall()
        refresh?.cancel(); keepAlive?.cancel(); reconnect?.cancel(); triggers?.cancel(); triggers = nil
        sip?.close(); sip = nil; line = nil
        registeredAt = nil
        status = .off
        note("Line turned off")
    }

    private func connectionEvent(_ e: SIPTLSConnection.Event, config: TelephonyConfiguration, password: String) {
        switch e {
        case .ready(let host, let port, let suite):
            note("TLS connected (\(TLSSuiteAssessment.name(suite))); certificate trusted for the carrier's name")
            if config.requireForwardSecrecy, !TLSSuiteAssessment.hasForwardSecrecy(suite) {
                note("Refused: the carrier's TLS has no forward secrecy")
                wanted = false
                status = .failed("The carrier's TLS has no forward secrecy, so LYRA didn't connect. You can allow it under Carrier account.")
                sip?.close()
                return
            }
            let local = SIPLocalEndpoint(host: host, port: port, mediaHost: host, mediaPort: mediaPort)
            var l = TelephoneLine(config: config, credentials: DigestCredentials(username: config.username, password: password),
                                  local: local, verifier: TelephoneKeychain.verifier(), verification: PhoneCallStore.verification)
            let events = l.start()
            line = l
            handle(events)
            keepAlive?.cancel()
            keepAlive = Task { [weak self] in
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(30))
                    self?.sip?.keepAlive()
                }
            }
        case .message(let m):
            guard var l = line else { return }
            let events = l.receive(m, now: Date())
            line = l
            handle(events)
        case .closed(let why):
            CallLog.log.info("telephone connection ended: \(why, privacy: .public)")
            note("Disconnected: \(why)")
            registeredAt = nil
            tearDownCall()
            refresh?.cancel(); keepAlive?.cancel()
            sip = nil; line = nil
            guard wanted else { status = .off; return }
            // Back off: 30 s, 1, 2, 4… up to 10 minutes. No tight retry loop.
            failures += 1
            let delay = ReconnectBackoff.delay(afterFailures: failures)
            status = .failed("Not connected to the carrier. Trying again in \(delay / 60 > 0 ? "\(delay / 60) min" : "\(delay) s").")
            reconnect?.cancel()
            reconnect = Task { [weak self] in
                try? await Task.sleep(for: .seconds(delay))
                guard !Task.isCancelled else { return }
                self?.start()
            }
        }
    }

    // MARK: Events from the line

    private func handle(_ events: [TelephoneLineEvent]) {
        for e in events {
            switch e {
            case .send(let m):
                sip?.send(m)
            case .registered(let seconds):
                failures = 0
                if registeredAt == nil { note("Registered; LYRA's number is live") }
                registeredAt = Date()
                startTriggers()
                if case .inCall = status {} else { status = .registered }
                refresh?.cancel()
                refresh = Task { [weak self] in
                    try? await Task.sleep(for: .seconds(seconds))
                    guard !Task.isCancelled, let self, var l = self.line else { return }
                    let ev = l.start(); self.line = l; self.handle(ev)
                }
            case .registrationFailed(let why):
                status = .failed(why)
                HealthLog.shared.record("Telephone", "The carrier refused registration. Check the account in Settings → Calls.")
                note("Registration failed: \(why)")
                CallLog.log.error("telephone registration failed")
                sip?.close()                                         // a wrong password must not retry quickly
                wanted = false
            case .startMedia(let plan):
                startCall(plan)
            case .stopMedia:
                tearDownCall()
            case .say(let text): enqueue(.say(text))
            case .converse(let text, _): enqueue(.converse(text))
            case .endAfterSpeaking: enqueue(.endAfterSpeaking)
            case .verified:
                personal.isOn = true
            case .optedOut:
                PhoneCallStore.settings.enabled = false
                lastDecision = "You asked LYRA to stop calling. Calls from LYRA are off."
            case .callEnded(let reason, let purpose):
                note("Call ended: \(CallText.ended(reason))")
                CallLog.log.info("telephone call ended: \(String(describing: reason), privacy: .public)")
                if let purpose {
                    var ledger = PhoneCallStore.ledger
                    ledger.setOutcome(key: purpose.key, reason)
                    PhoneCallStore.ledger = ledger
                    if reason.userDidNotAnswer || reason == .busy { notifyMissed(purpose) }
                }
                if let l = line { PhoneCallStore.verification = l.verification }
                status = line?.registered == true ? .registered : status
            }
        }
        personal.isOn = line?.personalDataAllowed ?? false
    }

    // MARK: A call in progress

    private func startCall(_ plan: MediaPlan) {
        let input = NetworkSpeechInput()
        guard let media = TelephoneMediaChannel(plan: plan, localPort: mediaPort, onAudio: { input.deliver($0) }) else {
            hangUp(); return
        }
        let settings = AppSettings.shared
        let output = NetworkSpeechOutput(send: { frame in if case .audio(_, let pcm) = frame { media.send(pcm: pcm) } },
                                         voiceIdentifier: settings.resolvedVoice().identifier, rateScale: settings.speechRate)
        output.input = input
        input.onBargeIn = { Task { await output.stop() } }
        self.input = input; self.output = output; self.media = media
        media.start()
        status = .inCall("Phone call")
        // If the carrier's audio stops for 30 seconds (lost network, a dead carrier leg), the call is over:
        // hang up instead of leaving a stuck call.
        watchdog?.cancel()
        watchdog = Task { [weak self] in
            var last = -1, quietSince = ContinuousClock.now
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(5))
                guard let self, let m = self.media else { return }
                let n = m.counts.accepted
                if n != last { last = n; quietSince = .now }
                else if ContinuousClock.now - quietSince > .seconds(30) {
                    self.note("No audio from the carrier for 30 s: call ended")
                    HealthLog.shared.record("Telephone", "A call ended because no audio arrived for 30 seconds.")
                    self.hangUp(); return
                }
            }
        }
        let session = DialogueSession(responder: OnDeviceConversation(), pipeline: Pipeline.forApp(confirmer: NoConfirmation()),
                                      executor: PhoneCallExecutor(inner: AppExecution.executor(), personalAllowed: { [personal] in personal.isOn }))
        callLoop = Task { [weak self] in await self?.run(session: session, input: input, output: output) }
    }

    private func run(session: DialogueSession, input: NetworkSpeechInput, output: NetworkSpeechOutput) async {
        defer { Task { await session.end() } }
        var silent = 0
        let started = ContinuousClock.now
        while !Task.isCancelled, line?.inCall == true, ContinuousClock.now - started < CallMachine.maxDuration {
            // Speak and answer whatever is queued, in order.
            while !queue.isEmpty, !Task.isCancelled {
                switch queue.removeFirst() {
                case .say(let text): _ = await output.speak(text)
                case .converse(let text):
                    let r = await session.handle(text)
                    _ = await output.speak(r.text)
                case .endAfterSpeaking: hangUp(); return
                }
            }
            guard line?.inCall == true else { return }
            let heard = try? await input.listen(maxDuration: .seconds(20))
            guard !Task.isCancelled, var l = line else { return }
            if let heard, !heard.isEmpty {
                silent = 0
                let ev = l.heard(heard, now: Date()); line = l; handle(ev)
            } else {
                silent += 1
                if l.stage == .verifying {
                    // Probably voicemail on a call LYRA made: no message is left.
                    let ev = l.noResponse(now: Date()); line = l; handle(ev)
                    if line?.inCall != true { return }
                }
                if silent >= 2 { _ = await output.speak("I'll let you go. Call me any time."); hangUp(); return }
            }
        }
        if line?.inCall == true { hangUp() }
    }

    private func enqueue(_ s: Step) { queue.append(s) }

    func hangUp() {
        guard var l = line else { return }
        let ev = l.hangUp(now: Date()); line = l
        handle(ev)
    }

    private func tearDownCall() {
        callLoop?.cancel(); callLoop = nil
        watchdog?.cancel(); watchdog = nil
        input?.close()
        if let output { Task { await output.stop() } }
        if let media {
            let c = media.counts
            CallLog.log.info("telephone audio: \(c.accepted, privacy: .public) packets in, \(c.rejected, privacy: .public) refused")
            media.close()
        }
        input = nil; output = nil; media = nil; queue = []
        personal.isOn = false
    }

    // MARK: Proactive calls

    /// Checks the user's chosen trigger sources every five minutes while the line is registered and calls from LYRA
    /// are on. Reads calendar and reminders only with permission; sample data never rings.
    private func startTriggers() {
        guard triggers == nil else { return }
        triggers = Task { [weak self] in
            while !Task.isCancelled {
                await self?.checkTriggers()
                try? await Task.sleep(for: .seconds(ProactiveTriggerPlanner.checkInterval))
            }
        }
    }

    private func checkTriggers() async {
        let options = PhoneCallStore.triggers
        guard PhoneCallStore.settings.enabled, line?.registered == true, line?.inCall == false,
              options.appointments || options.urgentReminders || options.scheduledCall else { return }
        let now = Date()
        let source = await PersonalSources.choose(using: SystemPermissions(), now: now)
        let day = DateInterval(start: now, duration: 86_400)
        let events = (try? await source.events(in: day)) ?? []
        let reminders = (try? await source.reminders()) ?? []
        for r in ProactiveTriggerPlanner.reasons(events: events, reminders: reminders, dataIsSample: source.isSimulated,
                                                 options: options, now: now, calendar: .current) {
            if consider(r) { break }                                   // one call at a time
        }
    }

    /// Settings → "Call my phone now": a real call to the approved number, through the same policy checks except
    /// urgency and quiet hours (the user asked for it). Counts toward the daily limit.
    func testCall() -> Bool {
        var s = PhoneCallStore.settings
        let was = s
        s.enabled = true
        PhoneCallStore.settings = s
        defer { PhoneCallStore.settings = was }
        return consider(CallReason(kind: .scheduledConversation, urgency: .high,
                                   key: ProactiveTriggerPlanner.key("test", "\(Date().timeIntervalSince1970)")))
    }

    var recentCalls: [CallLedger.Entry] { Array(PhoneCallStore.ledger.entries.suffix(10).reversed()) }

    /// LYRA wants to ring the user's phone. The policy decides; if there's no call, a quiet notification may follow.
    @discardableResult
    func consider(_ reason: CallReason) -> Bool {
        let decision = ProactiveCallPolicy.decide(reason, settings: PhoneCallStore.settings, ledger: PhoneCallStore.ledger,
                                                  endpointPaired: line?.registered == true, now: Date(), calendar: .current)
        switch decision {
        case .call:
            guard var l = line else { return false }
            switch l.place(reason) {
            case .success(let ev):
                line = l
                var ledger = PhoneCallStore.ledger
                ledger.record(.init(date: Date(), reason: reason, outcome: nil), now: Date())
                PhoneCallStore.ledger = ledger
                lastDecision = "Calling your phone."
                handle(ev)
                ringTimeout(for: reason)
                return true
            case .failure:
                lastDecision = "LYRA couldn't place the call."
                notifyMissed(reason)
            }
        case .notifyInstead(let why):
            lastDecision = why
            notifyMissed(reason)
        case .suppress(let why):
            lastDecision = why
        }
        return false
    }

    /// An unanswered outbound call is cancelled after 30 seconds, before most voicemail picks up.
    private func ringTimeout(for reason: CallReason) {
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(30))
            guard let self, var l = self.line, l.stage == .ringingOut, l.purpose == reason else { return }
            let ev = l.hangUp(now: Date()); self.line = l; self.handle(ev)
        }
    }

    /// The fallback: a notification with no details, only if the user has allowed LYRA's notifications.
    private func notifyMissed(_ reason: CallReason) {
        Task {
            let center = UNUserNotificationCenter.current()
            guard await center.notificationSettings().authorizationStatus == .authorized else { return }
            let c = UNMutableNotificationContent()
            c.title = reason.requestTitle
            c.body = reason.requestBody
            try? await center.add(UNNotificationRequest(identifier: "lyra.phone." + String(reason.key.hashValue), content: c, trigger: nil))
        }
    }

    // MARK: Settings

    func save(configuration: TelephonyConfiguration, password: String?) throws {
        let valid = try configuration.validated()
        TelephoneKeychain.save(try JSONEncoder().encode(valid), .configuration)
        if let password, !password.isEmpty { TelephoneKeychain.save(Data(password.utf8), .password) }
        if wanted { stop(); start() }
    }

    /// Returns false when the phrase is too short (it needs three words).
    func setPassphrase(_ phrase: String) -> Bool {
        var salt = Data(count: 16)
        let ok = salt.withUnsafeMutableBytes { SecRandomCopyBytes(kSecRandomDefault, 16, $0.baseAddress!) } == errSecSuccess
        guard ok, let v = PassphraseVerifier.make(phrase: phrase, salt: salt), let d = try? JSONEncoder().encode(v) else { return false }
        TelephoneKeychain.save(d, .passphrase)
        if wanted { stop(); start() }
        return true
    }

    func forgetEverything() {
        stop()
        TelephoneKeychain.forgetAll()
        PhoneCallStore.reset()
        status = .off
    }
}

/// Proactive phone-call settings and history on this Mac: no numbers, no words, no audio.
enum PhoneCallStore {
    private static var defaults: UserDefaults { .standard }
    static var settings: ProactiveCallSettings {
        get { SafeDefaults.load(ProactiveCallSettings.self, "telephone.proactive", area: "Telephone") ?? .init() }
        set { defaults.set(try? JSONEncoder().encode(newValue), forKey: "telephone.proactive") }
    }
    static var ledger: CallLedger {
        get { SafeDefaults.load(CallLedger.self, "telephone.ledger", area: "Telephone") ?? .init() }
        set { defaults.set(try? JSONEncoder().encode(newValue), forKey: "telephone.ledger") }
    }
    static var triggers: ProactiveTriggerOptions {
        get { SafeDefaults.load(ProactiveTriggerOptions.self, "telephone.triggers", area: "Telephone") ?? .init() }
        set { defaults.set(try? JSONEncoder().encode(newValue), forKey: "telephone.triggers") }
    }
    static var verification: VerificationGuard {
        get { SafeDefaults.load(VerificationGuard.self, "telephone.verification", area: "Telephone") ?? .init() }
        set { defaults.set(try? JSONEncoder().encode(newValue), forKey: "telephone.verification") }
    }
    static func reset() { ["telephone.proactive", "telephone.ledger", "telephone.verification", "telephone.triggers"].forEach(defaults.removeObject) }
}
#endif
