import Foundation

/// Which name Home greets with, whether to offer to save one, and when the greeting and photograph next change.
public enum Greeting {
    /// The saved name (You → Personalisation) first; otherwise the first name on the membership card. Never invented.
    public static func name(saved: String, membershipName: String?) -> String {
        let s = UserName.normalized(saved)
        if !s.isEmpty { return s }
        let first = membershipName.map { UserName.normalized($0) }?.split(separator: " ").first.map(String.init) ?? ""
        return first
    }

    /// Offer to save a name only while none is known and the user hasn't already answered (saved or "Not now").
    public static func shouldOfferName(resolved: String, alreadyAsked: Bool) -> Bool {
        resolved.isEmpty && !alreadyAsked
    }

    /// Hours at which the greeting (4, 12, 17) or the time of day (5, 10, 17, 21) changes.
    public static let boundaryHours = [4, 5, 10, 12, 17, 21]

    /// The next `count` boundaries after `now`, for a view that redraws only then (no polling).
    public static func nextChanges(after now: Date, calendar: Calendar, count: Int = 6) -> [Date] {
        var out: [Date] = []
        var day = calendar.startOfDay(for: now)
        while out.count < count {
            for h in boundaryHours {
                if let d = calendar.date(bySettingHour: h, minute: 0, second: 0, of: day), d > now { out.append(d) }
                if out.count == count { break }
            }
            day = calendar.date(byAdding: .day, value: 1, to: day)!
        }
        return out
    }
}
