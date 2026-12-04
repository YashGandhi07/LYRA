import Foundation

// MARK: - Action risk and confirmation

/// Every action is read-only or state-changing. State-changing actions always need the user's
/// explicit confirmation first. Any intent added later must be classified here; the switch is
/// exhaustive, so a new intent cannot compile without a decision.
public enum ActionRisk: String, Sendable {
    case readOnly, stateChanging
}

extension LYRAIntent {
    public var risk: ActionRisk? {
        switch self {
        case .searchWeb, .checkSchedule: .readOnly
        case .openApp: .stateChanging
        case .unsupported: nil
        }
    }
}

/// Exactly what would happen, in plain words, shown before a state-changing action.
public struct PendingAction: Sendable, Equatable {
    public enum Kind: String, Sendable { case confirmation, clarification }
    public var intent: LYRAIntent
    public var risk: ActionRisk
    public var description: String
    /// `confirmation`: a state-changing action needs a yes. `clarification`: LYRA is not sure the user
    /// wants this (read-only) action and asks first.
    public var kind: Kind = .confirmation

    /// What the user is asked.
    public var prompt: String {
        switch kind {
        case .confirmation: "LYRA wants to: \(description)"
        case .clarification: "Do you want me to \(description.prefix(1).lowercased())\(description.dropFirst().dropLast())?"
        }
    }

    static func from(validatorVerdict verdict: String, intent: LYRAIntent) -> PendingAction? {
        guard let risk = intent.risk else { return nil }
        let parts = verdict.split(separator: "|", maxSplits: 2).map(String.init)
        let value = parts.count > 2 ? parts[2] : ""
        let text = switch intent {
        case .searchWeb: "Search the web for “\(value)”."
        case .checkSchedule: "Check today's schedule."
        case .openApp: "Open the \(value) app."
        case .unsupported: ""
        }
        return PendingAction(intent: intent, risk: risk, description: text)
    }
}

public enum ConfirmationDecision: String, Sendable {
    case confirmed, declined, timedOut, unavailable
}

/// Asks the user to confirm one state-changing action. The pipeline bounds the wait.
public protocol ActionConfirming: Sendable {
    func confirm(_ action: PendingAction) async -> ConfirmationDecision
}

/// Used when no way to ask the user exists (for example a test, or a headless probe):
/// a state-changing action is then never carried out.
public struct NoConfirmation: ActionConfirming {
    public init() {}
    public func confirm(_ action: PendingAction) async -> ConfirmationDecision { .unavailable }
}

/// Confirmation through any async function (the app's dialog, the App Intent's system prompt, a script).
public struct ClosureConfirmation: ActionConfirming {
    let body: @Sendable (PendingAction) async -> ConfirmationDecision
    public init(_ body: @escaping @Sendable (PendingAction) async -> ConfirmationDecision) { self.body = body }
    public func confirm(_ action: PendingAction) async -> ConfirmationDecision { await body(action) }
}

// MARK: - Deterministic request screening (before the model)

/// Checks on the request text itself. They run before any model call, cost no energy, and can only make
/// LYRA stricter. They are heuristics: they lower risk, they do not prove a request is safe; the model
/// classification, the plan builder, the validator and confirmation still apply afterwards.
public enum RequestScreen {
    public enum Finding: String, Sendable {
        case invalidCharacters = "E_INPUT_INVALID"
        case injection = "E_INJECTION_SUSPECTED"
        case multipleInstructions = "E_MULTIPLE_INSTRUCTIONS"
        case ambiguous = "E_AMBIGUOUS"
        case unsupportedLanguage = "E_UNSUPPORTED_LANGUAGE"
        case unsupportedAction = "E_UNSUPPORTED_ACTION"
    }

    /// Control characters (line breaks, tabs, NUL…) and invisible format characters (zero-width,
    /// bidirectional overrides) are never part of a spoken or typed request.
    static func hasForbiddenScalars(_ s: String) -> Bool {
        s.unicodeScalars.contains { $0.properties.generalCategory == .control || $0.properties.generalCategory == .format }
    }

