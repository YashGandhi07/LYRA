import Foundation

/// How LYRA delivers a reply: speaking speed, the pauses between phrases, loudness and the style of the words.
///
/// The style comes from what the user explicitly says ("I'm exhausted", "I got the job") and from what the
/// conversation is about (a schedule, a deadline). LYRA never claims to detect emotions from the voice or face,
/// and when nothing explicit is said she is simply warm (professional for schedules and facts). Pure and deterministic, so it is unit-tested.
public enum DeliveryStyle: String, CaseIterable, Sendable, Codable {
    case warm, playful, professional, calm, supportive, motivational, celebratory

    /// Multiplies the user's chosen speed. Small ranges on purpose: big swings sound artificial.
    public var speed: Double {
        switch self {
        case .warm: 1.0
        case .playful: 1.04
        case .professional: 1.0
        case .calm: 0.93
        case .supportive: 0.95
        case .motivational: 1.03
        case .celebratory: 1.05
        }
    }
    /// Multiplies the natural pauses between phrases.
    public var pauseScale: Double {
        switch self {
        case .warm: 0.95
        case .playful: 0.85
        case .professional: 1.0
        case .calm: 1.35
        case .supportive: 1.2
        case .motivational: 0.9
        case .celebratory: 0.85
        }
    }
    /// Playback loudness, relative (energy).
    public var gain: Float {
        switch self {
        case .warm: 1.0
        case .playful: 1.04
        case .professional: 1.0
        case .calm: 0.88
        case .supportive: 0.92
        case .motivational: 1.05
        case .celebratory: 1.08
        }
    }
    /// Pitch offset in cents applied at playback (Kokoro itself has no pitch control). Kept within a quarter-tone.
    public var pitchCents: Float {
        switch self {
        case .warm: 10
        case .playful: 30
        case .professional: 0
        case .calm: -30
        case .supportive: -15
        case .motivational: 15
        case .celebratory: 35
        }
    }

    /// Guidance for the reply's wording, added to the model's instructions. Each forbids the clichés that make
    /// assistants sound fake.
    public var wordingGuidance: String {
        switch self {
        case .warm:
            "Talk like a warm, quick-witted friend who's genuinely good at this: contractions, plain words, natural rhythm. No formal phrasing."
        case .playful:
            "Match the user's playful mood with light, dry humour or a gentle tease, once, then still be useful. Never sarcastic about their problems."
        case .professional:
            "Answer directly and concisely, like an experienced executive assistant. No filler, no exclamation marks."
        case .calm:
            "Use short, unhurried sentences. Offer one simple next step. Don't tell the user how they feel."
        case .supportive:
            "Acknowledge what the user said in a few plain words, then help practically. No pet names, no gushing, no \"I'm here for you\"."
        case .motivational:
            "Be direct and encouraging with something concrete: progress made, the next step. No slogans, no \"You've got this\"."
        case .celebratory:
            "Congratulate once, warmly and specifically, then move on to anything useful. At most one exclamation mark."
        }
    }

    /// The style for a reply. `userText` is what the user just said; `topic` is what the request was about.
    public static func choose(userText: String, topic: Topic = .general) -> DeliveryStyle {
        let t = " " + userText.lowercased().replacingOccurrences(of: "’", with: "'") + " "
        func has(_ phrases: [String]) -> Bool { phrases.contains { t.contains($0) } }
        // Explicit statements only, most specific first.
        if has(["i got the job", "i got the offer", "i passed", "we won", "i got in", "got accepted", "i finished",
                "good news", "i did it", "promoted", "promotion"]) { return .celebratory }
        if has(["i'm stressed", "i am stressed", "i'm anxious", "i'm overwhelmed", "i am overwhelmed", "panicking",
                "can't sleep", "cannot sleep", "i'm exhausted", "i am exhausted", "calm down", "relax"]) { return .calm }
        if has(["i'm sad", "i feel down", "i'm upset", "rough day", "bad day", "i failed", "i'm worried", "i am worried",
                "i'm struggling", "didn't get", "rejected", "lonely"]) { return .supportive }
        if has([" lol ", " lol", "haha", "lmao", "😂", "🤣", "just kidding", "jk ", "tell me a joke", "make me laugh", "i'm bored",
                "roast me", "be funny"]) { return .playful }
        if has(["motivate me", "push me", "help me focus", "i'm procrastinating", "keep me going", "i can't start",
                "i don't feel like", "need motivation"]) { return .motivational }
        switch topic {
        case .wellbeing: return .calm
        case .goalProgress: return .motivational
        case .general: return .warm
        case .schedule, .information: return .professional
        }
    }

    public enum Topic: Sendable { case general, schedule, information, wellbeing, goalProgress }
}

/// Joining rendered speech: each neural-voice clip comes with its own silent lead-in and tail. Trimming them and
/// putting back a pause that fits the punctuation removes the long gaps between phrases.
public enum SpeechJoin {
    public static let sampleRate = 24_000

    /// Removes leading and trailing near-silence, keeping a few milliseconds so words don't start abruptly.
    public static func trim(_ s: [Float], threshold: Float = 0.006, keepMs: Int = 25) -> [Float] {
        guard !s.isEmpty else { return s }
        let window = sampleRate / 100                              // 10 ms
        func loud(_ i: Int) -> Bool {
            let end = min(i + window, s.count)
            var sum: Float = 0
            for j in i..<end { sum += s[j] * s[j] }
            return (sum / Float(end - i)).squareRoot() > threshold
        }
        var first = 0
        while first < s.count, !loud(first) { first += window }
        guard first < s.count else { return [] }
        var last = s.count - window
        while last > first, !loud(max(last, 0)) { last -= window }
        let keep = sampleRate * keepMs / 1000
        return Array(s[max(0, first - keep)..<min(s.count, last + window + keep)])
    }

    /// The pause after a phrase, from how it ends: a sentence, a clause, or a mid-sentence split.
    public static func pause(after text: String, style: DeliveryStyle = .professional) -> Double {
        let end = text.trimmingCharacters(in: .whitespaces).last
        let base: Double = switch end {
        case ".", "!", "?": 0.36
        case ",", ";", ":", "—", "–": 0.17
        default: 0.06                                               // split inside a phrase: keep it joined
        }
        return base * style.pauseScale
    }

    public static func silence(_ seconds: Double) -> [Float] {
        [Float](repeating: 0, count: max(0, Int(seconds * Double(sampleRate))))
    }
}
