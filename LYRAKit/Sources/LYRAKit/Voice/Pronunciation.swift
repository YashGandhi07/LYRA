import Foundation

// Text → phonemes for Nicole, without the bundled G2P model (measured unreliable, docs/VOICE.md).
// Pronunciations come only from verified sources: the user's custom names, then the model's American English
// dictionaries (us_gold, then us_silver), then regular English endings on a dictionary word (walk → walked), then
// letter-by-letter for acronyms. If any word is still unknown, the whole reply uses Apple's voice: never mixed voices.

/// Words to pronunciations. Dictionary entries that differ by part of speech use their DEFAULT reading.
public struct PronunciationDictionary: Sendable {
    private var entries: [String: String]

    public init(entries: [String: String]) { self.entries = entries }

    /// `gold` and `silver` are the decoded us_gold.json / us_silver.json; gold wins, custom names win over both.
    public init(gold: [String: Any], silver: [String: Any], custom: [String: String] = [:]) {
        var e: [String: String] = [:]
        e.reserveCapacity(gold.count + silver.count)
        for d in [silver, gold] {
            for (k, v) in d {
                if let s = v as? String { e[k] = s } else if let m = v as? [String: Any], let s = m["DEFAULT"] as? String { e[k] = s }
            }
        }
        for (k, v) in custom { e[k] = v; e[k.lowercased()] = v }
        entries = e
    }

    public mutating func add(custom word: String, phonemes: String) {
        entries[word] = phonemes; entries[word.lowercased()] = phonemes
    }

    /// Exact, then lower case, then capitalised ("toronto" → "Toronto").
    public func exact(_ w: String) -> String? {
        entries[w] ?? entries[w.lowercased()] ?? entries[w.prefix(1).uppercased() + w.dropFirst().lowercased()]
    }
}

public enum Pronouncer {
    public enum Plan: Equatable, Sendable {
        /// Phonemes for each piece, in order, each short enough for one model call.
        case nicole([String])
        /// Apple's voice for the whole reply; the words Nicole couldn't pronounce reliably.
        case apple(unknown: [String])
    }

    static let voiceless: Set<Character> = ["p", "t", "k", "f", "θ"]
    static let sibilant: Set<Character> = ["s", "z", "ʃ", "ʒ", "ʧ", "ʤ"]

    /// One word's pronunciation, or nil if no verified source covers it.
    public static func word(_ raw: String, _ d: PronunciationDictionary) -> String? {
        let w = raw.replacingOccurrences(of: "’", with: "'")
        if let p = d.exact(w) { return p }
        if let p = inflected(w, d) { return p }
        // Acronyms: 2–5 capitals, spoken letter by letter ("USDA").
        if (2...5).contains(w.count), w.allSatisfy({ $0.isUppercase && $0.isASCII && $0.isLetter }) {
            let letters = w.map { d.exact(String($0)) }
            if letters.allSatisfy({ $0 != nil }) { return letters.compactMap { $0 }.joined(separator: " ") }
        }
        return nil
    }

