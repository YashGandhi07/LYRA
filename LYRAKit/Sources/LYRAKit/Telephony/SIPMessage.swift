import Foundation

// SIP (RFC 3261) messages for LYRA's planned telephone line. Pure and bounded: everything from the network is
// untrusted, so parsing refuses oversized, malformed or inconsistent messages instead of guessing.

public struct SIPMessage: Sendable, Equatable {
    public enum StartLine: Sendable, Equatable {
        case request(method: String, uri: String)
        case response(code: Int, reason: String)
    }

    public struct Header: Sendable, Equatable {
        public var name: String
        public var value: String
        public init(_ name: String, _ value: String) { self.name = name; self.value = value }
    }

    public enum ParseError: Error, Equatable, Sendable {
        case tooLarge, malformedStartLine, malformedHeader, tooManyHeaders, badContentLength, incomplete
    }

    public static let maxSize = 16_384
    public static let maxHeaders = 64

    public var start: StartLine
    public var headers: [Header]
    public var body: Data

    public init(_ start: StartLine, headers: [Header] = [], body: Data = Data()) {
        self.start = start; self.headers = headers; self.body = body
    }

    /// RFC 3261 §7.3.3 compact header forms.
    static let compact: [String: String] = [
        "i": "call-id", "m": "contact", "f": "from", "t": "to", "v": "via", "l": "content-length",
        "c": "content-type", "k": "supported", "e": "content-encoding", "s": "subject",
    ]

    static func canonical(_ name: String) -> String {
        let n = name.lowercased()
        return compact[n] ?? n
    }

    public func header(_ name: String) -> String? {
        let key = Self.canonical(name)
        return headers.first { Self.canonical($0.name) == key }?.value
    }

    public func allHeaders(_ name: String) -> [String] {
        let key = Self.canonical(name)
        return headers.filter { Self.canonical($0.name) == key }.map(\.value)
    }

    public mutating func set(_ name: String, _ value: String) {
        let key = Self.canonical(name)
        headers.removeAll { Self.canonical($0.name) == key }
        headers.append(Header(name, value))
    }

    public var method: String? { if case .request(let m, _) = start { m } else { nil } }
    public var statusCode: Int? { if case .response(let c, _) = start { c } else { nil } }
    public var callID: String? { header("Call-ID") }

    /// CSeq number and method.
    public var cseq: (number: Int, method: String)? {
        guard let parts = header("CSeq")?.split(separator: " ", omittingEmptySubsequences: true), parts.count == 2,
              let n = Int(parts[0]) else { return nil }
        return (n, String(parts[1]))
    }

    /// Serializes with a correct Content-Length. Header values have CR and LF removed so nothing can be injected.
    public func encoded() -> Data {
        var text: String
        switch start {
        case .request(let m, let uri): text = "\(m) \(Self.clean(uri)) SIP/2.0\r\n"
        case .response(let c, let r): text = "SIP/2.0 \(c) \(Self.clean(r))\r\n"
        }
        for h in headers where Self.canonical(h.name) != "content-length" {
            text += "\(Self.clean(h.name)): \(Self.clean(h.value))\r\n"
        }
        text += "Content-Length: \(body.count)\r\n\r\n"
        return Data(text.utf8) + body
    }

    static func clean(_ s: String) -> String { s.replacingOccurrences(of: "\r", with: "").replacingOccurrences(of: "\n", with: "") }

    /// Parses one complete message.
    public static func parse(_ data: Data) throws(ParseError) -> SIPMessage {
        var buffer = data
        let messages = try split(from: &buffer)
        guard messages.count == 1, buffer.isEmpty else { throw messages.isEmpty ? .incomplete : .badContentLength }
        return messages[0]
    }

