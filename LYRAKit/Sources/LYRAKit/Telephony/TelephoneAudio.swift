import Foundation

/// G.711 μ-law (PCMU), the codec every telephone carrier supports: 8 kHz, 8 bits a sample, 64 kbit/s.
public enum MuLaw {
    private static let bias = 0x84, clip = 32_635

    public static func encode(_ sample: Int16) -> UInt8 {
        var s = Int(sample)
        let sign = s < 0 ? 0x80 : 0
        if s < 0 { s = -s }
        s = min(s, clip) + bias
        var exponent = 7, mask = 0x4000
        while exponent > 0 && (s & mask) == 0 { exponent -= 1; mask >>= 1 }
        let mantissa = (s >> (exponent + 3)) & 0x0F
        return UInt8(~(sign | (exponent << 4) | mantissa) & 0xFF)
    }

    public static func decode(_ byte: UInt8) -> Int16 {
        let u = Int(~byte & 0xFF)
        let exponent = (u >> 4) & 0x07, mantissa = u & 0x0F
        let magnitude = (((mantissa << 3) + bias) << exponent) - bias
        return Int16(u & 0x80 != 0 ? -magnitude : magnitude)
    }

    public static func encode(_ samples: [Int16]) -> Data { Data(samples.map(encode)) }
    public static func decode(_ data: Data) -> [Int16] { data.map(decode) }
}

/// Converts between LYRA's 16 kHz call audio and 8 kHz telephone audio.
public enum TelephoneResampler {
    /// 16 kHz → 8 kHz: a short low-pass (1-2-1) then every second sample, which keeps speech up to about 3.4 kHz
    /// as telephones do and avoids aliasing.
    public static func downsample(_ x: [Int16]) -> [Int16] {
        guard !x.isEmpty else { return [] }
        return stride(from: 0, to: x.count, by: 2).map { i in
            let a = Int(x[max(i - 1, 0)]), b = Int(x[i]), c = Int(x[min(i + 1, x.count - 1)])
            return Int16(clamping: (a + 2 * b + c) / 4)
        }
    }

    /// 8 kHz → 16 kHz by linear interpolation.
    public static func upsample(_ x: [Int16]) -> [Int16] {
        var out: [Int16] = []
        out.reserveCapacity(x.count * 2)
        for i in x.indices {
            out.append(x[i])
            let next = i + 1 < x.count ? Int(x[i + 1]) : Int(x[i])
            out.append(Int16(clamping: (Int(x[i]) + next) / 2))
        }
        return out
    }
}

/// An RTP packet (RFC 3550) carrying 20 ms of μ-law audio (160 bytes).
public struct RTPPacket: Sendable, Equatable {
    public var payloadType: UInt8
    public var marker: Bool
    public var sequence: UInt16
    public var timestamp: UInt32
    public var ssrc: UInt32
    public var payload: Data

    public static let pcmu: UInt8 = 0
    public static let samplesPerPacket: UInt32 = 160

    public init(payloadType: UInt8 = RTPPacket.pcmu, marker: Bool = false, sequence: UInt16, timestamp: UInt32, ssrc: UInt32, payload: Data) {
        self.payloadType = payloadType; self.marker = marker; self.sequence = sequence
        self.timestamp = timestamp; self.ssrc = ssrc; self.payload = payload
    }

    public enum ParseError: Error, Equatable, Sendable { case tooShort, badVersion, badPadding }

    public func encoded() -> Data {
        var d = Data([0x80, (marker ? 0x80 : 0) | (payloadType & 0x7F)])
        withUnsafeBytes(of: sequence.bigEndian) { d.append(contentsOf: $0) }
        withUnsafeBytes(of: timestamp.bigEndian) { d.append(contentsOf: $0) }
        withUnsafeBytes(of: ssrc.bigEndian) { d.append(contentsOf: $0) }
        return d + payload
    }

