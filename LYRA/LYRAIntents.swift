import AppIntents
import LYRAKit

// Module 6: typed Shortcuts/Siri actions. Each one runs through every LYRAKit check (screen, plan builder,
// grounding, validator, confirmation) with no model call. The Action Button and Spotlight can run any of
// these App Shortcuts. Approved actions run for real: the schedule is read, and an approved search or "open
// Safari" is handed to the system to open, after the confirmation prompt.

/// Shared confirmation through the system prompt.
private func systemConfirmer<I: AppIntent>(_ intent: I) -> ClosureConfirmation {
    ClosureConfirmation { action in
        do {
            try await intent.requestConfirmation(actionName: action.kind == .clarification ? .search : .open,
                                                 dialog: "\(action.prompt)")
            return .confirmed
        } catch {
            return .declined
        }
    }
}

/// Runs an approved action and builds Siri's result: a dialog, plus the page to open when there is one.
/// A refusal or a declined confirmation is only spoken; nothing is opened.
func intentResult(_ o: Outcome) async -> some IntentResult & ProvidesDialog {
    guard let approved = o.approvedAction else { return .result(dialog: "\(o.summary)") }
    let r = await AppExecution.executor().execute(approved)
    if let link = r.link { return .result(opensIntent: OpenURLIntent(link), dialog: "\(r.message)") }
    return .result(dialog: "\(r.message)")
}

struct SearchWebIntent: AppIntent {
    static let title: LocalizedStringResource = "Search the Web with LYRA"
    static let description = IntentDescription("Checks the search terms, asks you to confirm, then opens the search in Safari.")
    static let openAppWhenRun = false

    @Parameter(title: "Search terms", requestValueDialog: "What should I search for?")
    var terms: String

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let o = await Pipeline.forApp(confirmer: systemConfirmer(self)).run(TypedRequest.searchWeb(terms))
        return await intentResult(o)
    }
}

struct CheckScheduleIntent: AppIntent {
    static let title: LocalizedStringResource = "Check My Schedule with LYRA"
    static let description = IntentDescription("Reads today's schedule (sample data until calendar access is granted, and it says so).")
    static let openAppWhenRun = false

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let o = await Pipeline.forApp(confirmer: NoConfirmation()).run(TypedRequest.checkSchedule)
        return await intentResult(o)
    }
}

struct OpenSafariIntent: AppIntent {
    static let title: LocalizedStringResource = "Open Safari with LYRA"
    static let description = IntentDescription("Asks for confirmation, then opens Safari.")
    static let openAppWhenRun = false

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let o = await Pipeline.forApp(confirmer: systemConfirmer(self)).run(TypedRequest.openApp("Safari"))
        return await intentResult(o)
    }
}

// Module 4: Sentinel entry point for Shortcuts personal automations ("When I receive an email/message…").
// The message text is untrusted data: it is classified, never executed, and it can never authorise an action.

struct ClassifyJobMessageIntent: AppIntent {
    static let title: LocalizedStringResource = "Check Message for Job News"
    static let description = IntentDescription("Classifies a message (interview, offer, recruiter, application update, decision). Never acts on its content.")
    static let openAppWhenRun = false

    @Parameter(title: "Sender") var sender: String
    @Parameter(title: "Subject", default: "") var subject: String
    @Parameter(title: "Message") var body: String

    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        let message = IncomingMessage(source: subject.isEmpty ? .messages : .mail, sender: String(sender.prefix(200)),
                                      subject: String(subject.prefix(300)), body: String(body.prefix(4_000)), receivedAt: Date())
        // Energy first: when the device is hot or in Low Power Mode, no language model (on-device rules and
        // classifiers only).
        let energy = EnergyState.current()
        let calm = energy.thermal == .nominal || energy.thermal == .fair
        let policy = AppSettings.policy()
        let sentinel = SentinelRuntime.sentinel(policy: policy, allowModel: calm && !energy.lowPowerMode)
        let r = await sentinel.process(message)
        guard let c = r.classification else { return .result(value: "duplicate", dialog: "Already seen.") }
        await MainActor.run { SentinelFeed.shared.add(message, r, isSample: false) }
        // Genuinely important news may ask the user to call LYRA (off by default; policy in ProactiveCallPolicy).
        // Never for suspicious messages or ones that try to instruct LYRA.
        var askedToCall = false
        if c.category.isImportant, !c.containsInstructions {
            let reason = CallReason(kind: .jobNews, urgency: r.urgency, key: ProactiveCaller.key(message.sender, message.subject))
            askedToCall = await ProactiveCaller.shared.consider(reason)
        }
        if !askedToCall, case .notifyNow(let n) = r.decision, AutomationsModel.jobAlertsOn, await SystemPermissions().state(of: .notifications) == .granted {
            try? await UserNotificationScheduler().schedule(id: "sentinel.\(UUID().uuidString)", title: n.title, body: n.body,
                                                            at: Date().addingTimeInterval(1))
        }
        #if os(iOS) && canImport(AlarmKit)
        let ringEnabled = UserDefaults.standard.bool(forKey: "ringUrgent")
        if await SentinelRuntime.ringer.shouldRing(r, enabled: ringEnabled, policy: policy, now: Date(), calendar: .current) {
            _ = await CallModel.ringForJobNews(scheduler: AlarmKitScheduler())
        }
        #endif
        return .result(value: c.category.rawValue, dialog: "\(c.category.label) (urgency: \(String(describing: r.urgency)))")
    }
}
