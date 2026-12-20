import CommonCrypto
import CryptoKit
import Foundation

// SRTP (RFC 3711) with the AES_CM_128_HMAC_SHA1_80 suite, and SDES key exchange (RFC 4568).
//
// What this protects: the audio between the Mac and the carrier, so nobody on the internet path can listen to it
// or inject audio. What it doesn't: the carrier decrypts it, and the public telephone network beyond the carrier
// carries ordinary unencrypted audio. A phone call to LYRA is therefore never end-to-end encrypted.
//
// SDES keys travel inside the SIP messages, so they are only as private as the signaling: LYRA sends SIP over TLS
// only, and refuses any SRTP setup offered over anything else.

/// AES-128 in counter mode as RFC 3711 uses it. Apple's CommonCrypto does the block encryption; no third-party code.
enum AESCounterMode {
    static func keystream(key: [UInt8], iv: [UInt8], length: Int) -> [UInt8] {
        precondition(key.count == 16 && iv.count == 16)
        let blocks = (length + 15) / 16
        var counters = [UInt8](repeating: 0, count: blocks * 16)
        for b in 0..<blocks {
            var block = iv, carry = b, i = 15
            while carry > 0, i >= 0 {                       // iv + b as a 128-bit big-endian number
                let sum = Int(block[i]) + (carry & 0xFF)
                block[i] = UInt8(sum & 0xFF)
                carry = (carry >> 8) + (sum >> 8)
                i -= 1
            }
            counters.replaceSubrange(b * 16..<(b + 1) * 16, with: block)
        }
        var out = [UInt8](repeating: 0, count: counters.count)
        var moved = 0
        let status = CCCrypt(CCOperation(kCCEncrypt), CCAlgorithm(kCCAlgorithmAES), CCOptions(kCCOptionECBMode),
                             key, key.count, nil, counters, counters.count, &out, out.count, &moved)
        precondition(status == CCCryptorStatus(kCCSuccess) && moved == counters.count, "AES failed with a valid key")
        return Array(out.prefix(length))
    }
}

/// An SRTP master key and salt. Never printed.
public struct SRTPMasterKey: Sendable, Equatable, CustomStringConvertible {
    public static let keyLength = 16, saltLength = 14
    let key: [UInt8]
    let salt: [UInt8]

    public init?(key: [UInt8], salt: [UInt8]) {
        guard key.count == Self.keyLength, salt.count == Self.saltLength else { return nil }
        self.key = key; self.salt = salt
    }

    /// The SDES `inline:` value: base64 of key then salt (30 bytes).
    public init?(inline: String) {
        guard inline.count == 40, let d = Data(base64Encoded: inline), d.count == 30 else { return nil }
        self.init(key: Array(d.prefix(16)), salt: Array(d.suffix(14)))
    }

    public var inline: String { Data(key + salt).base64EncodedString() }

    /// A fresh key for one call. `SIPRandom.system` uses the system's cryptographic random generator.
    static func make(_ random: SIPRandom) -> SRTPMasterKey {
        var bytes: [UInt8] = []
        while bytes.count < 30 { withUnsafeBytes(of: random.next()) { bytes.append(contentsOf: $0) } }
        return SRTPMasterKey(key: Array(bytes[0..<16]), salt: Array(bytes[16..<30]))!
    }

    public var description: String { "SRTPMasterKey(redacted)" }
}

/// Session keys derived from a master key (RFC 3711 §4.3, key derivation rate 0).
struct SRTPSessionKeys: Sendable {
    let cipher: [UInt8], auth: [UInt8], salt: [UInt8]

    init(_ master: SRTPMasterKey) {
        cipher = Self.derive(master, label: 0, length: 16)
        auth = Self.derive(master, label: 1, length: 20)
        salt = Self.derive(master, label: 2, length: 14)
    }

    static func derive(_ m: SRTPMasterKey, label: UInt8, length: Int) -> [UInt8] {
        var x = m.salt + [0, 0]
        x[7] ^= label                                       // key_id = label || r (r = 0), right-aligned in the salt
        return AESCounterMode.keystream(key: m.key, iv: x, length: length)
    }
}

/// One direction of an SRTP stream: protect what LYRA sends, or check and decrypt what the carrier sends.
public struct SRTPContext: Sendable {
    public enum Failure: Error, Equatable, Sendable { case tooShort, malformed, authentication, replay, tooManyStreams }
    public static let tagLength = 10
    public static let replayWindow: UInt64 = 64
    static let maxStreams = 4

    private struct StreamState: Sendable { var roc: UInt32 = 0; var lastSeq: UInt16?; var highest: UInt64?; var window: UInt64 = 0 }

    private let keys: SRTPSessionKeys
    private var streams: [UInt32: StreamState] = [:]

    public init(_ master: SRTPMasterKey) { keys = SRTPSessionKeys(master) }

    // MARK: Sending

    public mutating func protect(_ packet: RTPPacket) -> Data {
        var s = streams[packet.ssrc] ?? StreamState()
        if let last = s.lastSeq, packet.sequence < last, last &- packet.sequence > 0x8000 { s.roc &+= 1 }   // wrapped
        s.lastSeq = packet.sequence
        streams[packet.ssrc] = s
        let index = UInt64(s.roc) << 16 | UInt64(packet.sequence)
        var bytes = [UInt8](packet.encoded())               // 12-byte header: LYRA sends no CSRCs or extensions
        crypt(&bytes, from: 12, ssrc: packet.ssrc, index: index)
        return Data(bytes + tag(bytes, roc: s.roc))
    }

    // MARK: Receiving