    public static func parse(_ d: Data) throws(ParseError) -> RTPPacket {
        let b = [UInt8](d)
        guard b.count >= 12 else { throw .tooShort }
        guard b[0] >> 6 == 2 else { throw .badVersion }
        let csrcCount = Int(b[0] & 0x0F)
        var offset = 12 + 4 * csrcCount
        guard b.count >= offset else { throw .tooShort }
        if b[0] & 0x10 != 0 {                                         // header extension
            guard b.count >= offset + 4 else { throw .tooShort }
            offset += 4 + 4 * (Int(b[offset + 2]) << 8 | Int(b[offset + 3]))
            guard b.count >= offset else { throw .tooShort }
        }
        var end = b.count
        if b[0] & 0x20 != 0 {                                         // padding
            let pad = Int(b[b.count - 1])
            guard pad > 0, pad <= end - offset else { throw .badPadding }
            end -= pad
        }
        func u16(_ i: Int) -> UInt16 { UInt16(b[i]) << 8 | UInt16(b[i + 1]) }
        func u32(_ i: Int) -> UInt32 { UInt32(b[i]) << 24 | UInt32(b[i + 1]) << 16 | UInt32(b[i + 2]) << 8 | UInt32(b[i + 3]) }
        return RTPPacket(payloadType: b[1] & 0x7F, marker: b[1] & 0x80 != 0, sequence: u16(2), timestamp: u32(4), ssrc: u32(8),
                         payload: Data(b[offset..<end]))
    }
}

/// SDP offer and answer (RFC 4566, RFC 3264), audio only, μ-law plus DTMF events. `secure` means RTP/SAVP: SRTP
/// with the keys in `crypto` (SDES). Only the first audio stream is read.
public struct SDPSession: Sendable, Equatable {
    public var address: String
    public var port: Int
    public var payloadTypes: [Int]
    public var secure: Bool
    public var crypto: [SDESCrypto]               // only lines LYRA supports; others are ignored

    public init(address: String, port: Int, payloadTypes: [Int] = [0, 101], secure: Bool = false, crypto: [SDESCrypto] = []) {
        self.address = address; self.port = port; self.payloadTypes = payloadTypes; self.secure = secure; self.crypto = crypto
    }

    public func encoded(sessionID: UInt64) -> Data {
        let profile = secure ? "RTP/SAVP" : "RTP/AVP"
        var lines = [
            "v=0", "o=lyra \(sessionID) \(sessionID) IN IP4 \(address)", "s=LYRA", "c=IN IP4 \(address)", "t=0 0",
            "m=audio \(port) \(profile) \(payloadTypes.map(String.init).joined(separator: " "))",
            "a=rtpmap:0 PCMU/8000", "a=rtpmap:101 telephone-event/8000", "a=fmtp:101 0-15", "a=ptime:20", "a=sendrecv",
        ]
        if secure { lines += crypto.map { "a=crypto:\($0.attribute)" } }
        return Data((lines.joined(separator: "\r\n") + "\r\n").utf8)
    }

    /// Reads the first audio stream. Returns nil for anything unusable.
    public static func parse(_ data: Data) -> SDPSession? {
        guard data.count <= 4_096, let text = String(data: data, encoding: .utf8) else { return nil }
        var sessionAddress: String?, mediaAddress: String?, port: Int?, types: [Int] = [], secure = false, inAudio = false
        var crypto: [SDESCrypto] = []
        for raw in text.split(whereSeparator: \.isNewline) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("m=") {
                if port != nil { break }                              // only the first audio stream
                let f = line.dropFirst(2).split(separator: " ")
                inAudio = f.first == "audio"
                guard inAudio, f.count >= 4, let p = Int(f[1]), (0...65_535).contains(p) else { continue }
                port = p; secure = f[2] == "RTP/SAVP"
                types = f.dropFirst(3).compactMap { Int($0) }
            } else if line.hasPrefix("c=IN IP4 ") {
                let a = String(line.dropFirst(9)).split(separator: "/").first.map(String.init)
                if inAudio { mediaAddress = a } else { sessionAddress = a }
            } else if inAudio, port != nil, line.hasPrefix("a=crypto:"), crypto.count < 8,
                      let c = SDESCrypto.parse(String(line.dropFirst("a=crypto:".count))) {
                crypto.append(c)
            }
        }
        guard let port, let address = mediaAddress ?? sessionAddress, !types.isEmpty else { return nil }
        return SDPSession(address: address, port: port, payloadTypes: types, secure: secure, crypto: secure ? crypto : [])
    }

    /// LYRA speaks only μ-law. Port 0 means the stream was refused.
    public var acceptsPCMU: Bool { port > 0 && payloadTypes.contains(0) }

    /// Usable SRTP: RTP/SAVP with a key LYRA supports.
    public var usableCrypto: SDESCrypto? { secure ? crypto.first : nil }
}
