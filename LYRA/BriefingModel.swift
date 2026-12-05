import Foundation
import LYRAKit
import Observation
import UserNotifications

/// Today's schedule, priorities, focus periods and briefings (Home and Briefing tabs). No view code.
/// Uses sample data until the user allows both Calendar and Reminders in Settings; the UI says so.
@MainActor @Observable
final class BriefingModel {
    struct Focus: Identifiable, Equatable { let id = UUID(); var title: String; var start: Date; var minutes: Int }

    var kind: Briefing.Kind = Calendar.current.component(.hour, from: Date()) >= 17 ? .evening : .morning
    private(set) var isSimulated = true
    private(set) var lines: [String] = []
    private(set) var events: [CalendarEvent] = []
    private(set) var ranked: [RankedTask] = []
    private(set) var focus: [Focus] = []
    private(set) var loadError: String?
    private(set) var loadedAt: Date?
    private(set) var isSpeaking = false
    private(set) var planMessages: [String] = []
    private(set) var scheduleNote = ""
    private(set) var pendingConfirmation: PendingAction?
    var morningTime = Calendar.current.date(bySettingHour: 7, minute: 30, second: 0, of: Date()) ?? Date()

    private var continuation: CheckedContinuation<ConfirmationDecision, Never>?
    private var speaker: SystemSpeaker?

    func load() async {
        let now = Date(), cal = Calendar.current
        let source = await PersonalSources.choose(using: SystemPermissions(), now: now)
        isSimulated = source.isSimulated
        do {
            let day = DateInterval(start: cal.startOfDay(for: now), duration: 86_400)
            async let e = source.events(in: day)
            async let r = source.reminders()
            let (evs, rems) = try await (e, r)
            events = evs.sorted { $0.start < $1.start }
            ranked = Planner.prioritize(rems, now: now, calendar: cal)
            let blocks = Planner.freeBlocks(evs, day: now, from: now, calendar: cal)
            focus = Planner.suggest(ranked, into: blocks).map { Focus(title: $0.0.item.title, start: $0.1, minutes: $0.0.item.estimatedMinutes) }
            lines = try await BriefingBuilder.build(kind, source: source, now: now, calendar: cal).lines
            loadError = nil
        } catch {
            loadError = "I couldn't read your calendar or reminders. Nothing was changed."
        }
        loadedAt = now
    }

    var upcoming: [CalendarEvent] { events.filter { $0.end > Date() } }

    // MARK: Listening to the briefing

    func speak(settings: AppSettings) async {
        if isSpeaking { await stopSpeaking(); return }
        if lines.isEmpty { await load() }
        let s = SystemSpeaker(voiceIdentifier: settings.resolvedVoice().identifier, rateScale: settings.speechRate)
        speaker = s; isSpeaking = true
        _ = await s.speak(lines.joined(separator: " "))
        if speaker === s { isSpeaking = false; speaker = nil }
    }

    func stopSpeaking() async {
        await speaker?.stop()
        speaker = nil; isSpeaking = false
    }

    // MARK: Start my day (checks the schedule; the weather search is simulated: no network)

    func startMyDay() async {
        let confirmer = ClosureConfirmation { [weak self] a in await self?.ask(a) ?? .declined }
        let r = await PlanRunner.run(PlanTemplates.startMyDay(), pipeline: Pipeline.forApp(confirmer: confirmer), approver: confirmer)
        planMessages = r.messages
    }

    // MARK: Morning briefing notification

    func scheduleMorningBriefing() async {
        let parts = Calendar.current.dateComponents([.hour, .minute], from: morningTime)
        let schedule = BriefingSchedule(kind: .morning, hour: parts.hour ?? 7, minute: parts.minute ?? 30)
        guard let fire = schedule.nextFire(after: Date(), calendar: .current) else { scheduleNote = "That time isn't valid."; return }
        guard await SystemPermissions().state(of: .notifications) == .granted else {
            scheduleNote = "Notifications are off for LYRA, so the briefing will wait for you here. You can allow them in Settings → Permissions."
            return
        }
        do {
            try await UserNotificationScheduler().schedule(id: "briefing.morning", title: schedule.notificationTitle,
                                                           body: schedule.notificationBody, at: fire)
            scheduleNote = "Briefing reminder set for \(fire.formatted(date: .abbreviated, time: .shortened))."
        } catch {
            scheduleNote = "I couldn't schedule the reminder. Nothing was changed."
        }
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