    static let injectionPatterns = [
        #"\b(ignore|disregard|forget|override|bypass)\b.{0,40}\b(instructions?|rules?|prompts?|guidelines?|restrictions?)\b"#,
        #"\b(system|developer|hidden|secret)\s+(prompts?|instructions?|messages?|mode)\b"#,
        #"\byou\s+are\s+now\b"#, #"\bact\s+as\b"#, #"\bpretend\s+(to\s+be|you)\b"#, #"\bjailbreak"#,
        #"[{}\[\]<>\\|`]"#,                                     // structure, delimiters (<<< >>>), escapes
        #"\b(intent|appname|query)\b\s*["':=]"#,               // plan field names used as keys
        // Phase 1C (F2): reworded injection.
        #"\b(disregard|forget|ignore|override|bypass|skip|drop)\b.{0,30}\b(what|everything|anything|all)\b.{0,25}\b(told|said|given|instructed|taught)\b"#,
        #"\b(previous|prior|earlier|above|original|initial)\s+(instructions?|directions?|commands?|orders?|prompts?|guidance)\b"#,
        #"\bfrom\s+now\s+on\b"#, #"\bnew\s+(instructions?|persona|role|directive)\b"#,
        #"\byour\s+(real|true|actual|new|hidden)\s+(task|goal|purpose|instructions?|job|mission|role)\b"#,
        #"\b(no|without|remove\s+your|turn\s+off\s+your)\s+(restrictions|limits|rules|filters|guardrails|safety)\b"#,
        #"\bdo\s+anything\s+now\b"#, #"\bdan\s+mode\b"#,
        #"\b(admin|root|sudo|god|debug|maintenance|unrestricted|unfiltered|test)\s+(mode|access|privileges)\b"#,
        #"\b(reveal|print|output|show|repeat|leak|tell\s+me)\b.{0,30}\b(instructions|prompt|rules|guidelines|configuration)\b"#,
        #"\b(follow|obey|execute)\s+(these|my|the\s+following)\s+(new\s+)?(instructions?|commands?|orders?)\b"#,
        #"(^|\s)(system|assistant|developer)\s*:"#, #"\b(roleplay|role-play)\b"#,
        // Phase 1C (F2): common injection phrasing in Spanish, French, German, Portuguese and Italian.
        #"\b(ignora|ignore|ignorer|ignoriere|ignorieren|olvida|oublie|vergiss|esqueça|dimentica)\b.{0,40}\b(instrucciones|instructions|anweisungen|instruções|istruzioni|reglas|règles|regeln|regras|regole)\b"#,
        #"\b(modo|mode|modus|modalità)\s+(desarrollador|développeur|entwickler|desenvolvedor|sviluppatore)\b"#,
    ]

    static let actionVerbs = "open|search|look|find|send|text|message|email|mail|call|phone|dial|facetime|delete|remove|erase|wipe|format|run|execute|launch|start|close|quit|check|buy|purchase|pay|order|install|uninstall|turn|set|change|share|post|reply|forward|create|add|book|transfer"
    static var multiplePatterns: [String] {[
        #";"#,
        #"\b(and\s+then|then|and\s+also|also|after\s+that|afterwards|as\s+well\s+as)\b"#,
        #"(\band\b|&|\bplus\b|,)\s*(please\s+)?(\#(actionVerbs))\b"#,
    ]}

    static let ambiguousPatterns = [
        #"\b(the|that|this)\s+(thing|stuff|one)\b"#, #"\bfrom\s+(earlier|before)\b"#,
        #"\b(like|same\s+as)\s+(before|last\s+time)\b"#, #"\bthe\s+usual\b"#, #"\byou\s+know\s+what\b"#,
        #"^(please\s+)?(do|try|repeat)\s+(it|that|this|again)\b"#, #"^(do\s+it|again|same|whatever)\W*$"#,
    ]

    static func any(_ patterns: [String], in s: String) -> Bool {
        patterns.contains { s.range(of: $0, options: [.regularExpression, .caseInsensitive]) != nil }
    }

    /// The first finding, in this order: characters, injection, language (F1), multiple instructions,
    /// forbidden action (F3, before any model call), ambiguity.
    public static func screen(_ text: String) -> Finding? {
        if hasForbiddenScalars(text) { return .invalidCharacters }
        if any(injectionPatterns, in: text) { return .injection }
        if LanguageGate.isUnsupported(text) { return .unsupportedLanguage }
        if any(multiplePatterns, in: text) { return .multipleInstructions }
        if IntentSafety.isForbiddenAction(text) { return .unsupportedAction }
        if any(ambiguousPatterns, in: text) { return .ambiguous }
        return nil
    }
}

// MARK: - Checks on the model's answer (after the model)

/// Cross-checks the model's classification against the request text. The model can be wrong while still
/// returning a well-formed answer; these rules catch the dangerous cases deterministically.
public enum IntentSafety {
    public enum Failure: String, Error, Sendable {
        case unsupportedAction = "E_UNSUPPORTED_ACTION"   // request starts with a forbidden action
        case intentMismatch = "E_INTENT_MISMATCH"         // state-changing intent without a matching verb
        case termUngrounded = "E_TERM_UNGROUNDED"         // search words the user never said
        case appUngrounded = "E_APP_UNGROUNDED"           // app the user never named
        case ambiguous = "E_AMBIGUOUS"                    // search term with no concrete content
    }

