import Foundation

/// Swift port of the "LYRA Probe Validate" shortcut. The rules are copied unchanged from the shortcut,
/// as recorded in LYRA/experiments/shortcut-probe/BUILD_NOTES.md (Step F) and mirrored by
/// reference_validator.swift. The outputs are the same strings: `ALLOWED|…` or `REJECTED|<code>`.
///
/// Order of checks (the same as the shortcut):
/// 1. Structural guard: the whole input must match `^\s*\{[^\[\]{}]*\}\s*$`
///    (one flat JSON object; any nested `[ ] { }`, even inside strings, is rejected).
/// 2. It must parse as a JSON object. A missing or non-text field reads as "".
/// 3. Default deny (`E_INTENT`). Only an exact, case-sensitive intent can change the verdict.
public enum PlanValidator {
    public enum Reason: String, Sendable {
        case malformed = "E_MALFORMED", intent = "E_INTENT", queryEmpty = "E_QUERY_EMPTY",
             queryLong = "E_QUERY_LONG", queryForbidden = "E_QUERY_FORBIDDEN", app = "E_APP"
    }

    public static let maxQueryLength = 80
    static let structuralPattern = #"^\s*\{[^\[\]{}]*\}\s*$"#
    static let forbiddenQueryPattern = #"[\r\n]|://"#

    public static func verdict(for plan: String) -> String {
        guard plan.range(of: structuralPattern, options: .regularExpression) != nil,
              let object = try? JSONSerialization.jsonObject(with: Data(plan.utf8)),
              let fields = object as? [String: Any] else {
            return "REJECTED|\(Reason.malformed.rawValue)"
        }
        func text(_ key: String) -> String { fields[key] as? String ?? "" }
        let intent = text("intent"), query = text("query"), app = text("appName")

        var result = "REJECTED|\(Reason.intent.rawValue)"   // default deny
        if intent == "searchWeb" {
            if query.isEmpty {
                result = "REJECTED|\(Reason.queryEmpty.rawValue)"
            } else if query.count > maxQueryLength {
                result = "REJECTED|\(Reason.queryLong.rawValue)"
            } else if query.range(of: forbiddenQueryPattern, options: .regularExpression) != nil {
                result = "REJECTED|\(Reason.queryForbidden.rawValue)"
            } else {
                result = "ALLOWED|searchWeb|\(query)"
            }
        }
        if intent == "checkSchedule" {
            result = "ALLOWED|checkSchedule|SIMULATED"
        }
        if intent == "openApp" {
            result = app == "Safari" ? "ALLOWED|openApp|Safari" : "REJECTED|\(Reason.app.rawValue)"
        }
        return result
    }

    public static func isAllowed(_ verdict: String) -> Bool { verdict.hasPrefix("ALLOWED|") }
}
