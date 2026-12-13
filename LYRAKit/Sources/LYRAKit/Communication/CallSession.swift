import Foundation

// LYRA's voice communication engine: the parts that don't depend on any transport. A call is a real network audio
// session between the user's iPhone and an endpoint they paired (LYRA on their Mac). The phone network, FaceTime
// and alarms are not calls and never use this code. See docs/COMMUNICATION.md.

/// Who started the call. `toLYRA`: the user calls LYRA. `fromLYRA`: LYRA calls the user (proactive, opt-in only).
public enum CallDirection: String, Codable, Sendable { case toLYRA, fromLYRA }

public enum CallEndReason: String, Codable, Sendable, Equatable {
    case localHangUp, remoteHangUp, declined, unanswered, unreachable, connectionLost, authenticationFailed, timedOut, busy
    /// Whether this counts as the user saying no. A declined or ignored call is never retried automatically.
    public var userDidNotAnswer: Bool { self == .declined || self == .unanswered }
}

public enum CallState: Sendable, Equatable {
    case idle
    case dialing                  // user → LYRA: reaching the endpoint
    case ringing                  // LYRA → user: the phone is ringing
    case authenticating           // both sides prove they hold the pairing key
    case active                   // two-way audio
    case ended(CallEndReason)

    /// Whether a call screen should be showing.
    public var isLive: Bool { self == .dialing || self == .ringing || self == .authenticating || self == .active }
}

public enum CallEvent: Sendable, Equatable {
    case dial, incomingRing
    case answered, declined
    case transportReady, authenticated, authenticationFailed
    case localHangUp, remoteHangUp, transportLost
    case ringTimeout, connectTimeout, endpointBusy, endpointUnreachable
}

/// The call lifecycle as a pure function, so every transition is testable without audio or a network.
/// Anything not listed leaves the state unchanged; an ended call stays ended.
public enum CallMachine {
    public static let ringTimeout: Duration = .seconds(30)
    public static let connectTimeout: Duration = .seconds(10)
    /// The longest a single call may last; LYRA says goodbye and hangs up (protects battery and heat).
    public static let maxDuration: Duration = .seconds(20 * 60)

    public static func next(_ s: CallState, _ e: CallEvent) -> CallState {
        switch (s, e) {
        case (.idle, .dial): .dialing
        case (.idle, .incomingRing): .ringing
        case (.dialing, .transportReady): .authenticating
        case (.dialing, .endpointBusy): .ended(.busy)
        case (.dialing, .endpointUnreachable): .ended(.unreachable)
        case (.dialing, .connectTimeout): .ended(.timedOut)
        case (.ringing, .answered): .authenticating
        case (.ringing, .declined): .ended(.declined)
        case (.ringing, .ringTimeout): .ended(.unanswered)
        case (.authenticating, .authenticated): .active
        case (.authenticating, .authenticationFailed): .ended(.authenticationFailed)
        case (.authenticating, .connectTimeout): .ended(.timedOut)
        case (.ended, _): s
        case (_, .localHangUp): .ended(.localHangUp)
        case (_, .remoteHangUp): .ended(.remoteHangUp)
        case (.authenticating, .transportLost), (.active, .transportLost), (.dialing, .transportLost): .ended(.connectionLost)
        default: s
        }
    }

    /// Audio flows only in `active`. The microphone must be off in every other state.
    public static func microphoneAllowed(_ s: CallState) -> Bool { s == .active }
}

// MARK: - Proactive calls (LYRA → user)

/// Why LYRA wants to call. The lock-screen text never contains personal details.
public struct CallReason: Codable, Sendable, Equatable {
    public enum Kind: String, Codable, Sendable, CaseIterable {
        case wakeUp, appointment, deadline, importantMessage, jobNews, scheduledConversation
        public var spokenOpening: String {
            switch self {
            case .wakeUp: "it's the wake-up call you asked for"
            case .appointment: "you have an appointment coming up"
            case .deadline: "a deadline is close"
            case .importantMessage: "a message arrived that looks important"
            case .jobNews: "there's news about a job application"
            case .scheduledConversation: "it's the time you set for us to talk"
            }
        }
        /// Asked for by the user at a set time, so it isn't held back by urgency or quiet hours.
        public var isUserScheduled: Bool { self == .wakeUp || self == .scheduledConversation }
    }
    public var kind: Kind
    public var urgency: Urgency
    /// Identifies the underlying item (an event, a message) so the same thing never rings twice.
    public var key: String

    public init(kind: Kind, urgency: Urgency, key: String) { self.kind = kind; self.urgency = urgency; self.key = key }

    /// Notification text when LYRA asks the user to call. Generic on purpose: it can show on a locked screen.
    public var requestTitle: String { "LYRA would like to talk" }
    public var requestBody: String {
        switch kind {
        case .wakeUp: "Your wake-up call. Tap Call LYRA when you're ready."
        case .appointment: "About an appointment coming up. Tap Call LYRA to talk it through."
        case .deadline: "About a deadline that's close. Tap Call LYRA to talk it through."
        case .importantMessage: "A message arrived that looks important. Tap Call LYRA to hear about it."
        case .jobNews: "There's news about a job application. Tap Call LYRA to hear about it."
        case .scheduledConversation: "It's the time you set to talk. Tap Call LYRA."
        }
    }

