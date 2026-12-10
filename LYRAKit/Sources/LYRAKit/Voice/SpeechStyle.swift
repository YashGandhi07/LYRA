import Foundation
import NaturalLanguage

/// How LYRA paces her speech with Apple's voices: a speed and a short breath between sentences.
/// Speaking a reply sentence by sentence, with a pause between them, sounds far less mechanical than one long
/// utterance. Pitch is left at the voice's own natural pitch.
public enum SpeakingStyle: String, Sendable, CaseIterable, Identifiable {
    case conversational, relaxed, clear

    public var id: String { rawValue }
    public var label: String { rawValue.capitalized }

    public var detail: String {
        switch self {
        case .conversational: "Natural pace with short pauses"
        case .relaxed: "A little slower, with longer pauses"
        case .clear: "Steady and precise"
        }
    }

    /// Multiplies the user's speed setting.
    public var rateScale: Double {
        switch self { case .conversational: 1.0; case .relaxed: 0.92; case .clear: 0.96 }
    }

    /// Seconds of silence after each sentence.
    public var sentencePause: Double {
        switch self { case .conversational: 0.18; case .relaxed: 0.32; case .clear: 0.24 }
    }
}

public enum SpeechPhrasing {
    /// Splits text into sentences for speaking (at most 40; the rest is kept in the last one).
    /// Uses Apple's on-device sentence tokenizer, so "Dr." or "10.30" don't break a sentence.
    public static func sentences(_ text: String) -> [String] {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return [] }
        let tokenizer = NLTokenizer(unit: .sentence)
        tokenizer.string = t
        var out: [String] = []
        tokenizer.enumerateTokens(in: t.startIndex..<t.endIndex) { range, _ in
            let s = t[range].trimmingCharacters(in: .whitespacesAndNewlines)
            if !s.isEmpty { out.append(s) }
            return true
        }
        if out.isEmpty { return [t] }
        if out.count > 40 { out = Array(out.prefix(39)) + [out.dropFirst(39).joined(separator: " ")] }
        return out
    }
}
