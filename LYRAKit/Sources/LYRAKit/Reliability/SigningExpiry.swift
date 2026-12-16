import Foundation

// Builds signed with a free Apple Account (Personal Team) carry a provisioning profile that expires 7 days after
// signing; after that iOS refuses to launch the app until it is rebuilt and reinstalled. LYRA reads the expiry from
// its own embedded profile so System Health can show it and a reminder can fire the day before.
public enum SigningExpiry {
    /// The ExpirationDate in an embedded.mobileprovision file (a CMS envelope around an XML plist). The plist is
    /// cut out of the envelope without verifying the signature: this is only a reminder, never a security decision.
    public static func expirationDate(provisioningProfile data: Data) -> Date? {
        guard let start = data.range(of: Data("<?xml".utf8)),
              let end = data.range(of: Data("</plist>".utf8), in: start.lowerBound..<data.endIndex) else { return nil }
        let plist = data.subdata(in: start.lowerBound..<end.upperBound)
        guard let dict = try? PropertyListSerialization.propertyList(from: plist, format: nil) as? [String: Any] else { return nil }
        return dict["ExpirationDate"] as? Date
    }

    public enum State: Equatable, Sendable {
        case notApplicable                 // Mac, Simulator or App Store: no embedded profile
        case valid(days: Int)
        case expiringSoon(hours: Int)      // under 48 hours
        case expired
    }

    public static func state(expires: Date?, now: Date) -> State {
        guard let e = expires else { return .notApplicable }
        let left = e.timeIntervalSince(now)
        if left <= 0 { return .expired }
        if left < 48 * 3600 { return .expiringSoon(hours: max(1, Int(left / 3600))) }
        return .valid(days: Int(left / 86_400))
    }

    /// When to remind: 24 hours before expiry, or nil if that moment has passed.
    public static func reminderDate(expires: Date, now: Date) -> Date? {
        let d = expires.addingTimeInterval(-24 * 3600)
        return d > now ? d : nil
    }
}
