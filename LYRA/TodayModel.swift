import Foundation
import LYRAKit
import Observation
import UserNotifications

/// State for the Today screen (Module 3). No view code.
@MainActor @Observable
final class TodayModel {
    private(set) var briefing = ""
    private(set) var planMessages: [String] = []
    private(set) var scheduleNote = ""
    private(set) var pendingConfirmation: PendingAction?
    var morningHour = 7
    var morningMinute = 30
    var useAlarm = false
    private var continuation: CheckedContinuation<ConfirmationDecision, Never>?

    func load(_ kind: Briefing.Kind) async {
        let now = Date()
        let source = await PersonalSources.choose(using: SystemPermissions(), now: now)
        do {
            let b = try await BriefingBuilder.build(kind, source: source, now: now, calendar: .current)
            briefing = b.text                     // deterministic facts; rewording is optional and checked
        } catch {
            briefing = "I couldn't read your calendar or reminders. Nothing was changed."
        }
    }

    func startMyDay() async {
        let confirmer = ClosureConfirmation { [weak self] a in await self?.ask(a) ?? .declined }
        let r = await PlanRunner.run(PlanTemplates.startMyDay(), pipeline: Pipeline.forApp(confirmer: confirmer), approver: confirmer)
        planMessages = r.messages
    }

    func scheduleMorningBriefing() async {
        let schedule = BriefingSchedule(kind: .morning, hour: morningHour, minute: morningMinute, useAlarm: useAlarm)
        guard let fire = schedule.nextFire(after: Date(), calendar: .current) else { scheduleNote = "That time isn't valid."; return }
        if useAlarm {
            scheduleNote = "Alarm-style briefings use AlarmKit on iPhone (see LYRA Call). On this device the briefing is available in the app."
            return
        }
        guard await SystemPermissions().state(of: .notifications) == .granted else {
            scheduleNote = "Notifications aren't allowed for LYRA, so the briefing will wait for you in the app. You can allow notifications with the button below."
            return
        }
        do {
            try await UserNotificationScheduler().schedule(id: "briefing.morning", title: schedule.notificationTitle,
                                                           body: schedule.notificationBody, at: fire)
            scheduleNote = "Morning briefing scheduled for \(fire.formatted(date: .abbreviated, time: .shortened))."
        } catch {
            scheduleNote = "I couldn't schedule the briefing. Nothing was changed."
        }
    }

    /// User-initiated only.
    func allowNotifications() async {
        _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
    }

    func confirm() { resolve(.confirmed) }
    func cancel() { resolve(.declined) }

    private func ask(_ action: PendingAction) async -> ConfirmationDecision {
        await withCheckedContinuation { c in continuation = c; pendingConfirmation = action }
    }
    private func resolve(_ d: ConfirmationDecision) {
        pendingConfirmation = nil; continuation?.resume(returning: d); continuation = nil
    }
}