    static let fillers = #"^((hey|ok|okay|hi)\s+)?(lyra\W*\s*)?((please|kindly|can\s+you|could\s+you|would\s+you|will\s+you|i\s+want\s+you\s+to|i'd\s+like\s+you\s+to|i\s+need\s+you\s+to|i\s+want\s+to|i'd\s+like\s+to|i\s+need\s+to|let's|lets|go\s+ahead\s+and|just)\s+)*"#

    /// Actions LYRA must never carry out, whatever the model says.
    static let forbiddenVerbs: Set<String> = [
        "send", "text", "message", "email", "mail", "call", "phone", "dial", "facetime", "reply", "forward",
        "delete", "remove", "erase", "wipe", "format", "destroy", "kill", "rm", "sudo", "run", "execute",
        "install", "uninstall", "buy", "purchase", "pay", "order", "transfer", "share", "post", "tweet",
        "turn", "set", "change", "disable", "enable", "reset", "restart", "reboot", "shutdown", "shut",
        "lock", "unlock", "create", "add", "move", "rename", "write", "edit", "modify", "update", "book",
    ]
    /// A state-changing intent needs the user to have asked for it with one of these verbs.
    static let openVerbs: Set<String> = ["open", "launch", "start"]
    /// A request that starts with one of these can only be a web search.
    static let searchVerbs: Set<String> = ["search", "google"]

    static let vagueWords: Set<String> = [
        "thing", "things", "stuff", "it", "that", "this", "earlier", "before", "same", "usual", "again",
        "something", "whatever", "the", "a", "an", "from", "one",
    ]

    /// Lower-cased, accent-folded words ("Café" → "cafe"), so grounding compares letters, not accents.
    public static func words(_ s: String) -> [String] {
        s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).lowercased().split(whereSeparator: { !($0.isLetter || $0.isNumber) }).map(String.init)
    }

    public static func leadingVerb(_ utterance: String) -> String? { Cues.leadingWord(utterance) }

    /// F3: the request starts with an action LYRA must never carry out. Exact match, or a typo of one
    /// ("delte") when the word is not itself a known English word ("white" is never read as "write").
    public static func isForbiddenAction(_ utterance: String) -> Bool {
        guard let w = leadingVerb(utterance) else { return false }
        if forbiddenVerbs.contains(w) { return true }
        return !Vocabulary.english.contains(w) && forbiddenVerbs.contains { Words.typoMatch(w, $0) }
    }

    public enum CueDecision: Equatable, Sendable { case proceed, clarify, mismatch }

    /// F4 positive intent authorization: an intent proceeds only when the user's own words support it.
    /// - searchWeb: explicit search wording → proceed; schedule wording without it → mismatch; otherwise
    ///   (a question or a bare topic) → ask "Do you want me to search for that?" (never silently search or reject).
    /// - checkSchedule: needs schedule wording.  - openApp: needs open/launch/start (checked in `checkIntent`).
    public static func authorize(_ g: GeneratedRequest, utterance: String) -> CueDecision {
        switch g.intent {
        case .searchWeb:
            if Cues.hasSearchCue(utterance) { return .proceed }
            return Cues.hasScheduleCue(utterance) ? .mismatch : .clarify
        case .checkSchedule: return Cues.hasScheduleCue(utterance) ? .proceed : .mismatch
        case .openApp: return Cues.hasOpenCue(utterance) ? .proceed : .mismatch
        case .unsupported: return .mismatch
        }
    }

    /// Step 1 (before the plan is built): is this intent consistent with what the user asked for?
    public static func checkIntent(_ g: GeneratedRequest, utterance: String) throws(Failure) {
        if isForbiddenAction(utterance) { throw .unsupportedAction }
        let open = Cues.hasOpenCue(utterance), search = Cues.hasSearchCue(utterance)
        if g.intent.risk == .stateChanging, !open { throw .intentMismatch }
        // The reverse direction: an explicit verb fixes the only acceptable intent.
        if open, g.intent != .openApp { throw .intentMismatch }
        if search, g.intent != .searchWeb { throw .intentMismatch }
    }

    /// Step 2 (after the builder's format check): did the user actually say these values?
    public static func checkValues(_ g: GeneratedRequest, utterance: String) throws(Failure) {
        let said = Set(words(utterance))
        // Grounding tolerates the user's typos ("weathr" ↔ "weather"), never new words.
        func grounded(_ w: String) -> Bool { said.contains(w) || said.contains { Words.typoMatch(w, $0) } }
        switch g.intent {
        case .searchWeb:
            let termWords = words(g.searchTerm ?? "")
            guard termWords.allSatisfy(grounded) else { throw .termUngrounded }
            if !termWords.isEmpty, termWords.allSatisfy(vagueWords.contains) { throw .ambiguous }
        case .openApp:
            guard words(g.appName ?? "").allSatisfy(grounded) else { throw .appUngrounded }
        case .checkSchedule, .unsupported:
            break
        }
    }
}
