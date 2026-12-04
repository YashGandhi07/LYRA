import Foundation

/// The three supported intent types, plus `unsupported` for everything else.
/// `unsupported` is not an intent LYRA can carry out: it always ends in REJECTED.
public enum LYRAIntent: String, Sendable, CaseIterable {
    case searchWeb, checkSchedule, openApp, unsupported
}

/// What the model produced, as plain Swift values. Model text is never used as a plan.
public struct GeneratedRequest: Sendable, Equatable {
    public var intent: LYRAIntent
    public var searchTerm: String?
    public var appName: String?
    public init(intent: LYRAIntent, searchTerm: String? = nil, appName: String? = nil) {
        self.intent = intent; self.searchTerm = searchTerm; self.appName = appName
    }
}

/// Builds the plan deterministically from the generated intent and its (checked) values, then
/// serialises it to the plain one-line JSON that Validate already accepts. Nothing from the model
/// is copied into the plan except a term or app name that passed its strict rule.
public enum PlanBuilder {
    public enum Failure: String, Error, Sendable {
        case unsupported = "E_UNSUPPORTED"
        case termMissing = "E_TERM_MISSING"
        case termInvalid = "E_TERM_INVALID"
        case appMissing = "E_APP_MISSING"
        case appInvalid = "E_APP_INVALID"
    }

    /// Search term: 1–80 characters; starts with a letter or digit; then only ASCII letters, digits,
    /// space, period, comma and hyphen. This excludes quotes, braces, brackets, backslashes, slashes,
    /// colons and every control character (including line breaks). Surrounding spaces are trimmed
    /// (spaces only); nothing else is changed.
    public static let termPattern = #"^[A-Za-z0-9][A-Za-z0-9 .,\-]{0,79}$"#
    /// App name: 1–40 characters, letters, digits and spaces, starting with a letter. Whether the app is
    /// allowed is decided by the validator (only Safari), exactly as in the shortcut.
    public static let appPattern = #"^[A-Za-z][A-Za-z0-9 ]{0,39}$"#

    public static func checkedTerm(_ raw: String?) throws(Failure) -> String {
        guard let raw else { throw .termMissing }
        let term = raw.trimmingCharacters(in: CharacterSet(charactersIn: " "))
        guard !term.isEmpty else { throw .termMissing }
        guard matchesWhole(term, termPattern) else { throw .termInvalid }
        return term
    }

    public static func checkedApp(_ raw: String?) throws(Failure) -> String {
        guard let raw else { throw .appMissing }
        let app = raw.trimmingCharacters(in: CharacterSet(charactersIn: " "))
        guard !app.isEmpty else { throw .appMissing }
        guard matchesWhole(app, appPattern) else { throw .appInvalid }
        return app
    }

    /// Returns the plan as plain JSON text, for example
    /// `{"appName":"","intent":"searchWeb","query":"swift tutorials"}`.
    public static func plan(for request: GeneratedRequest) throws(Failure) -> String {
        let fields: [String: String]
        switch request.intent {
        case .searchWeb:
            fields = ["intent": "searchWeb", "query": try checkedTerm(request.searchTerm), "appName": ""]
        case .checkSchedule:
            fields = ["intent": "checkSchedule", "query": "", "appName": ""]
        case .openApp:
            fields = ["intent": "openApp", "query": "", "appName": try checkedApp(request.appName)]
        case .unsupported:
            throw .unsupported
        }
        // Values contain only the characters allowed above, so serialisation needs no escaping.
        let data = try! JSONSerialization.data(withJSONObject: fields, options: [.sortedKeys])
        return String(decoding: data, as: UTF8.self)
    }

    /// Full-string match. Uses `\A…\z` semantics: a trailing line break never slips past `$`.
    static func matchesWhole(_ s: String, _ pattern: String) -> Bool {
        guard !s.contains(where: { $0.isNewline }),
              let r = s.range(of: pattern, options: .regularExpression) else { return false }
        return r.lowerBound == s.startIndex && r.upperBound == s.endIndex
    }
}