    /// What LYRA says first when the user calls because LYRA asked: an AI, and why it asked.
    public static func requestedCallGreeting(_ kind: Kind) -> String {
        "Hi, it's LYRA, your AI assistant. Thanks for calling. I wanted to talk because \(kind.spokenOpening)."
    }

    /// LYRA always says first that it is an AI assistant, and why it called.
    public func introduction(name: String) -> String {
        let n = UserName.normalized(name)
        return "Hi\(n.isEmpty ? "" : " \(n)"), it's LYRA, your AI assistant. I'm calling because \(kind.spokenOpening). Do you have a moment?"
    }
}

public struct ProactiveCallSettings: Codable, Sendable, Equatable {
    public var enabled = false                    // off until the user turns it on
    public var minimumUrgency: Urgency = .high
    public var quietStartHour = 22, quietEndHour = 7
    public var maxCallsPerDay = 3
    public var minimumGapMinutes = 60
    public init() {}
}

/// What happened to past proactive calls (kept 30 days, on the device; no audio, no transcript).
public struct CallLedger: Codable, Sendable, Equatable {
    public struct Entry: Codable, Sendable, Equatable {
        public var date: Date
        public var reason: CallReason
        public var outcome: CallEndReason?        // nil while ringing
        public init(date: Date, reason: CallReason, outcome: CallEndReason?) { self.date = date; self.reason = reason; self.outcome = outcome }
    }
    public static let retention: TimeInterval = 30 * 86_400
    public static let maxEntries = 500
    public private(set) var entries: [Entry] = []
    public init(entries: [Entry] = []) { self.entries = entries }

    public mutating func record(_ e: Entry, now: Date) {
        entries.append(e)
        entries.removeAll { now.timeIntervalSince($0.date) > Self.retention }
        if entries.count > Self.maxEntries { entries.removeFirst(entries.count - Self.maxEntries) }
    }

    /// Sets what happened to the most recent entry for this item. Unknown keys change nothing.
    public mutating func setOutcome(key: String, _ outcome: CallEndReason) {
        guard let i = entries.lastIndex(where: { $0.reason.key == key }) else { return }
        entries[i].outcome = outcome
    }
}

public enum ProactiveCallDecision: Sendable, Equatable {
    case call
    case notifyInstead(String)    // a quiet notification, with the reason a call wasn't made
    case suppress(String)         // nothing at all
}

/// Decides whether LYRA may ring the user. Calling is off by default, held back in quiet hours, limited per day,
/// spaced out, never repeated for the same item, and never retried after a decline or a missed call.
public enum ProactiveCallPolicy {
    public static func decide(_ reason: CallReason, settings: ProactiveCallSettings, ledger: CallLedger,
                              endpointPaired: Bool, now: Date, calendar: Calendar) -> ProactiveCallDecision {
        guard settings.enabled else { return .suppress("Calls from LYRA are off.") }
        guard endpointPaired else { return .notifyInstead("No paired LYRA endpoint, so LYRA can't call.") }
        let recent = ledger.entries.filter { now.timeIntervalSince($0.date) < 86_400 && $0.date <= now }
        if ledger.entries.contains(where: { $0.reason.key == reason.key && now.timeIntervalSince($0.date) < 7 * 86_400 }) {
            return .suppress("LYRA already called about this.")
        }
        if !reason.kind.isUserScheduled {
            guard reason.urgency >= settings.minimumUrgency else { return .notifyInstead("Not urgent enough for a call.") }
            if inQuietHours(now, settings, calendar) { return .notifyInstead("Quiet hours.") }
            if recent.contains(where: { $0.outcome?.userDidNotAnswer == true }) {
                return .notifyInstead("You didn't take LYRA's last call, so it won't call again today.")
            }
        }
        if recent.count >= settings.maxCallsPerDay { return .notifyInstead("Daily call limit reached.") }
        if let last = recent.map(\.date).max(), now.timeIntervalSince(last) < Double(settings.minimumGapMinutes) * 60 {
            return .notifyInstead("LYRA called recently.")
        }
        return .call
    }

    static func inQuietHours(_ date: Date, _ s: ProactiveCallSettings, _ cal: Calendar) -> Bool {
        let h = cal.component(.hour, from: date)
        if s.quietStartHour == s.quietEndHour { return false }
        return s.quietStartHour < s.quietEndHour ? (h >= s.quietStartHour && h < s.quietEndHour)
                                                 : (h >= s.quietStartHour || h < s.quietEndHour)
    }
}

/// After a missed proactive call the user may call back. LYRA remembers why it called for a short while only.
public struct CallbackContext: Sendable, Equatable {
    public static let lifetime: TimeInterval = 2 * 3_600
    public var reason: CallReason
    public var missedAt: Date
    public init(reason: CallReason, missedAt: Date) { self.reason = reason; self.missedAt = missedAt }
    public func isValid(now: Date) -> Bool { now >= missedAt && now.timeIntervalSince(missedAt) <= Self.lifetime }
    public var greeting: String { "Thanks for calling back. I called earlier because \(reason.kind.spokenOpening)." }
}
