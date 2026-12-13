import AVFoundation
import Foundation
import LYRAKit
import Network
import os
import Security

// The network side of LYRA calls: pairing storage, TLS with the pre-shared key, framed messages, and PCM helpers.
// Local network only. Nothing here goes to the internet, and there is no server: the Mac listens only while the
// user has turned on "Answer calls on this Mac", and only paired devices can complete the TLS handshake.

enum CallService {
    static let bonjourType = "_lyracall._tcp"
}

/// The pairing code lives in the Keychain (this device only, available after first unlock), never in UserDefaults.
enum CallKeychain {
    private static let service = "app.lyra.call", account = "pairing"

    static func load() -> PairingCode? {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                kSecAttrAccount as String: account, kSecReturnData as String: true]
        var out: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data,
              let s = String(data: d, encoding: .utf8) else { return nil }
        return PairingCode(typed: s)
    }

    @discardableResult
    static func save(_ code: PairingCode) -> Bool {
        delete()
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                kSecAttrAccount as String: account, kSecValueData as String: Data(code.code.utf8),
                                kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]
        return SecItemAdd(q as CFDictionary, nil) == errSecSuccess
    }

    static func delete() {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                kSecAttrAccount as String: account]
        SecItemDelete(q as CFDictionary)
    }
}

/// Call events for debugging, never call content: states, counts and failures only.
enum CallLog {
    static let log = Logger(subsystem: "app.lyra", category: "calls")
}

extension CallService {
    /// TLS_ECDHE_PSK_WITH_CHACHA20_POLY1305_SHA256 (RFC 7905).
    static let cipherSuite: UInt16 = 0xCCAC
}

enum CallTLS {
    /// TLS 1.2 with the pairing key as a pre-shared key, combined with an ephemeral elliptic-curve key exchange
    /// (TLS_ECDHE_PSK_WITH_CHACHA20_POLY1305_SHA256, 0xCCAC). A device without the key can't finish the handshake,
    /// so it never reaches LYRA, and because each call has fresh ephemeral keys, a pairing code leaked later can't
    /// decrypt a recorded call (forward secrecy). TLS record sequence numbers reject replayed or reordered data.
    /// Only this suite is offered, so nothing weaker can be negotiated. Cellular is never used.
    static func parameters(_ code: PairingCode) -> NWParameters {
        let tls = NWProtocolTLS.Options()
        let key = code.preSharedKey.withUnsafeBytes { DispatchData(bytes: $0) }
        let identity = Data(code.keyIdentity.utf8).withUnsafeBytes { DispatchData(bytes: $0) }
        sec_protocol_options_add_pre_shared_key(tls.securityProtocolOptions, key as __DispatchData, identity as __DispatchData)
        if let suite = tls_ciphersuite_t(rawValue: CallService.cipherSuite) {
            sec_protocol_options_append_tls_ciphersuite(tls.securityProtocolOptions, suite)
        }
        sec_protocol_options_set_max_tls_protocol_version(tls.securityProtocolOptions, .TLSv12)
        let tcp = NWProtocolTCP.Options()
        tcp.noDelay = true
        tcp.connectionTimeout = 10
        let p = NWParameters(tls: tls, tcp: tcp)
        p.prohibitedInterfaceTypes = [.cellular]
        p.includePeerToPeer = false
        return p
    }
}

/// One call's connection: framed messages in an `AsyncStream`, and `send`. Closing is idempotent.
final class CallLink: @unchecked Sendable {
    enum Status: Sendable, Equatable { case ready, failed, closed }

    let connection: NWConnection
    let frames: AsyncStream<CallFrame>
    private let continuation: AsyncStream<CallFrame>.Continuation
    private let queue = DispatchQueue(label: "app.lyra.call.link")
    private var buffer = Data()                     // touched only on `queue`
    private var closed = false                      // touched only on `queue`

    init(_ connection: NWConnection) {
        self.connection = connection
        (frames, continuation) = AsyncStream<CallFrame>.makeStream(bufferingPolicy: .bufferingNewest(200))
    }