    /// Regular English endings on a dictionary word. Each rule is standard phonology, checked against dictionary
    /// entries the rule never saw (EndingRuleEvaluation).
    static func inflected(_ w: String, _ d: PronunciationDictionary) -> String? {
        let l = w.lowercased()
        func base(_ s: Substring) -> String? { s.count >= 2 ? d.exact(String(s)) : nil }
        func plural(_ p: String) -> String {
            guard let last = p.last(where: { $0.isLetter || $0 == "ʧ" || $0 == "ʤ" }) else { return p + "z" }
            return sibilant.contains(last) ? p + "ᵻz" : voiceless.contains(last) ? p + "s" : p + "z"
        }
        func past(_ p: String) -> String {
            guard let last = p.last(where: { $0.isLetter || $0 == "ʧ" || $0 == "ʤ" }) else { return p + "d" }
            if last == "t" || last == "d" { return flapped(p) + "ᵻd" }
            return voiceless.contains(last) || last == "s" || last == "ʃ" || last == "ʧ" ? p + "t" : p + "d"
        }
        if l.hasSuffix("'s"), let p = base(l.dropLast(2)) { return plural(p) }
        if l.hasSuffix("ies"), let p = base(l.dropLast(3) + "y") { return plural(p) }
        if l.hasSuffix("es"), let p = base(l.dropLast(2)), let last = p.last, sibilant.contains(last) { return p + "ᵻz" }
        if l.hasSuffix("s"), !l.hasSuffix("ss"), let p = base(l.dropLast()) { return plural(p) }
        if l.hasSuffix("ied"), let p = base(l.dropLast(3) + "y") { return past(p) }
        if l.hasSuffix("ed") {
            if let p = base(l.dropLast(2)) { return past(p) }
            if let p = base(l.dropLast(1)) { return past(p) }                        // "used" ← "use"
            let s = l.dropLast(2)
            if s.count >= 3, s.last == s.dropLast().last, let p = base(s.dropLast()) { return past(p) }   // "planned"
        }
        if l.hasSuffix("ing") {
            let s = l.dropLast(3)
            if let p = base(s) { return flapped(p) + "ɪŋ" }
            if let p = base(s + "e") { return flapped(p) + "ɪŋ" }                    // "making" ← "make"
            if s.count >= 3, s.last == s.dropLast().last, let p = base(s.dropLast()) { return flapped(p) + "ɪŋ" }  // "running"
        }
        if l.hasSuffix("edly") { return nil }                                     // "abashedly": irregular, not guessed
        if l.hasSuffix("ly"), let p = base(l.dropLast(2)) {
            return l.hasSuffix("lly") && p.hasSuffix("l") ? String(p.dropLast()) + "əli" : p + "li"   // "normally" ← "normal"
        }
        return nil
    }

    static let vowelLike: Set<Character> = ["a", "e", "i", "o", "u", "æ", "ɑ", "ɔ", "ə", "ɛ", "ɜ", "ɪ", "ʊ", "ʌ",
                                            "A", "I", "O", "W", "Y", "ᵊ", "ᵻ", "ɹ"]
    /// American flap: a final t after a vowel or r becomes ɾ before a vowel ending ("abating", "started").
    static func flapped(_ p: String) -> String {
        guard p.hasSuffix("t"), let before = p.dropLast().last(where: { $0 != "ˈ" && $0 != "ˌ" }), vowelLike.contains(before) else { return p }
        return String(p.dropLast()) + "ɾ"
    }

    /// The whole reply, or Apple's voice if any word is uncovered.
    public static func plan(_ text: String, _ d: PronunciationDictionary, maxPhonemes: Int = KokoroLimits.maxPhonemesPerCall) -> Plan {
        let spoken = SpokenText.normalize(text)
        var unknown: [String] = []
        var cache: [String: String] = [:]
        func phonemes(_ piece: String) -> String {
            var out = ""
            for token in piece.split(separator: " ") {
                var w = String(token), lead = "", trail = ""
                while let c = w.first, "\"“(".contains(c) { lead.append(c); w.removeFirst() }
                while let c = w.last, ",.!?;:\"”)".contains(c) { trail = String(c) + trail; w.removeLast() }
                var parts: [String] = []
                for part in w.split(separator: "-") where !part.isEmpty {
                    let s = String(part)
                    if let p = cache[s] ?? word(s, d) { cache[s] = p; parts.append(p) } else if !unknown.contains(s) { unknown.append(s) }
                }
                if !out.isEmpty { out += " " }
                out += lead.replacingOccurrences(of: "(", with: "") + parts.joined(separator: " ") + trail.replacingOccurrences(of: ")", with: "")
            }
            return out
        }
        let full = phonemes(spoken)
        guard unknown.isEmpty, !full.isEmpty else { return .apple(unknown: unknown) }
        let chunks = SpeechChunker.chunks(spoken, maxUnits: maxPhonemes) { phonemes($0).count }
        return .nicole(chunks.map(phonemes))
    }
}

/// Written text → words as they should be spoken: numbers, times, percentages and a few units.
public enum SpokenText {
    static let months: Set<String> = ["January", "February", "March", "April", "May", "June", "July", "August",
                                      "September", "October", "November", "December"]

