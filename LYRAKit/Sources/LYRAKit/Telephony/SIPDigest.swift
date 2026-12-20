import CryptoKit
import Foundation

/// HTTP Digest authentication as used by SIP carriers (RFC 2617, RFC 7616, RFC 8760). The password is used only to
/// compute the response; it is never part of any message or description.
public struct DigestChallenge: Sendable, Equatable {
    public enum Algorithm: String, Sendable { case md5 = "MD5", sha256 = "SHA-256" }
    public var realm: String
    public var nonce: String
    public var opaque: String?
    public var algorithm: Algorithm
    public var qop: [String]
    public var stale: Bool

    /// Parses `Digest realm="…", nonce="…", …` from WWW-Authenticate or Proxy-Authenticate. Unknown algorithms
    /// are refused rather than downgraded.
    public static func parse(_ header: String) -> DigestChallenge? {
        let t = header.trimmingCharacters(in: .whitespaces)
        guard t.lowercased().hasPrefix("digest ") else { return nil }
        var params: [String: String] = [:]
        var rest = Substring(t.dropFirst(7))
        while !rest.isEmpty {
            rest = rest.drop(while: { $0 == " " || $0 == "," })
            guard let eq = rest.firstIndex(of: "=") else { break }
            let key = rest[..<eq].trimmingCharacters(in: .whitespaces).lowercased()
            rest = rest[rest.index(after: eq)...]
            var value = ""
            if rest.first == "\"" {
                rest = rest.dropFirst()
                guard let close = rest.firstIndex(of: "\"") else { return nil }
                value = String(rest[..<close]); rest = rest[rest.index(after: close)...]
            } else {
                let end = rest.firstIndex(of: ",") ?? rest.endIndex
                value = rest[..<end].trimmingCharacters(in: .whitespaces); rest = rest[end...]
            }
            params[key] = value
        }
        guard let realm = params["realm"], let nonce = params["nonce"], !nonce.isEmpty else { return nil }
        let algorithm: Algorithm
        switch (params["algorithm"] ?? "MD5").uppercased() {
        case "MD5": algorithm = .md5
        case "SHA-256": algorithm = .sha256
        default: return nil
        }
        let qop = (params["qop"] ?? "").split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        return DigestChallenge(realm: realm, nonce: nonce, opaque: params["opaque"], algorithm: algorithm, qop: qop,
                               stale: params["stale"]?.lowercased() == "true")
    }
}

public struct DigestCredentials: Sendable, CustomStringConvertible {
    public let username: String
    private let password: String
    public init(username: String, password: String) { self.username = username; self.password = password }
    public var description: String { "DigestCredentials(username: \(username), password: <hidden>)" }

    func hash(_ s: String, _ a: DigestChallenge.Algorithm) -> String {
        switch a {
        case .md5: Insecure.MD5.hash(data: Data(s.utf8)).map { String(format: "%02x", $0) }.joined()
        case .sha256: SHA256.hash(data: Data(s.utf8)).map { String(format: "%02x", $0) }.joined()
        }
    }

    /// The `response` value.
    public func response(to c: DigestChallenge, method: String, uri: String, cnonce: String, nonceCount: UInt32) -> String {
        let ha1 = hash("\(username):\(c.realm):\(password)", c.algorithm)
        let ha2 = hash("\(method):\(uri)", c.algorithm)
        if c.qop.contains("auth") {
            let nc = String(format: "%08x", nonceCount)
            return hash("\(ha1):\(c.nonce):\(nc):\(cnonce):auth:\(ha2)", c.algorithm)
        }
        return hash("\(ha1):\(c.nonce):\(ha2)", c.algorithm)
    }

    /// The full Authorization or Proxy-Authorization header value.
    public func authorization(for c: DigestChallenge, method: String, uri: String, cnonce: String, nonceCount: UInt32) -> String {
        let r = response(to: c, method: method, uri: uri, cnonce: cnonce, nonceCount: nonceCount)
        var v = "Digest username=\"\(username)\", realm=\"\(c.realm)\", nonce=\"\(c.nonce)\", uri=\"\(uri)\", response=\"\(r)\", algorithm=\(c.algorithm.rawValue)"
        if c.qop.contains("auth") { v += ", qop=auth, nc=\(String(format: "%08x", nonceCount)), cnonce=\"\(cnonce)\"" }
        if let o = c.opaque { v += ", opaque=\"\(o)\"" }
        return v
    }
}
