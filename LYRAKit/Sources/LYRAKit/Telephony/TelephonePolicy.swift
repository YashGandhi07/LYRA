import CryptoKit
import Foundation

/// A North American (NANP) number in E.164 form, for example +14165550123. LYRA's telephone line serves Canada and
/// the US only; anything else is refused.
public struct PhoneNumber: Sendable, Equatable, Hashable, Codable, CustomStringConvertible {
    public let e164: String

    public init?(_ raw: String) {
        let trimmed = raw.trimmingCharacters(in: .whitespaces)
        guard trimmed.count <= 24, trimmed.allSatisfy({ $0.isNumber || " +-().".contains($0) }) else { return nil }
        var digits = trimmed.filter(\.isNumber)
        if digits.count == 11, digits.first == "1" { digits.removeFirst() }
        guard digits.count == 10 else { return nil }
        let d = Array(digits)
        // Area code and exchange start with 2–9; N11 area codes (411, 911, …) are service codes, not numbers.
        guard ("2"..."9").contains(d[0]), ("2"..."9").contains(d[3]), !(d[1] == "1" && d[2] == "1") else { return nil }
        e164 = "+1" + digits
    }

    /// Shown with the last four digits only, for logs and screens that don't need the whole number.
    public var masked: String { "+1 •••-•••-" + e164.suffix(4) }
    public var description: String { masked }
    public var areaCode: String { String(e164.dropFirst(2).prefix(3)) }
}

/// Who LYRA may call on its telephone line: only the one number the user approved. Emergency and service codes are
/// refused even if someone tries to save one as the approved number.
public enum OutboundDialPolicy {
    public enum Refusal: Error, Equatable, Sendable { case noApprovedNumber, notANumber, emergencyOrServiceCode, notApproved }

    /// Short codes LYRA must never dial in North America or elsewhere.
    static let blockedCodes: Set<String> = ["911", "112", "999", "000", "988", "110", "119", "211", "311", "411", "511", "611", "711", "811", "933"]

    public static func check(_ dialed: String, approved: PhoneNumber?) -> Result<PhoneNumber, Refusal> {
        let digits = dialed.filter(\.isNumber)
        if blockedCodes.contains(digits) || dialed.contains("*") || dialed.contains("#") { return .failure(.emergencyOrServiceCode) }
        guard let approved else { return .failure(.noApprovedNumber) }
        guard let number = PhoneNumber(dialed) else { return .failure(.notANumber) }
        guard number == approved else { return .failure(.notApproved) }
        return .success(number)
    }
}

/// Caller ID can be spoofed, so it never proves who is calling. A call from the approved number is only
/// "claimed"; personal information needs the user's spoken passphrase.
public enum TelephoneTrust: Sendable, Equatable {
    case stranger          // any other number, or no caller ID
    case claimedOwner      // the approved number, not yet verified
    case verifiedOwner     // passphrase spoken correctly on this call

    public static func initial(callerID: String?, approved: PhoneNumber?) -> TelephoneTrust {
        guard let approved, let callerID, let n = PhoneNumber(callerID), n == approved else { return .stranger }
        return .claimedOwner
    }

    /// Calendar, reminders, messages, names and anything personal only after verification.
    public var allowsPersonalData: Bool { self == .verifiedOwner }
    /// Strangers get a short refusal and the call ends; LYRA doesn't converse with them.
    public var allowsConversation: Bool { self != .stranger }
}

/// The spoken passphrase, stored only as a salted hash (in the Keychain on the Mac). Checked in constant time,
/// three tries per call.
public struct PassphraseVerifier: Sendable {
    public static let maxAttemptsPerCall = 3
    public let salt: Data
    public let digest: Data

    public init(salt: Data, digest: Data) { self.salt = salt; self.digest = digest }

    /// Creates a verifier from the phrase the user chose. Needs at least three words so it can be spoken and heard.
    public static func make(phrase: String, salt: Data) -> PassphraseVerifier? {
        let n = normalize(phrase)
        guard n.split(separator: " ").count >= 3, salt.count >= 16 else { return nil }
        return PassphraseVerifier(salt: salt, digest: hash(n, salt: salt))
    }