    /// Starts the connection and reports when it is ready or has failed (TLS failure included).
    func start(_ status: @escaping @Sendable (Status) -> Void) {
        connection.stateUpdateHandler = { [weak self] s in
            switch s {
            case .ready:
                // Offering one suite doesn't stop the other side negotiating a weaker one (checked with
                // scripts/check-call-tls.swift), so anything without forward secrecy is dropped before any data.
                guard let self, self.negotiatedSuite == CallService.cipherSuite else {
                    CallLog.log.error("call dropped: weaker TLS suite negotiated")
                    status(.failed); self?.close(); return
                }
                status(.ready); self.receive()
            case .failed(let e), .waiting(let e):
                CallLog.log.info("call connection refused or failed: \(String(describing: e), privacy: .public)")
                status(.failed); self?.close()
            case .cancelled: status(.closed); self?.continuation.finish()
            default: break
            }
        }
        connection.start(queue: queue)
    }

    var negotiatedSuite: UInt16 {
        (connection.metadata(definition: NWProtocolTLS.definition) as? NWProtocolTLS.Metadata)
            .map { sec_protocol_metadata_get_negotiated_tls_ciphersuite($0.securityProtocolMetadata).rawValue } ?? 0
    }

    func send(_ frame: CallFrame) {
        connection.send(content: frame.encoded(), completion: .idempotent)
    }

    func close() {
        queue.async { [self] in
            guard !closed else { return }
            closed = true
            continuation.finish()
            connection.cancel()
        }
    }

    private func receive() {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { [weak self] data, _, isComplete, error in
            guard let self else { return }
            if let data { self.buffer.append(data) }
            do {
                for f in try CallFrame.decode(from: &self.buffer) { self.continuation.yield(f) }
            } catch {
                self.close()                         // malformed input ends the call
                return
            }
            if isComplete || error != nil { self.close() } else { self.receive() }
        }
    }
}

/// 16 kHz mono Int16 PCM, the wire format, to and from `AVAudioPCMBuffer`.
enum CallPCM {
    static let format = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: CallAudioFormat.sampleRate,
                                      channels: 1, interleaved: true)!

    static func data(_ b: AVAudioPCMBuffer) -> Data {
        guard let p = b.int16ChannelData else { return Data() }
        return Data(bytes: p[0], count: Int(b.frameLength) * 2)
    }

    static func buffer(_ d: Data) -> AVAudioPCMBuffer? {
        let frames = AVAudioFrameCount(d.count / 2)
        guard frames > 0, let b = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames), let p = b.int16ChannelData else { return nil }
        b.frameLength = frames
        d.withUnsafeBytes { raw in raw.copyBytes(to: UnsafeMutableRawBufferPointer(start: p[0], count: d.count)) }
        return b
    }

    /// Loudness 0…1 of a wire frame (for end-of-speech detection and barge-in).
    static func rms(_ d: Data) -> Float {
        let n = d.count / 2
        guard n > 0 else { return 0 }
        let sum: Double = d.withUnsafeBytes { raw in
            raw.bindMemory(to: Int16.self).reduce(0.0) { s, v in let x = Double(Int16(littleEndian: v)) / 32_768; return s + x * x }
        }
        return Float((sum / Double(n)).squareRoot())
    }
}

/// Converts audio between formats (sample rate, sample type), one buffer at a time.
final class CallResampler: @unchecked Sendable {
    let converter: AVAudioConverter
    let target: AVAudioFormat

    init?(from source: AVAudioFormat, to target: AVAudioFormat) {
        guard let c = AVAudioConverter(from: source, to: target) else { return nil }
        converter = c; self.target = target
    }

    func convert(_ buffer: AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
        let ratio = target.sampleRate / buffer.format.sampleRate
        let capacity = AVAudioFrameCount((Double(buffer.frameLength) * ratio).rounded(.up)) + 16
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

/// Resumes a continuation once, whatever calls it first.
final class OnceFlag: @unchecked Sendable {
    private let lock = NSLock(); private var done = false
    func set() -> Bool { lock.withLock { if done { return false }; done = true; return true } }
    var isSet: Bool { lock.withLock { done } }
}
