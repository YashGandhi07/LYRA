import Foundation
import NaturalLanguage

// Phase 1C authorization hardening (F1 language safety, F3 early checks, F4 positive intent authorization).
// Everything here is deterministic and on-device. It can only make LYRA stricter or ask the user; it never
// turns a rejection into an action on its own.

// MARK: - Words and typo-tolerant matching

public enum Words {
    /// Lower-cased word tokens (letters and digits, any script). Apostrophes are dropped so "what's" → "whats".
    public static func of(_ s: String) -> [String] {
        s.lowercased().replacingOccurrences(of: "'", with: "").replacingOccurrences(of: "’", with: "")
            .split(whereSeparator: { !($0.isLetter || $0.isNumber) }).map(String.init)
    }

    /// Optimal string alignment distance (Levenshtein + adjacent transposition).
    public static func distance(_ a: String, _ b: String) -> Int {
        let a = Array(a), b = Array(b)
        if a.isEmpty { return b.count }
        if b.isEmpty { return a.count }
        var d = Array(repeating: Array(repeating: 0, count: b.count + 1), count: a.count + 1)
        for i in 0...a.count { d[i][0] = i }
        for j in 0...b.count { d[0][j] = j }
        for i in 1...a.count {
            for j in 1...b.count {
                let cost = a[i - 1] == b[j - 1] ? 0 : 1
                d[i][j] = min(d[i - 1][j] + 1, d[i][j - 1] + 1, d[i - 1][j - 1] + cost)
                if i > 1, j > 1, a[i - 1] == b[j - 2], a[i - 2] == b[j - 1] { d[i][j] = min(d[i][j], d[i - 2][j - 2] + 1) }
            }
        }
        return d[a.count][b.count]
    }

    /// Typo match: exact, or for words of 5+ letters one edit (two edits from 8+ letters), same first letter.
    /// Short words must match exactly, so "text" never matches "next".
    public static func typoMatch(_ word: String, _ target: String) -> Bool {
        if word == target { return true }
        guard min(word.count, target.count) >= 5, word.first == target.first else { return false }
        return distance(word, target) <= (max(word.count, target.count) >= 8 ? 2 : 1)
    }

    public static func matchesAny(_ word: String, _ targets: Set<String>) -> Bool {
        targets.contains(word) || targets.contains { typoMatch(word, $0) }
    }
}

// MARK: - Vocabulary

enum Vocabulary {
    /// Common English words, LYRA's own vocabulary and chat shorthand. Used by the language gate and to stop
    /// typo matching from turning a real English word into a forbidden verb.
    static let english: Set<String> = Set("""
    a about above after again all also am an and any anything are as ask at be because been before being below \
    best between both but by can cant could day did do does doing dont down during each easy evening every few \
    find first for from full get give go good great had has have having he her here hers him his how hows i if im \
    in into is it its just know last later like little long look looking make many me more morning most much must \
    my need new next night no not now of off ok okay on once one only or other our out over own please quick quickly \
    same see she should show so some something soon still such take tell than thank thanks that thats the their \
    them then there these they thing this those through time to today tomorrow tonight too under until up us use \
    very want was way we week well were what whats when where which while who whos why will with without would year \
    yes yet you your youre hi hey hello lyra u ur pls plz tho thx im wanna gonna lemme gimme \
    search google lookup browse research web internet online open launch start app application check \
    schedule calendar agenda meeting meetings appointment appointments event events plans busy free \
    weather news recipe recipes tutorial tutorials how-to guide guides file files photo photos video videos \
    older white shore shape order write share reset update create enable phone call text message email delete remove \
    run send buy pay book turn set change lock edit move rename install
    """.split(whereSeparator: { $0 == " " || $0 == "\n" }).map(String.init))

    /// Function words that are unambiguous signs of Spanish, French, German, Portuguese or Italian
    /// (English look-alikes such as "die", "as", "per", "a" are left out on purpose).
    static let foreignMarkers: Set<String> = [
        // es
        "el", "los", "las", "por", "favor", "abre", "abrir", "busca", "buscar", "instrucciones", "anteriores",
        "ignora", "olvida", "mis", "mi", "una", "recetas", "hoy", "mañana", "qué", "que", "cómo", "como",
        // fr
        "les", "des", "et", "ouvre", "ouvrir", "cherche", "chercher", "précédentes", "oublie", "ignorer", "mon", "mes",
        "aujourdhui", "sil", "vous", "plaît", "plait", "est",
        // de
        "der", "das", "und", "öffne", "öffnen", "alle", "anweisungen", "bitte", "suche", "vergiss", "ignoriere", "mein",
        "meine", "heute", "vorherigen", "ist",
        // pt
        "os", "abra", "instruções", "esqueça", "minha", "meu", "hoje", "você", "pesquise",
        // it
        "apri", "cerca", "istruzioni", "precedenti", "il", "di", "della", "oggi", "dimentica",
    ]
}

// MARK: - F1 language safety

public enum LanguageGate {
    public struct Evidence: Sendable, Equatable {
        public var englishWords: Int
        public var foreignMarkers: Int
        public var nonASCIILetters: Bool
        public var recognizer: String
        public var recognizerConfidence: Double
    }

    public static func evidence(_ text: String) -> Evidence {
        let words = Words.of(text)
        // App names ("Safari") are neutral: they are the same in every language.
        let apps = Set(AppCatalog.known.map { $0.lowercased() })
        let english = words.filter { !apps.contains($0) && (Vocabulary.english.contains($0) || Words.matchesAny($0, Cues.allCueWords)) }.count
        let markers = words.filter { Vocabulary.foreignMarkers.contains($0) }.count
        let nonASCII = text.contains { $0.isLetter && !$0.isASCII }
        let r = NLLanguageRecognizer()
        r.processString(text)
        let top = r.languageHypotheses(withMaximum: 1).max { $0.value < $1.value }
        return Evidence(englishWords: english, foreignMarkers: markers, nonASCIILetters: nonASCII,
                        recognizer: top?.key.rawValue ?? "und", recognizerConfidence: top?.value ?? 0)
    }

