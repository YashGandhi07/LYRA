import CryptoKit
import Foundation

// LYRA membership: a record created once on this device, never on a server. It identifies the owner's card in the
// app and, once signing is set up, in Apple Wallet. It carries no payment, balance or banking information.

public enum MembershipTier: String, Codable, Sendable, CaseIterable {
    case founder, member
    public var title: String { self == .founder ? "Founder" : "Member" }
    public var edition: String { self == .founder ? "Founder Edition" : "Member Edition" }
}

/// A membership identifier: 10 random Crockford base-32 symbols (50 bits) and a check symbol, shown as
/// `LYR-XXXXX-XXXXX-C`. The check symbol (mod 37, Crockford's scheme) catches a mistyped or misread identifier.
public struct MembershipID: Codable, Hashable, Sendable, CustomStringConvertible {
    public let raw: String                     // 11 symbols, no separators
    static let alphabet = Array("0123456789ABCDEFGHJKMNPQRSTVWXYZ")
    static let checkAlphabet = alphabet + Array("*~$=U")

    public static func make(_ random: () -> UInt64) -> MembershipID {
        var bits = random() & ((1 << 50) - 1)
        var body = ""
        for _ in 0..<10 { body.append(alphabet[Int(bits & 31)]); bits >>= 5 }
        return MembershipID(raw: body + String(check(body)))
    }

    init(raw: String) { self.raw = raw }

    /// Accepts the displayed form, lower case, and the usual misreadings (O→0, I/L→1).
    public init?(_ typed: String) {
        let s = typed.uppercased().replacingOccurrences(of: "LYR", with: "")
            .filter { $0 != "-" && $0 != " " }
            .map { $0 == "O" ? "0" : ($0 == "I" || $0 == "L") ? "1" : $0 }
        guard s.count == 11 else { return nil }
        let body = String(s.prefix(10))
        guard body.allSatisfy(Self.alphabet.contains), Self.check(body) == s.last else { return nil }
        raw = body + String(s.last!)
    }

    static func check(_ body: String) -> Character {
        var n = 0
        for c in body { n = (n * 32 + alphabet.firstIndex(of: c)!) % 37 }
        return checkAlphabet[n]
    }

    public var description: String {
        let a = Array(raw)
        return "LYR-\(String(a[0..<5]))-\(String(a[5..<10]))-\(a[10])"
    }

    public init(from decoder: Decoder) throws {
        let s = try decoder.singleValueContainer().decode(String.self)
        guard let v = MembershipID(s) else { throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "bad membership id")) }
        self = v
    }
    public func encode(to encoder: Encoder) throws { var c = encoder.singleValueContainer(); try c.encode(description) }
}

public struct Membership: Codable, Equatable, Sendable {
    public static let schemaVersion = 1
    public var version = Membership.schemaVersion
    public let id: MembershipID
    public var name: String
    public let tier: MembershipTier
    public let createdAt: Date
    /// Wallet pass identity: the serial stays the same for the life of the membership, so a re-issued pass replaces
    /// the old one in Wallet instead of adding a second card. The revision counts re-issues.
    public let passSerial: String
    public var passRevision = 0
    public var revoked = false

    public enum Problem: Error, Equatable { case emptyName, nameTooLong, invalidCharacters, unsupportedVersion }

    public static func validName(_ raw: String) -> Result<String, Problem> {
        let n = raw.trimmingCharacters(in: .whitespacesAndNewlines).split(whereSeparator: \.isWhitespace).joined(separator: " ")
        if n.isEmpty { return .failure(.emptyName) }
        if n.count > 40 { return .failure(.nameTooLong) }
        if n.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) || CharacterSet.symbols.contains($0) && $0 != "'" }) {
            return .failure(.invalidCharacters)
        }
        return .success(n)
    }

    /// Creates the membership, or returns the existing one: there is only ever one membership per device, so a
    /// repeated tap, a restart mid-creation or a second launch can't make a duplicate with a different identifier.
    public static func create(name: String, tier: MembershipTier, existing: Membership?, now: Date,
                              random: () -> UInt64) -> Result<Membership, Problem> {
        if let existing { return .success(existing) }
        switch validName(name) {
        case .failure(let p): return .failure(p)
        case .success(let n):
            let serial = (0..<2).map { _ in String(format: "%016llx", random()) }.joined()
            return .success(Membership(id: .make(random), name: n, tier: tier, createdAt: now, passSerial: serial))
        }
    }

    public static func decode(_ data: Data) throws -> Membership {
        let m = try JSONDecoder.lyra.decode(Membership.self, from: data)
        guard m.version <= schemaVersion else { throw Problem.unsupportedVersion }   // never downgrade newer data
        return m
    }
    public func encoded() throws -> Data { try JSONEncoder.lyra.encode(self) }

    /// "Member since December 2026", in the given calendar.
    public func memberSince(calendar: Calendar) -> String {
        let f = DateFormatter(); f.calendar = calendar; f.timeZone = calendar.timeZone
        f.locale = Locale(identifier: "en_CA"); f.dateFormat = "MMMM yyyy"
        return f.string(from: createdAt)
    }
}

