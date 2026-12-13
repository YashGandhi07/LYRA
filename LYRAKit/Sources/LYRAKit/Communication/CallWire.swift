import CryptoKit
import Foundation

// Pairing and the wire format for LYRA calls. Transport (Network.framework, TLS with this pre-shared key) lives in
// the app; this file only creates and checks keys and turns frames into bytes and back.

/// The secret shared by the user's iPhone and their LYRA endpoint. 100 random bits, shown once on the endpoint as
/// a code like `K7Q2M-4XPAD-9WN3F-TR6BE` and typed on the iPhone. It becomes the TLS pre-shared key, so only paired
/// devices can connect and every call is encrypted. Stored in the Keychain by the app, never in the repository.
public struct PairingCode: Sendable, Equatable {
    static let alphabet = Array("ABCDEFGHJKMNPQRSTUVWXYZ23456789")   // no 0/O, 1/I/L: easy to read aloud and type
    public static let length = 20                                       // 20 × log2(31) ≈ 99 bits

    public let code: String

    public static func random() -> PairingCode {
        var g = SystemRandomNumberGenerator()
        return PairingCode(validated: String((0..<length).map { _ in alphabet.randomElement(using: &g)! }))
    }

    private init(validated: String) { code = validated }

    /// Accepts what the user typed: any case, with or without dashes and spaces. Nil if it isn't a valid code.
    public init?(typed: String) {
        let c = typed.uppercased().filter { !$0.isWhitespace && $0 != "-" }
        guard c.count == Self.length, c.allSatisfy({ Self.alphabet.contains($0) }) else { return nil }
        code = c
    }

    /// Grouped for display: `K7Q2M-4XPAD-9WN3F-TR6BE`.
    public var display: String {
        stride(from: 0, to: code.count, by: 5).map { i in
            String(code[code.index(code.startIndex, offsetBy: i)..<code.index(code.startIndex, offsetBy: min(i + 5, code.count))])
        }.joined(separator: "-")
    }

    /// The 256-bit TLS pre-shared key, derived with HKDF so the typed code is never used directly as a key.
    public var preSharedKey: SymmetricKey {
        HKDF<SHA256>.deriveKey(inputKeyMaterial: SymmetricKey(data: Data(code.utf8)),
                               salt: Data("LYRA call pairing v1".utf8), info: Data("tls-psk".utf8), outputByteCount: 32)
    }

    /// A public, non-secret name for the key, so each side can tell which pairing the other means.
    public var keyIdentity: String {
        let digest = SHA256.hash(data: preSharedKey.withUnsafeBytes { Data($0) } + Data("identity".utf8))
        return "lyra-" + digest.prefix(6).map { String(format: "%02x", $0) }.joined()
    }
}

/// Audio on the wire: 16 kHz, mono, 16-bit little-endian PCM, in 20 ms frames. Uncompressed is fine on a local
/// network (256 kbit/s) and avoids a codec dependency.
public enum CallAudioFormat {
    public static let sampleRate = 16_000.0
    public static let frameDuration = 0.02
    public static let bytesPerFrame = Int(sampleRate * frameDuration) * 2   // 640
}

public enum CallFrame: Sendable, Equatable {
    public enum Control: UInt8, Sendable { case hangUp = 1, bargeIn = 2, speakingStarted = 3, speakingEnded = 4 }

    case hello(version: UInt8, role: CallDirection, name: String)
    case audio(sequence: UInt32, pcm: Data)
    case caption(String)                 // what LYRA is saying, for the on-screen caption; never stored
    case control(Control)
    /// Sent by the iPhone first when the user calls because LYRA asked them to; only the kind, never details.
    case purpose(CallReason.Kind)
    /// iPhone → Mac: "ring my phone about this". Only the kind, urgency and an opaque item key (a hash), never details.
    /// The Mac runs its own calling policy before anything rings.
    case phoneMe(CallReason)
    /// Mac → iPhone: whether a phone call was placed (if not, the iPhone falls back to its notification).
    case phoneMeResult(placed: Bool)

    public static let protocolVersion: UInt8 = 2
    public static let maxPayload = 16_384
    static let headerSize = 5

    public enum DecodeError: Error, Equatable, Sendable { case unknownType(UInt8), tooLarge(Int), malformed }

    public func encoded() -> Data {
        var payload = Data(), type: UInt8
        switch self {
        case .hello(let v, let role, let name):
            type = 1
            payload.append(v)
            payload.append(role == .toLYRA ? 0 : 1)
            payload.append(Data(String(UserName.normalized(name, limit: 60)).utf8))
        case .audio(let seq, let pcm):
            type = 2
            withUnsafeBytes(of: seq.bigEndian) { payload.append(contentsOf: $0) }
            payload.append(pcm.prefix(Self.maxPayload - 4))
        case .caption(let text):
            type = 3
            payload.append(Data(String(text.prefix(1_000)).utf8))
        case .control(let c):
            type = 4
            payload.append(c.rawValue)
        case .purpose(let k):
            type = 5
            payload.append(Data(k.rawValue.utf8))
        case .phoneMe(let r):
            type = 6
            payload.append(Data("\(r.kind.rawValue)|\(r.urgency.rawValue)|\(r.key)".utf8))
        case .phoneMeResult(let placed):
            type = 7
            payload.append(placed ? 1 : 0)
        }
        var out = Data([type])
        withUnsafeBytes(of: UInt32(payload.count).bigEndian) { out.append(contentsOf: $0) }
        return out + payload
    }