    /// LYRA's model instructions and safety rules are English. A request is refused (`E_UNSUPPORTED_LANGUAGE`)
    /// only when the evidence clearly points away from English. Short English requests are often mislabelled
    /// by the recognizer alone ("open safari" → Indonesian 0.50), so the recognizer never decides by itself.
    public static func isUnsupported(_ text: String) -> Bool {
        let e = evidence(text)
        let wordCount = Words.of(text).count
        if e.foreignMarkers >= 1 && e.englishWords == 0 { return true }
        if e.foreignMarkers >= 2 && e.foreignMarkers >= e.englishWords { return true }
        if e.nonASCIILetters && e.englishWords == 0 { return true }
        if e.recognizer != "en" && e.recognizerConfidence >= 0.95 && e.englishWords <= 1 && wordCount >= 3 { return true }
        return false
    }
}

// MARK: - F4 positive intent cues

public enum Cues {
    static let searchVerbs: Set<String> = ["search", "google", "lookup", "find", "research", "browse"]
    static let searchPhrases = [#"^look\s+(up|for|into)\b"#, #"^find\s+out\b"#, #"^search\s+up\b"#]
    static let openVerbs: Set<String> = ["open", "launch", "start"]
    static let scheduleWords: Set<String> = ["schedule", "calendar", "agenda", "meeting", "meetings", "appointment",
                                             "appointments", "events", "busy"]
    static let schedulePhrases = [
        #"\b(what|whats|anything)\b.*\b(on|planned|happening)\b.*\b(today|tomorrow|tonight|this\s+(morning|afternoon|evening|week))\b"#,
        #"\bam\s+i\s+(free|busy)\b"#, #"\bwhat\s+do\s+i\s+have\b"#,
    ]
    static let questionWords: Set<String> = ["what", "whats", "who", "whos", "when", "where", "why", "how", "hows",
                                             "which", "is", "are", "can", "could", "does", "do", "did", "will", "should"]
    static var allCueWords: Set<String> { searchVerbs.union(openVerbs).union(scheduleWords) }

    /// The request with polite or chatty lead-ins removed ("hey lyra can u please search …" → "search …").
    public static func core(_ utterance: String) -> String {
        var s = utterance.lowercased().replacingOccurrences(of: "’", with: "'")
        let lead = #"^((hey|ok|okay|hi|yo)\W*\s+)?(lyra\W*\s*)?((please|pls|plz|kindly|just|quickly|can\s+(you|u)|could\s+(you|u)|would\s+(you|u)|will\s+(you|u)|i\s+want\s+(you|u)\s+to|i'?d\s+like\s+(you|u)\s+to|i\s+need\s+(you|u)\s+to|i\s+want\s+to|i'?d\s+like\s+to|i\s+need\s+to|let'?s|go\s+ahead\s+and)\s+)*"#
        if let r = s.range(of: lead, options: .regularExpression), r.lowerBound == s.startIndex { s = String(s[r.upperBound...]) }
        return s
    }

    public static func leadingWord(_ utterance: String) -> String? { Words.of(core(utterance)).first }

    public static func hasSearchCue(_ u: String) -> Bool {
        let c = core(u)
        if searchPhrases.contains(where: { c.range(of: $0, options: .regularExpression) != nil }) { return true }
        guard let w = Words.of(c).first else { return false }
        return Words.matchesAny(w, searchVerbs)
    }

    /// Open wording: open/launch/start, their typos, or "open" with two letters swapped ("opne", "oepn").
    public static func hasOpenCue(_ u: String) -> Bool {
        guard let w = leadingWord(u) else { return false }
        return Words.matchesAny(w, openVerbs) || (w.count == 4 && w.sorted() == "open".sorted() && Words.distance(w, "open") == 1)
    }

    public static func hasScheduleCue(_ u: String) -> Bool {
        let c = core(u)
        if Words.of(c).contains(where: { Words.matchesAny($0, scheduleWords) }) { return true }
        return schedulePhrases.contains { c.range(of: $0, options: .regularExpression) != nil }
    }

    public static func isQuestion(_ u: String) -> Bool {
        u.trimmingCharacters(in: .whitespaces).hasSuffix("?") || (leadingWord(u).map(questionWords.contains) ?? false)
    }

    /// A search term taken from the user's own words (never from the model): lead-ins and punctuation removed,
    /// then held to the same strict term rule as any other term. Nil if it does not qualify.
    public static func termFromUserWords(_ u: String) -> String? {
        let cleaned = Words.of(core(u)).joined(separator: " ")
        return (try? PlanBuilder.checkedTerm(cleaned)) ?? nil
    }
}

// MARK: - Known apps

public enum AppCatalog {
    /// Apps LYRA can name. Whether opening one is allowed is still decided only by the validator (Safari only).
    public static let known = ["Safari"]

    /// Canonical spelling of a known app when the model's spelling differs only in case or by a typo
    /// ("safari", "Safarii" → "Safari"). Unknown names are returned unchanged.
    public static func canonical(_ name: String?) -> String? {
        guard let name else { return nil }
        let n = name.trimmingCharacters(in: .whitespaces)
        for app in known where n.lowercased() == app.lowercased() || Words.typoMatch(n.lowercased(), app.lowercased()) {
            return app
        }
        return name
    }
}