extension JSONEncoder {
    static var lyra: JSONEncoder { let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601; e.outputFormatting = [.sortedKeys]; return e }
}
extension JSONDecoder {
    static var lyra: JSONDecoder { let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601; return d }
}

/// The contents of a LYRA Wallet pass (`pass.json`) and its file manifest. Signing happens outside LYRAKit, on the
/// Mac, with the owner's Pass Type ID certificate from the Keychain: no key is in the app or the repository.
public enum WalletPass {
    public struct Identity: Sendable, Equatable {
        public let passTypeIdentifier: String, teamIdentifier: String
        public init?(passTypeIdentifier: String, teamIdentifier: String) {
            guard passTypeIdentifier.hasPrefix("pass."), passTypeIdentifier.count > 6,
                  teamIdentifier.count == 10, teamIdentifier.allSatisfy({ $0.isASCII && ($0.isUppercase || $0.isNumber) }) else { return nil }
            self.passTypeIdentifier = passTypeIdentifier; self.teamIdentifier = teamIdentifier
        }
    }

    /// `posterGeneric` (iOS 27 and later) with a `generic` fallback that Wallet uses on older systems. The barcode
    /// holds only the membership identifier: no name, date or contact details.
    public static func passJSON(_ m: Membership, identity: Identity, calendar: Calendar) throws -> Data {
        let since = m.memberSince(calendar: calendar)
        func field(_ key: String, _ label: String, _ value: String) -> [String: String] { ["key": key, "label": label, "value": value] }
        let back = [field("about", "About", "LYRA is a private, on-device personal assistant. This pass identifies your membership; it is not a payment card."),
                    field("privacy", "Privacy", "The code contains only your membership number.")]
        var pass: [String: Any] = [
            "formatVersion": 1,
            "passTypeIdentifier": identity.passTypeIdentifier,
            "teamIdentifier": identity.teamIdentifier,
            "serialNumber": m.passSerial,
            "organizationName": "LYRA",
            "description": "LYRA membership card",
            "logoText": "LYRA",
            "foregroundColor": "rgb(232, 214, 178)",          // champagne
            "labelColor": "rgb(176, 141, 87)",                // bronze
            "backgroundColor": "rgb(18, 18, 20)",             // graphite black
            "sharingProhibited": true,
            "barcodes": [["format": "PKBarcodeFormatQR", "message": m.id.description, "messageEncoding": "iso-8859-1", "altText": m.id.description]],
            "posterGeneric": [
                "headerFields": [field("edition", "EDITION", m.tier.edition)],
                "primaryFields": [field("member", "MEMBER", m.name)],
                "footerFields": [field("number", "MEMBERSHIP", m.id.description), field("since", "SINCE", since)],
                "backFields": back,
            ],
            "generic": [
                "headerFields": [field("edition", "EDITION", m.tier.title)],
                "primaryFields": [field("member", "MEMBER", m.name)],
                "secondaryFields": [field("number", "MEMBERSHIP", m.id.description)],
                "auxiliaryFields": [field("since", "SINCE", since)],
                "backFields": back,
            ],
        ]
        if m.revoked { pass["voided"] = true }                // Wallet shows the pass as no longer valid
        return try JSONSerialization.data(withJSONObject: pass, options: [.sortedKeys])
    }

    /// `manifest.json`: SHA-1 of every file in the pass, as Wallet requires. File names are checked so a pass can't
    /// carry paths outside its folder.
    public static func manifest(_ files: [String: Data]) throws -> Data {
        var out: [String: String] = [:]
        for (name, data) in files {
            guard !name.isEmpty, !name.hasPrefix("/"), !name.contains(".."), name != "manifest.json", name != "signature" else {
                throw CocoaError(.fileWriteInvalidFileName)
            }
            out[name] = Insecure.SHA1.hash(data: data).map { String(format: "%02x", $0) }.joined()
        }
        return try JSONSerialization.data(withJSONObject: out, options: [.sortedKeys])
    }
}

/// The owner's data export: everything LYRA keeps about them, as readable JSON. Credentials, passphrase hashes and
/// carrier passwords are never included.
public struct LYRAExport: Codable, Sendable {
    public static let formatVersion = 1
    public var formatVersion = LYRAExport.formatVersion
    public let exportedAt: Date
    public let membership: Membership?
    public let preferences: [String: String]
    public let activityJSON: String?
    /// Meals, saved foods and goals. Optional so exports made before nutrition existed still read.
    public var nutritionJSON: String?
    public init(exportedAt: Date, membership: Membership?, preferences: [String: String], activityJSON: String?, nutritionJSON: String? = nil) {
        self.exportedAt = exportedAt; self.membership = membership; self.activityJSON = activityJSON; self.nutritionJSON = nutritionJSON
        // Defence in depth: drop anything that looks like a secret even if a caller passes it in.
        self.preferences = preferences.filter { k, _ in
            let l = k.lowercased()
            return !["password", "passphrase", "secret", "token", "key.", "credential", "pairing"].contains { l.contains($0) }
        }
    }
    public func encoded() throws -> Data {
        let e = JSONEncoder.lyra; e.outputFormatting = [.sortedKeys, .prettyPrinted]; return try e.encode(self)
    }
}
