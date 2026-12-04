import Foundation

// Module 5: LYRA Call. A system ALARM (AlarmKit on iPhone) rings; the user taps Answer; LYRA opens and talks
// through the briefing or alert, takes follow-up questions, and forgets everything when the user hangs up.
// It is never presented as a phone call: no CallKit, no "incoming call" wording, no caller ID.

public enum CallPurpose: String, Sendable, CaseIterable {
    case morningBriefing, eveningSummary, jobAlert
}

public enum CallPresentation {
    /// Alarm title on the lock screen: says it's a LYRA alarm; no personal details.
    public static func alertTitle(for purpose: CallPurpose) -> String {
        switch purpose {
        case .morningBriefing: "LYRA alarm: morning briefing"
        case .eveningSummary: "LYRA alarm: evening summary"
        case .jobAlert: "LYRA alarm: job update"
        }
    }
    public static let answerButton = "Answer"
    /// Wording that would make an alarm look like a real phone call. Never allowed.
    static let phoneCallWords = ["incoming call", "is calling", "caller", "phone call", "facetime", "missed call", "call from"]

    public static func isHonest(_ title: String) -> Bool {
        let t = title.lowercased()
        return t.contains("alarm") && !phoneCallWords.contains { t.contains($0) }
    }
}

public struct CallAlarmRequest: Sendable, Equatable {
    public var id: UUID
    public var purpose: CallPurpose
    public var schedule: BriefingSchedule
    public var title: String { CallPresentation.alertTitle(for: purpose) }
    public init(id: UUID = UUID(), purpose: CallPurpose, schedule: BriefingSchedule) {
        self.id = id; self.purpose = purpose; self.schedule = schedule
    }
}

/// System alarms. The real adapter is AlarmKit (iPhone only); it needs the user's AlarmKit permission.
public protocol AlarmScheduling: Sendable {
    func authorization() async -> PermissionState
    func schedule(_ request: CallAlarmRequest) async throws
    func cancel(id: UUID) async throws
}

public enum AlarmSchedulingError: Error, Equatable, Sendable { case notAuthorized, invalidSchedule, dishonestTitle, unavailable }

public enum CallAlarms {
    /// Validates and schedules. Refuses without permission, with an invalid time, or with call-like wording.
    public static func schedule(_ r: CallAlarmRequest, with scheduler: any AlarmScheduling) async throws(AlarmSchedulingError) {
        guard r.schedule.isValid else { throw .invalidSchedule }
        guard CallPresentation.isHonest(r.title) else { throw .dishonestTitle }
        guard await scheduler.authorization() == .granted else { throw .notAuthorized }
        do { try await scheduler.schedule(r) } catch let e as AlarmSchedulingError { throw e } catch { throw .unavailable }
    }
}

// MARK: - The answered call

public enum LYRACallState: String, Sendable { case ringing, talking, ended }

/// One answered LYRA Call. The opening is built when the user answers (no background work beforehand).
public actor LYRACall {
    public private(set) var state: LYRACallState = .ringing
    let purpose: CallPurpose
    let session: DialogueSession
    let output: any SpeechOutput
    let opening: @Sendable () async -> String

    public init(purpose: CallPurpose, session: DialogueSession, output: any SpeechOutput,
                opening: @escaping @Sendable () async -> String) {
        self.purpose = purpose; self.session = session; self.output = output; self.opening = opening
    }

    /// Builds the briefing now, remembers it for follow-ups (temporary memory only) and speaks it.
    public func answer() async -> String {
        guard state == .ringing else { return "" }
        state = .talking
        let text = await opening()
        await session.seed(Turn(.lyra, text))
        _ = await output.speak(text)
        return text
    }

    /// A follow-up question or request. Questions use the call's context; requests go through the full pipeline.
    public func followUp(_ text: String) async -> DialogueResponse {
        guard state == .talking else { return DialogueResponse(kind: .refusal, text: "This LYRA Call has ended.") }
        let r = await session.handle(text)
        _ = await output.speak(r.text)
        return r
    }

    /// Ends the call and discards its context.
    public func hangUp() async {
        guard state != .ended else { return }
        await output.stop()
        await session.end()
        state = .ended
    }
}