    /// Authenticates first, then checks for replays, then decrypts. Anything that fails changes no state.
    public mutating func unprotect(_ data: Data) throws(Failure) -> RTPPacket {
        let b = [UInt8](data)
        guard b.count >= 12 + Self.tagLength else { throw .tooShort }
        guard b[0] >> 6 == 2 else { throw .malformed }
        let body = Array(b[..<(b.count - Self.tagLength)])
        guard let headerLength = Self.headerLength(body) else { throw .malformed }
        let seq = UInt16(b[2]) << 8 | UInt16(b[3])
        let ssrc = UInt32(b[8]) << 24 | UInt32(b[9]) << 16 | UInt32(b[10]) << 8 | UInt32(b[11])

        let known = streams[ssrc]
        guard known != nil || streams.count < Self.maxStreams else { throw .tooManyStreams }
        var s = known ?? StreamState()

        // Guess the rollover counter from the sequence number (RFC 3711 §3.3.1).
        var v = s.roc
        if let sl = s.lastSeq {
            if sl < 0x8000 {
                if Int(seq) - Int(sl) > 0x8000 { guard s.roc > 0 else { throw .replay }; v = s.roc - 1 }
            } else if Int(sl) - 0x8000 > Int(seq) {
                v = s.roc &+ 1
            }
        }
        let index = UInt64(v) << 16 | UInt64(seq)
        if let h = s.highest, index <= h {
            let delta = h - index
            guard delta < Self.replayWindow, s.window & (1 << delta) == 0 else { throw .replay }
        }
        guard Self.constantTimeEqual(tag(body, roc: v), Array(b.suffix(Self.tagLength))) else { throw .authentication }

        var plain = body
        crypt(&plain, from: headerLength, ssrc: ssrc, index: index)
        guard let packet = try? RTPPacket.parse(Data(plain)) else { throw .malformed }

        if let h = s.highest, index <= h {
            s.window |= 1 << (h - index)
        } else {
            let shift = s.highest.map { index - $0 } ?? 0
            s.window = shift >= Self.replayWindow ? 1 : (s.window << shift) | 1
            s.highest = index; s.roc = v; s.lastSeq = seq
        }
        streams[ssrc] = s
        return packet
    }

    // MARK: Internals

    static func headerLength(_ b: [UInt8]) -> Int? {
        var n = 12 + 4 * Int(b[0] & 0x0F)
        guard b.count >= n else { return nil }
        if b[0] & 0x10 != 0 {
            guard b.count >= n + 4 else { return nil }
            n += 4 + 4 * (Int(b[n + 2]) << 8 | Int(b[n + 3]))
            guard b.count >= n else { return nil }
        }
        return n
    }

    private func crypt(_ bytes: inout [UInt8], from start: Int, ssrc: UInt32, index: UInt64) {
        guard bytes.count > start else { return }
        var iv = keys.salt + [0, 0]
        for i in 0..<4 { iv[4 + i] ^= UInt8(truncatingIfNeeded: ssrc >> (24 - 8 * i)) }
        for i in 0..<6 { iv[8 + i] ^= UInt8(truncatingIfNeeded: index >> (40 - 8 * i)) }
        let ks = AESCounterMode.keystream(key: keys.cipher, iv: iv, length: bytes.count - start)
        for i in start..<bytes.count { bytes[i] ^= ks[i - start] }
    }

    private func tag(_ authenticated: [UInt8], roc: UInt32) -> [UInt8] {
        var m = authenticated
        withUnsafeBytes(of: roc.bigEndian) { m.append(contentsOf: $0) }
        let mac = HMAC<Insecure.SHA1>.authenticationCode(for: m, using: SymmetricKey(data: keys.auth))
        return Array(Array(mac).prefix(Self.tagLength))
    }

    static func constantTimeEqual(_ a: [UInt8], _ b: [UInt8]) -> Bool {
        guard a.count == b.count else { return false }
        var d: UInt8 = 0
        for i in a.indices { d |= a[i] ^ b[i] }
        return d == 0
    }
}

/// An SDP `a=crypto:` line (RFC 4568). Only AES_CM_128_HMAC_SHA1_80 with one inline key, no MKI and no session
/// parameters is accepted: anything else (unencrypted SRTP, a different key derivation rate) is refused rather than
/// partly honoured.
public struct SDESCrypto: Sendable, Equatable {
    public static let supportedSuite = "AES_CM_128_HMAC_SHA1_80"
    public var tag: Int
    public var key: SRTPMasterKey

    public init(tag: Int, key: SRTPMasterKey) { self.tag = tag; self.key = key }

    /// `value` is what follows `a=crypto:`.
    public static func parse(_ value: String) -> SDESCrypto? {
        let f = value.split(separator: " ", omittingEmptySubsequences: true)
        guard f.count == 3, let tag = Int(f[0]), (0...999_999_999).contains(tag), f[1] == supportedSuite,
              f[2].hasPrefix("inline:") else { return nil }
        let parts = f[2].dropFirst("inline:".count).split(separator: "|", omittingEmptySubsequences: false)
        guard (1...2).contains(parts.count), let key = SRTPMasterKey(inline: String(parts[0])) else { return nil }
        if parts.count == 2 {                                // a lifetime is fine; an MKI (has ":") is not supported
            let life = parts[1]
            guard !life.contains(":"), life.hasPrefix("2^") ? Int(life.dropFirst(2)).map({ (1...48).contains($0) }) == true
                                                            : UInt64(life) != nil else { return nil }
        }
        return SDESCrypto(tag: tag, key: key)
    }

    public var attribute: String { "\(tag) \(Self.supportedSuite) inline:\(key.inline)" }
}
