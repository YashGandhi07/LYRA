import Foundation
import LYRAKit
import Observation

/// Today's schedule, priorities, focus periods and briefings (Home and Briefing tabs). No view code.
/// Uses sample data until the user allows both Calendar and Reminders in Settings; the UI says so.
@MainActor @Observable
final class BriefingModel {
    struct Focus: Identifiable, Equatable { let id = UUID(); var title: String; var start: Date; var minutes: Int }

    var kind: Briefing.Kind = AppClock.hour() >= 17 ? .evening : .morning
    private(set) var isSimulated = true
    private(set) var lines: [String] = []
    private(set) var events: [CalendarEvent] = []
    private(set) var ranked: [RankedTask] = []
    private(set) var focus: [Focus] = []
    private(set) var loadError: String?
    private(set) var loadedAt: Date?
    private(set) var isSpeaking = false
    private(set) var planMessages: [String] = []
    private(set) var planLinks: [URL] = []
    private(set) var pendingConfirmation: PendingAction?
    private(set) var changeError: String?
    private let writer: any ReminderWriting = EventKitReminderWriter()

    private var continuation: CheckedContinuation<ConfirmationDecision, Never>?
    private var speaker: NicoleSpeaker?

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
            // Real weather only (Settings → Weather); never a guess.
            if let w = WeatherService.shared.current {
                lines.insert(WeatherPolicy.spokenLine(w, temperature: Temperature.spoken), at: min(1, lines.count))
            }
            // Health only if the user turned it on (You → Health & Nutrition → Apple Health → Daily Briefing).
            if UserDefaults.standard.bool(forKey: "briefing.includeHealth") {
                let health = HealthKitService.shared
                await health.refreshIfStale(now: now)
                let days = NutritionStore.shared.days(2, now: now)
                if let l = HealthBriefing.line(yesterday: days.first, sleep: health.sleepLastNight, healthConnected: health.state == .connected) {
                    lines.append(l)
                }
            }
            loadError = nil
        } catch {
            loadError = "I couldn't read your calendar or reminders. Nothing was changed."
        }
        loadedAt = now
    }

    var upcoming: [CalendarEvent] { events.filter { $0.end > Date() } }

    // MARK: Changes (one tap each, real reminders only)

    /// Adds a reminder. Returns a message for the sheet when it can't, or nil when it was saved.
    func addReminder(_ draft: ReminderDraft) async -> String? {
        guard !isSimulated else { return ChangeError.sampleData.message }
        do {
            let clean = try draft.validated(now: Date())
            _ = try await writer.add(clean)
        } catch let p as ReminderDraft.Problem {
            return p.rawValue
        } catch let e as ChangeError {
            return e.message
        } catch {
            return ChangeError.failed.message
        }
        await load()
        return nil
    }

    /// Marks a reminder done (or not). Returns whether it worked; `changeError` says why not.
    @discardableResult
    func setCompleted(_ task: RankedTask, _ done: Bool) async -> Bool {
        guard !isSimulated, let id = task.item.identifier else { changeError = ChangeError.sampleData.message; return false }
        do {
            try await writer.setCompleted(id, done)
            changeError = nil
        } catch {
            changeError = error.message
            return false
        }
        await load()
        return true
    }

    // MARK: Listening to the briefing

    func speak(settings: AppSettings) async {
        if isSpeaking { await stopSpeaking(); return }
        if lines.isEmpty { await load() }
        let s = settings.makeSpeaker(.briefing)
        speaker = s; isSpeaking = true
        _ = await s.speak(lines.joined(separator: " "))
        if speaker === s { isSpeaking = false; speaker = nil }
    }

    func stopSpeaking() async {
        await speaker?.stop()
        speaker = nil; isSpeaking = false
    }

    // MARK: Start my day (reads the schedule, prepares a search to open in Safari)

    func startMyDay() async {
        let confirmer = ClosureConfirmation { [weak self] a in await self?.ask(a) ?? .declined }
        let r = await PlanRunner.run(PlanTemplates.startMyDay(), pipeline: Pipeline.forApp(confirmer: confirmer), approver: confirmer,
                                  executor: AppExecution.executor())
        planMessages = r.messages
        planLinks = r.links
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

/// Temperatures in the user's preferred unit, from Open-Meteo's Celsius.
enum Temperature {
    static func short(_ celsius: Double) -> String {
        Measurement(value: celsius, unit: UnitTemperature.celsius)
            .formatted(.measurement(width: .narrow, usage: .weather, numberFormatStyle: .number.precision(.fractionLength(0))))
    }
    static func spoken(_ celsius: Double) -> String {
        Measurement(value: celsius, unit: UnitTemperature.celsius)
            .formatted(.measurement(width: .wide, usage: .weather, numberFormatStyle: .number.precision(.fractionLength(0))))
    }
}
