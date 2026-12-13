import Foundation

// The user's profile and first-run state. The rules live here so they can be tested; the app stores the values in
// the app's preferences through `PreferenceStore`. LYRAKit itself never touches storage.

/// Read/write access to stored preferences. The app conforms its preferences store; tests pass a dictionary.
public protocol PreferenceStore: AnyObject {
    func object(forKey key: String) -> Any?
    func set(_ value: Any?, forKey key: String)
}

public enum PreferenceKey {
    public static let onboardingComplete = "onboardingComplete"
    public static let preferredName = "preferredName"
    /// Keys that only exist after someone has used the app. Used to recover a lost "onboarding complete" flag.
    static let evidenceOfUse = ["voiceIdentifier", "speechRate", "appearance", "handsFree", "showTranscript",
                                "quietStart", "quietEnd", "speakingStyle", preferredName]
}

public enum UserName {
    public static let maxLength = 40

    /// Trimmed, single-spaced, without control characters, at most 40 characters. Empty means "no name".
    public static func normalized(_ raw: String, limit: Int = maxLength) -> String {
        let cleaned = raw.unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) && $0.properties.generalCategory != .format }
        let words = String(String.UnicodeScalarView(cleaned)).split(whereSeparator: \.isWhitespace)
        return String(words.joined(separator: " ").prefix(limit)).trimmingCharacters(in: .whitespaces)
    }
}

public enum Onboarding {
    /// Whether to show the welcome screen. It is shown only on a genuinely first run: once completed it stays
    /// completed, and if the flag is missing but other preferences exist (the app has clearly been used before),
    /// the flag is restored instead of asking again.
    public static func needsOnboarding(_ store: PreferenceStore) -> Bool {
        if let done = flag(store.object(forKey: PreferenceKey.onboardingComplete)) { return !done }
        if PreferenceKey.evidenceOfUse.contains(where: { store.object(forKey: $0) != nil }) {
            store.set(true, forKey: PreferenceKey.onboardingComplete)
            return false
        }
        return true
    }

    /// A stored flag as a Bool. Accepts the string forms ("YES", "false", "1") that launch arguments produce.
    static func flag(_ value: Any?) -> Bool? {
        if let b = value as? Bool { return b }
        if let s = value as? String {
            switch s.lowercased() { case "yes", "true", "1": return true; case "no", "false", "0": return false; default: return nil }
        }
        return nil
    }

    /// Finishes onboarding: stores the (optional) name and the completed flag together.
    public static func complete(name: String, in store: PreferenceStore) {
        let n = UserName.normalized(name)
        if !n.isEmpty { store.set(n, forKey: PreferenceKey.preferredName) }
        store.set(true, forKey: PreferenceKey.onboardingComplete)
    }

    public static func storedName(_ store: PreferenceStore) -> String {
        UserName.normalized(store.object(forKey: PreferenceKey.preferredName) as? String ?? "")
    }
}
