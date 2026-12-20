import Foundation

// Execution layer. The ONLY way to obtain something executable is an ALLOWED pipeline outcome:
// `ApprovedAction` has no public initializer, so no other layer (conversation, Sentinel, briefing, UI)
// can construct one. `LiveExecutor` carries actions out for real; `SimulatedExecutor` only describes them (tests,
// and practice plans).

/// An action that passed every check (screen, model checks, plan builder, validator, and confirmation or
/// clarification where required). Created only by `Outcome.approvedAction`.
public struct ApprovedAction: Sendable, Equatable {
    public let intent: LYRAIntent
    public let value: String          // search terms, or app name; "" for checkSchedule
    public let plan: String           // the exact plan the validator accepted
    public let validatorVerdict: String

    fileprivate init(intent: LYRAIntent, value: String, plan: String, validatorVerdict: String) {
        self.intent = intent; self.value = value; self.plan = plan; self.validatorVerdict = validatorVerdict
    }
}

extension Outcome {
    /// Non-nil only for an ALLOWED outcome with a plan whose validator verdict was also ALLOWED and matches.
    public var approvedAction: ApprovedAction? {
        guard isAllowed, let plan, let v = validatorVerdict, v == verdict, PlanValidator.isAllowed(v),
              PlanValidator.verdict(for: plan) == v,                         // re-validated, never trusted
              let intent = pendingAction?.intent else { return nil }
        let parts = v.split(separator: "|", maxSplits: 2).map(String.init)
        let value = intent == .checkSchedule ? "" : (parts.count > 2 ? parts[2] : "")
        return ApprovedAction(intent: intent, value: value, plan: plan, validatorVerdict: v)
    }
}

public struct ExecutionResult: Sendable, Equatable {
    public var simulated: Bool
    public var message: String
    /// A web page for the user to open. LYRA never opens it on its own: the app shows an "Open in Safari" button,
    /// and Siri hands it to the system only after the confirmation prompt.
    public var link: URL?
    public init(simulated: Bool, message: String, link: URL? = nil) {
        self.simulated = simulated; self.message = message; self.link = link
    }
}

/// Web addresses LYRA can hand to Safari. Built here from checked values only: the search term already matched
/// `PlanBuilder.termPattern`, and it is percent-encoded again. DuckDuckGo is used because it doesn't profile
/// searches; the page opens in Safari, outside LYRA, and LYRA itself makes no network request.
public enum WebLinks {
    public static let searchBase = "https://duckduckgo.com/"

    public static func search(_ term: String) -> URL? {
        guard (try? PlanBuilder.checkedTerm(term)) != nil, var c = URLComponents(string: searchBase) else { return nil }
        c.queryItems = [URLQueryItem(name: "q", value: term)]
        return c.url
    }

    /// Safari is the only app LYRA may open (the validator's rule). Opening a web page is how an app opens it.
    public static func app(_ name: String) -> URL? {
        name.caseInsensitiveCompare("Safari") == .orderedSame ? URL(string: searchBase) : nil
    }
}

/// Words for today's schedule, read from real data or the sample day (and then it says so).
public enum ScheduleSummary {
    public static func describe(_ events: [CalendarEvent], now: Date, isSample: Bool, calendar: Calendar = .current) -> String {
        let timed = events.filter { !$0.isAllDay && $0.end > now }.sorted { $0.start < $1.start }
        let allDay = events.filter(\.isAllDay)
        let note = isSample ? " (sample data: allow Calendar and Reminders in Settings to see your own)" : ""
        if timed.isEmpty && allDay.isEmpty { return "Your calendar is clear for the rest of today\(note)." }
        let fmt = Date.FormatStyle(date: .omitted, time: .shortened).locale(Locale(identifier: "en_US_POSIX"))
        var parts = timed.prefix(4).map { "\($0.start.formatted(fmt)) “\(String($0.title.prefix(60)))”" }
        if timed.count > 4 { parts.append("\(timed.count - 4) more") }
        let head = timed.isEmpty ? "No more timed events today" : "Coming up today: " + parts.joined(separator: ", ")
        let tail = allDay.isEmpty ? "" : ". All day: " + allDay.prefix(2).map { "“\(String($0.title.prefix(60)))”" }.joined(separator: ", ")
        return head + tail + note + "."
    }
}

/// Carries out an approved action. Implementations must not accept anything but `ApprovedAction`.
public protocol ActionExecutor: Sendable {
    func execute(_ action: ApprovedAction) async -> ExecutionResult
}

/// Carries actions out for real, within what an app is allowed to do:
/// - checkSchedule reads today's calendar (sample data until access is granted, and the reply says so);
/// - searchWeb and openApp prepare a Safari link that the user opens with a tap (or Siri's confirmation).
/// It never sends anything, never opens a page by itself and never changes data.
public struct LiveExecutor: ActionExecutor {
    let source: @Sendable () async -> any PersonalDataSource
    let now: @Sendable () -> Date
    let calendar: Calendar

    public init(calendar: Calendar = .current, now: @escaping @Sendable () -> Date = { Date() },
                source: @escaping @Sendable () async -> any PersonalDataSource) {
        self.source = source; self.now = now; self.calendar = calendar
    }

    public func execute(_ action: ApprovedAction) async -> ExecutionResult {
        switch action.intent {
        case .checkSchedule:
            let s = await source(), t = now()
            let day = DateInterval(start: calendar.startOfDay(for: t), duration: 86_400)
            guard let events = try? await s.events(in: day) else {
                return ExecutionResult(simulated: false, message: "I couldn't read your calendar just now. Nothing was changed.")
            }
            return ExecutionResult(simulated: s.isSimulated, message: ScheduleSummary.describe(events, now: t, isSample: s.isSimulated, calendar: calendar))
        case .searchWeb:
            guard let url = WebLinks.search(action.value) else { return ExecutionResult(simulated: false, message: Outcome.message(for: "E_TERM_INVALID")) }
            return ExecutionResult(simulated: false, message: "Here's a search for “\(action.value)”. Open it in Safari to see the results.", link: url)
        case .openApp:
            guard let url = WebLinks.app(action.value) else { return ExecutionResult(simulated: false, message: Outcome.message(for: "E_APP")) }
            return ExecutionResult(simulated: false, message: "Safari is ready. Tap Open to switch to it.", link: url)
        case .unsupported:
            return ExecutionResult(simulated: false, message: "Nothing to do.")
        }
    }
}

/// Describes what would happen and touches nothing. Used by tests and practice runs.
public struct SimulatedExecutor: ActionExecutor {
    public init() {}
    public func execute(_ action: ApprovedAction) async -> ExecutionResult {
        let text = switch action.intent {
        case .searchWeb: "Simulated: would search the web for “\(action.value)”."
        case .checkSchedule: "Simulated: would read today's schedule."
        case .openApp: "Simulated: would open \(action.value)."
        case .unsupported: "Nothing to do."
        }
        return ExecutionResult(simulated: true, message: text)
    }
}