    public static func normalize(_ s: String) -> String {
        var t = s.replacingOccurrences(of: "%", with: " percent")
            .replacingOccurrences(of: "&", with: " and ")
            .replacingOccurrences(of: "kcal", with: "calories")
            .replacingOccurrences(of: "°C", with: " degrees Celsius")
            .replacingOccurrences(of: "°F", with: " degrees Fahrenheit")
            .replacingOccurrences(of: "°", with: " degrees")
            .replacingOccurrences(of: "–", with: " to ")
            .replacingOccurrences(of: "—", with: ", ")
        // Times "7:05" before plain numbers.
        t = replace(t, #"\b(\d{1,2}):(\d{2})\b"#) { m in
            guard let h = Int(m[1]), let mm = Int(m[2]), h < 24, mm < 60 else { return m[0] }
            let hour = NumberWords.words(h == 0 ? 12 : (h > 12 ? h - 12 : h))
            return mm == 0 ? hour + " o'clock" : hour + " " + (mm < 10 ? "oh " + NumberWords.words(mm) : NumberWords.words(mm))
        }
        // Ordinals "16th", and a bare day after a month name ("December 16").
        t = replace(t, #"\b(\d+)(st|nd|rd|th)\b"#) { m in Int(m[1]).map(NumberWords.ordinal) ?? m[0] }
        t = replace(t, #"\b(January|February|March|April|May|June|July|August|September|October|November|December) (\d{1,2})\b"#) { m in
            m[1] + " " + (Int(m[2]).map(NumberWords.ordinal) ?? m[2])
        }
        // Numbers with thousands separators and decimals, with an optional minus sign.
        t = replace(t, #"(?<![\w.])(−|-)?(\d{1,3}(?:,\d{3})+|\d+)(?:\.(\d+))?(?![\w])"#) { m in
            let int = Int(m[2].replacingOccurrences(of: ",", with: "")) ?? 0
            var w = NumberWords.words(int)
            if !m[3].isEmpty { w += " point " + m[3].map { NumberWords.words(Int(String($0))!) }.joined(separator: " ") }
            return (m[1].isEmpty ? "" : "minus ") + w
        }
        return t.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    static func replace(_ s: String, _ pattern: String, _ f: ([String]) -> String) -> String {
        guard let re = try? NSRegularExpression(pattern: pattern) else { return s }
        var out = s
        for m in re.matches(in: s, range: NSRange(s.startIndex..., in: s)).reversed() {
            let groups = (0..<m.numberOfRanges).map { i -> String in
                guard let r = Range(m.range(at: i), in: s) else { return "" }
                return String(s[r])
            }
            out.replaceSubrange(Range(m.range, in: out)!, with: f(groups))
        }
        return out
    }
}

public enum NumberWords {
    static let ones = ["zero", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "eleven",
                       "twelve", "thirteen", "fourteen", "fifteen", "sixteen", "seventeen", "eighteen", "nineteen"]
    static let tens = ["", "", "twenty", "thirty", "forty", "fifty", "sixty", "seventy", "eighty", "ninety"]

    /// American style, without "and": 8421 → "eight thousand four hundred twenty-one".
    public static func words(_ n: Int) -> String {
        if n < 0 { return "minus " + words(-n) }
        if n < 20 { return ones[n] }
        if n < 100 { return tens[n / 10] + (n % 10 == 0 ? "" : "-" + ones[n % 10]) }
        if n < 1000 { return ones[n / 100] + " hundred" + (n % 100 == 0 ? "" : " " + words(n % 100)) }
        for (v, name) in [(1_000_000_000, "billion"), (1_000_000, "million"), (1000, "thousand")] where n >= v {
            return words(n / v) + " " + name + (n % v == 0 ? "" : " " + words(n % v))
        }
        return String(n)
    }

    public static func ordinal(_ n: Int) -> String {
        let w = words(n)
        let irregular = ["one": "first", "two": "second", "three": "third", "five": "fifth", "eight": "eighth",
                         "nine": "ninth", "twelve": "twelfth"]
        let lastWord = w.split(whereSeparator: { $0 == " " || $0 == "-" }).last.map(String.init) ?? w
        let head = String(w.dropLast(lastWord.count))
        if let r = irregular[lastWord] { return head + r }
        if lastWord.hasSuffix("y") { return head + lastWord.dropLast() + "ieth" }
        return w + "th"
    }
}