    /// Decodes as many whole frames as `buffer` holds and removes them from it; a partial frame stays for later.
    /// Anything malformed throws, and the caller ends the call.
    public static func decode(from buffer: inout Data) throws(DecodeError) -> [CallFrame] {
        var frames: [CallFrame] = []
        while buffer.count >= headerSize {
            let base = buffer.startIndex
            let type = buffer[base]
            let length = Int(buffer[base + 1]) << 24 | Int(buffer[base + 2]) << 16 | Int(buffer[base + 3]) << 8 | Int(buffer[base + 4])
            guard length <= maxPayload else { throw .tooLarge(length) }
            guard buffer.count >= headerSize + length else { break }
            let payload = Data(buffer[(base + headerSize)..<(base + headerSize + length)])
            buffer = Data(buffer.dropFirst(headerSize + length))
            frames.append(try frame(type, payload))
        }
        return frames
    }

    private static func frame(_ type: UInt8, _ p: Data) throws(DecodeError) -> CallFrame {
        switch type {
        case 1:
            guard p.count >= 2, p[p.startIndex + 1] <= 1, let name = String(data: p.dropFirst(2), encoding: .utf8) else { throw .malformed }
            return .hello(version: p[p.startIndex], role: p[p.startIndex + 1] == 0 ? .toLYRA : .fromLYRA, name: UserName.normalized(name, limit: 60))
        case 2:
            guard p.count >= 4, (p.count - 4) % 2 == 0 else { throw .malformed }
            let seq = p.prefix(4).reduce(UInt32(0)) { $0 << 8 | UInt32($1) }
            return .audio(sequence: seq, pcm: Data(p.dropFirst(4)))
        case 3:
            guard let s = String(data: p, encoding: .utf8) else { throw .malformed }
            return .caption(s)
        case 4:
            guard p.count == 1, let c = Control(rawValue: p[p.startIndex]) else { throw .malformed }
            return .control(c)
        case 5:
            guard let raw = String(data: p, encoding: .utf8), let k = CallReason.Kind(rawValue: raw) else { throw .malformed }
            return .purpose(k)
        case 6:
            guard p.count <= 128, let raw = String(data: p, encoding: .utf8) else { throw .malformed }
            let f = raw.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
            guard f.count == 3, let k = CallReason.Kind(rawValue: f[0]), let u = Int(f[1]).flatMap(Urgency.init(rawValue:)),
                  (8...64).contains(f[2].count), f[2].allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") })
            else { throw .malformed }
            return .phoneMe(CallReason(kind: k, urgency: u, key: f[2]))
        case 7:
            guard p.count == 1, p[p.startIndex] <= 1 else { throw .malformed }
            return .phoneMeResult(placed: p[p.startIndex] == 1)
        default:
            throw .unknownType(type)
        }
    }
}

/// Reorders and paces incoming audio frames. Late frames are dropped rather than played out of order; a gap is
/// filled with silence so speech keeps its timing.
public struct JitterBuffer: Sendable {
    public static let maxFrames = 25          // 0.5 s
    private var frames: [UInt32: Data] = [:]
    private var nextSequence: UInt32?
    public init() {}

    /// Frames waiting to be played.
    public var count: Int { frames.count }

    public mutating func insert(sequence: UInt32, pcm: Data) {
        if let n = nextSequence, sequence < n { return }               // too late
        frames[sequence] = pcm
        if frames.count > Self.maxFrames, let oldest = frames.keys.min() {   // overrun: skip ahead
            frames.removeValue(forKey: oldest)
            nextSequence = frames.keys.min()
        }
    }

    /// The next frame to play, silence for a missing one, or nil when nothing is buffered.
    public mutating func pop() -> Data? {
        guard !frames.isEmpty else { return nil }
        let n = nextSequence ?? frames.keys.min()!
        nextSequence = n &+ 1
        return frames.removeValue(forKey: n) ?? Data(count: CallAudioFormat.bytesPerFrame)
    }
}


/// Limits failed connection attempts to the Mac endpoint, so a device on the network that doesn't have the
/// pairing key can't keep it busy. Pure and clock-injected so it can be tested.
public struct HandshakeThrottle: Sendable {
    public static let maxFailures = 5
    public static let window: Duration = .seconds(60)
    public static let cooldown: Duration = .seconds(120)

    private var failures: [ContinuousClock.Instant] = []
    private var blockedUntil: ContinuousClock.Instant?

    public init() {}

    /// Whether a new connection may try to authenticate now.
    public func allows(at now: ContinuousClock.Instant) -> Bool {
        guard let until = blockedUntil else { return true }
        return now >= until
    }

    /// Records a failed handshake; after `maxFailures` inside `window`, refuses everyone for `cooldown`.
    public mutating func recordFailure(at now: ContinuousClock.Instant) {
        failures = failures.filter { now - $0 < Self.window } + [now]
        if failures.count >= Self.maxFailures { blockedUntil = now + Self.cooldown; failures = [] }
    }

    /// A paired device got in: start counting afresh.
    public mutating func recordSuccess() { failures = []; blockedUntil = nil }
}