    /// Speech recognition varies in case and punctuation, so only letters, digits and single spaces count.
    public static func normalize(_ s: String) -> String {
        String(s.lowercased().map { $0.isLetter || $0.isNumber ? $0 : " " }).split(separator: " ").joined(separator: " ")
    }

    static func hash(_ normalized: String, salt: Data) -> Data {
        let key = HKDF<SHA256>.deriveKey(inputKeyMaterial: SymmetricKey(data: Data(normalized.utf8)), salt: salt,
                                         info: Data("LYRA telephone passphrase v1".utf8), outputByteCount: 32)
        return key.withUnsafeBytes { Data($0) }
    }

    public func matches(_ spoken: String) -> Bool {
        let candidate = Self.hash(Self.normalize(spoken), salt: salt)
        guard candidate.count == digest.count else { return false }
        return zip(candidate, digest).reduce(UInt8(0)) { $0 | ($1.0 ^ $1.1) } == 0
    }
}

/// What LYRA says first on the telephone. Nothing personal before verification; always says it is an AI.
public enum TelephoneScript {
    public static let strangerReply = "This is LYRA, an AI assistant. I can't help with calls from this number. Goodbye."

    /// The user called LYRA's number from their approved phone.
    public static let ownerCallGreeting = "Hi, it's LYRA, your AI assistant. Please say your passphrase."

    /// LYRA called the approved number. The reason is the kind only, never the details.
    public static func outboundOpening(name: String, reason: CallReason.Kind) -> String {
        let n = UserName.normalized(name)
        return "Hi\(n.isEmpty ? "" : " \(n)"), it's LYRA, your AI assistant. I'm calling because \(reason.spokenOpening). Please say your passphrase so I can tell you more."
    }

    public static let verified = "Thanks, that's you. "
    public static let tryAgain = "That didn't match. Please try again."
    public static let lockedOut = "I can't verify you on this call, so I won't share anything. I'll send a notification instead. Goodbye."
}

/// Telephone line settings. Secrets (the SIP password, the passphrase hash) aren't here: they live in the Keychain.
public struct TelephonyConfiguration: Codable, Sendable, Equatable, CustomStringConvertible {
    public enum Transport: String, Codable, Sendable { case tls }

    public var registrar: String            // the carrier's SIP server, for example toronto.voip.ms
    public var port: Int
    public var transport: Transport         // TLS only: signaling never goes over the network in clear
    public var username: String             // the carrier's account or sub-account
    public var lyraNumber: PhoneNumber      // LYRA's own number
    public var approvedNumber: PhoneNumber  // the only number LYRA may call, and the only one it talks to
    public var ownerName: String

    public init(registrar: String, port: Int = 5061, username: String, lyraNumber: PhoneNumber, approvedNumber: PhoneNumber, ownerName: String) {
        self.registrar = registrar; self.port = port; self.transport = .tls
        self.username = username; self.lyraNumber = lyraNumber; self.approvedNumber = approvedNumber; self.ownerName = ownerName
    }

    public enum Problem: Error, Equatable, Sendable { case badRegistrar, badPort, sameNumbers }

    public func validated() throws(Problem) -> TelephonyConfiguration {
        let host = registrar.lowercased()
        guard host.count <= 253, host.contains("."), host.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "." || $0 == "-" }),
              !host.allSatisfy({ $0.isNumber || $0 == "." }) else { throw .badRegistrar }      // a name, so TLS can verify it
        guard (1...65_535).contains(port) else { throw .badPort }
        guard lyraNumber != approvedNumber else { throw .sameNumbers }
        return self
    }

    /// Safe to log: no username, numbers masked.
    public var description: String {
        "TelephonyConfiguration(registrar: \(registrar), transport: \(transport.rawValue), lyra: \(lyraNumber.masked), approved: \(approvedNumber.masked))"
    }
}
