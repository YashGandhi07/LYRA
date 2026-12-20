import Foundation

// Module 2: choosing LYRA's voice. Pure logic over descriptors, so it is testable without audio.

public struct VoiceDescriptor: Sendable, Equatable {
    public enum Quality: Int, Sendable, Comparable {
        case standard = 1, enhanced = 2, premium = 3
        public static func < (a: Quality, b: Quality) -> Bool { a.rawValue < b.rawValue }
    }
    public var identifier: String
    public var name: String
    public var language: String        // BCP-47, e.g. "en-US"
    public var quality: Quality
    public var isFemale: Bool
    public var isNovelty: Bool
    public var isPersonalVoice: Bool

    public init(identifier: String, name: String, language: String, quality: Quality, isFemale: Bool,
                isNovelty: Bool = false, isPersonalVoice: Bool = false) {
        self.identifier = identifier; self.name = name; self.language = language; self.quality = quality
        self.isFemale = isFemale; self.isNovelty = isNovelty; self.isPersonalVoice = isPersonalVoice
    }
}

public struct VoiceChoice: Sendable, Equatable {
    public var voice: VoiceDescriptor
    /// Set when only a standard-quality voice is installed: what the owner can do for a more natural voice.
    public var suggestion: String?
}

public enum VoiceSelector {
    /// Natural female English voice: premium > enhanced > standard; the preferred region first; never novelty
    /// voices, never a Personal Voice (that is the owner's own voice and needs its own permission).
    public static func choose(from voices: [VoiceDescriptor], preferredLanguage: String = "en-US") -> VoiceChoice? {
        let usable = voices.filter { $0.language.lowercased().hasPrefix("en") && !$0.isNovelty && !$0.isPersonalVoice }
        func score(_ v: VoiceDescriptor) -> (Int, Int, Int, String) {
            // "super-compact" voices are Apple's smallest, most robotic ones: below every other voice of any gender.
            let tiny = v.identifier.lowercased().contains("super-compact")
            return (tiny ? -1 : (v.isFemale ? 1 : 0), tiny ? -1 : v.quality.rawValue,
                    v.language.caseInsensitiveCompare(preferredLanguage) == .orderedSame ? 1 : 0, v.name)
        }
        guard let best = usable.max(by: { a, b in
            let (x, y) = (score(a), score(b))
            if x.0 != y.0 { return x.0 < y.0 }
            if x.1 != y.1 { return x.1 < y.1 }
            if x.2 != y.2 { return x.2 < y.2 }
            return x.3 > y.3                       // ties: alphabetical, so the choice is stable
        }) else { return nil }
        let suggestion: String? = best.quality == .standard || !best.isFemale || best.identifier.lowercased().contains("super-compact")
            ? "For a more natural voice, download an Enhanced or Premium English voice in Settings → Accessibility → Spoken Content → Voices. LYRA will use it automatically."
            : nil
        return VoiceChoice(voice: best, suggestion: suggestion)
    }
}