    /// Takes as many complete messages as `buffer` holds from a stream (TLS over TCP), leaving a partial one.
    public static func split(from buffer: inout Data) throws(ParseError) -> [SIPMessage] {
        var out: [SIPMessage] = []
        let separator = Data("\r\n\r\n".utf8)
        while !buffer.isEmpty {
            // Keep-alive CRLFs between messages (RFC 5626) are skipped.
            while buffer.starts(with: Data("\r\n".utf8)) { buffer = Data(buffer.dropFirst(2)) }
            if buffer.isEmpty { break }
            guard let end = buffer.range(of: separator) else {
                if buffer.count > maxSize { throw .tooLarge }
                break
            }
            let head = buffer[buffer.startIndex..<end.lowerBound]
            guard let text = String(data: head, encoding: .utf8) else { throw .malformedHeader }
            var lines = text.components(separatedBy: "\r\n")
            let first = lines.removeFirst()
            let start = try startLine(first)
            guard lines.count <= maxHeaders else { throw .tooManyHeaders }
            var headers: [Header] = []
            for line in lines {
                guard let colon = line.firstIndex(of: ":"), colon != line.startIndex,
                      !line.hasPrefix(" "), !line.hasPrefix("\t") else { throw .malformedHeader }   // no folding
                let name = line[..<colon].trimmingCharacters(in: .whitespaces)
                guard name.allSatisfy({ $0.isLetter || $0.isNumber || "-_.!%*+`'~".contains($0) }) else { throw .malformedHeader }
                headers.append(Header(name, line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)))
            }
            let lengths = headers.filter { canonical($0.name) == "content-length" }.map(\.value)
            guard lengths.count <= 1 else { throw .badContentLength }
            let length: Int
            if let l = lengths.first { guard let n = Int(l), n >= 0 else { throw .badContentLength }; length = n } else { length = 0 }
            let bodyStart = end.upperBound
            let total = bodyStart - buffer.startIndex + length
            guard total <= maxSize else { throw .tooLarge }
            guard buffer.count >= total else { break }                              // wait for the rest
            let body = Data(buffer[bodyStart..<(bodyStart + length)])
            out.append(SIPMessage(start, headers: headers.filter { canonical($0.name) != "content-length" }, body: body))
            buffer = Data(buffer.dropFirst(total))
        }
        return out
    }

    static func startLine(_ line: String) throws(ParseError) -> StartLine {
        let parts = line.split(separator: " ", maxSplits: 2, omittingEmptySubsequences: false).map(String.init)
        guard parts.count == 3 else { throw .malformedStartLine }
        if parts[0] == "SIP/2.0" {
            guard let code = Int(parts[1]), (100...699).contains(code), parts[1].count == 3 else { throw .malformedStartLine }
            return .response(code: code, reason: parts[2])
        }
        guard parts[2] == "SIP/2.0", !parts[0].isEmpty, parts[0].allSatisfy({ $0.isUppercase && $0.isASCII }),
              parts[1].hasPrefix("sip:") || parts[1].hasPrefix("sips:") || parts[1].hasPrefix("tel:") else { throw .malformedStartLine }
        return .request(method: parts[0], uri: parts[1])
    }

    /// The `tag` parameter of a From or To header value.
    public static func tag(in value: String) -> String? { parameter("tag", in: value) }

    public static func parameter(_ name: String, in value: String) -> String? {
        for part in value.split(separator: ";").dropFirst() {
            let kv = part.split(separator: "=", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            if kv.count == 2, kv[0].lowercased() == name { return kv[1] }
        }
        return nil
    }

    /// The user part of a SIP or tel URI inside a header such as From: "LYRA" <sip:+14165550100@host>;tag=1.
    public static func user(in value: String) -> String? {
        var v = value
        if let l = v.firstIndex(of: "<"), let r = v[l...].firstIndex(of: ">") { v = String(v[v.index(after: l)..<r]) }
        for scheme in ["sips:", "sip:", "tel:"] where v.hasPrefix(scheme) {
            let rest = v.dropFirst(scheme.count)
            let user = rest.split(whereSeparator: { "@;?".contains($0) }).first.map(String.init)
            return user
        }
        return nil
    }
}
