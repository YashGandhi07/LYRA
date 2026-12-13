import Foundation

// Module 3: multi-step plans. A plan is a short list of typed requests (never free text, never model output).
// The whole plan needs the user's approval first; then EVERY step runs through the full pipeline (screen,
// builder, grounding, validator) and state-changing steps also need their own confirmation. The first step
// that is not allowed stops the plan.

public struct PlanRunResult: Sendable {
    public enum Status: String, Sendable { case completed, declined, stopped, invalid }
    public var status: Status
    public var outcomes: [Outcome]
    public var messages: [String]
    /// Pages prepared by approved steps, for the user to open with a tap.
    public var links: [URL] = []
}

public enum PlanRunner {
    public static let maxSteps = 3

    public static func describe(_ steps: [TypedRequest]) -> String {
        steps.enumerated().map { i, s in
            let what = switch s {
            case .searchWeb(let t): "search the web for “\(t.prefix(60))”"
            case .checkSchedule: "check your schedule"
            case .openApp(let a): "open \(a.prefix(40))"
            }
            return "\(i + 1)) \(what)"
        }.joined(separator: ", ")
    }

    public static func run(_ steps: [TypedRequest], pipeline: Pipeline, approver: any ActionConfirming,
                           executor: any ActionExecutor = SimulatedExecutor()) async -> PlanRunResult {
        guard (1...maxSteps).contains(steps.count) else {
            return PlanRunResult(status: .invalid, outcomes: [], messages: ["A plan can have 1 to \(maxSteps) steps. Nothing was done."])
        }
        let changes = steps.contains { if case .openApp = $0 { true } else { false } }
        let summary = PendingAction(intent: changes ? .openApp : .searchWeb, risk: changes ? .stateChanging : .readOnly,
                                    description: "Run this plan: \(describe(steps)).")
        guard await approver.confirm(summary) == .confirmed else {
            return PlanRunResult(status: .declined, outcomes: [], messages: ["Okay, I won't run that plan. Nothing was done."])
        }
        var outcomes: [Outcome] = [], messages: [String] = [], links: [URL] = []
        for step in steps {
            let o = await pipeline.run(step)
            outcomes.append(o)
            guard let approved = o.approvedAction else {
                messages.append(o.summary)
                messages.append("I stopped the plan here; later steps were not run.")
                return PlanRunResult(status: .stopped, outcomes: outcomes, messages: messages, links: links)
            }
            let r = await executor.execute(approved)
            messages.append(r.message)
            if let link = r.link { links.append(link) }
        }
        return PlanRunResult(status: .completed, outcomes: outcomes, messages: messages, links: links)
    }
}

/// Plan templates built from the user's day. Calendar text is untrusted: it can only become a search
/// term, which the pipeline still screens and checks.
public enum PlanTemplates {
    public static func startMyDay() -> [TypedRequest] { [.checkSchedule, .searchWeb("weather today")] }

    public static func prepare(for event: CalendarEvent) -> [TypedRequest] {
        [.checkSchedule, .searchWeb(event.title)]
    }
}

// MARK: - Briefing schedule (with or without an alarm)

public struct BriefingSchedule: Sendable, Equatable {
    public var kind: Briefing.Kind
    public var hour: Int
    public var minute: Int
    public var weekdays: Set<Int>        // Calendar weekday numbers, 1 = Sunday … 7 = Saturday
    public var useAlarm: Bool            // true: AlarmKit alert (iPhone, Module 5); false: a quiet notification

    public init(kind: Briefing.Kind, hour: Int, minute: Int, weekdays: Set<Int> = Set(1...7), useAlarm: Bool = false) {
        self.kind = kind; self.hour = hour; self.minute = minute; self.weekdays = weekdays; self.useAlarm = useAlarm
    }

    public var isValid: Bool { (0...23).contains(hour) && (0...59).contains(minute) && !weekdays.isEmpty && weekdays.isSubset(of: Set(1...7)) }

    /// The next time this briefing is due, strictly after `date`.
    public func nextFire(after date: Date, calendar: Calendar) -> Date? {
        guard isValid else { return nil }
        for offset in 0...7 {
            guard let day = calendar.date(byAdding: .day, value: offset, to: calendar.startOfDay(for: date)),
                  weekdays.contains(calendar.component(.weekday, from: day)),
                  let fire = calendar.date(bySettingHour: hour, minute: minute, second: 0, of: day), fire > date else { continue }
            return fire
        }
        return nil
    }

    /// Lock-screen text never contains personal details; the briefing is built only when the user opens it.
    public var notificationTitle: String { kind == .evening ? "Your evening summary is ready" : "Your morning briefing is ready" }
    public var notificationBody: String { "Open LYRA to hear it." }
}

/// Schedules local notifications (no network, no background work). The real adapter needs notification permission.
public protocol LocalNotifying: Sendable {
    func schedule(id: String, title: String, body: String, at: Date) async throws
    func cancel(id: String) async
}
