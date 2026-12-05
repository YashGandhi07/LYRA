import Foundation
import LYRAKit
import Observation

/// State for the LYRA Call screen (Module 5). No view code.
@MainActor @Observable
final class CallModel {
    private(set) var lines: [String] = []
    private(set) var inCall = false
    private(set) var note = ""
    var followUpText = ""
    var alarmTime = Calendar.current.date(bySettingHour: 7, minute: 0, second: 0, of: Date()) ?? Date()
    private(set) var purpose: CallPurpose?
    private var call: LYRACall?

    var scheduler: any AlarmScheduling {
        #if os(iOS) && canImport(AlarmKit)
        AlarmKitScheduler()
        #else
        NoAlarms()
        #endif
    }

    /// Answer (from the alarm) or a practice call from the screen.
    func answer(_ purpose: CallPurpose) async {
        guard call == nil else { return }
        let session = DialogueSession(responder: OnDeviceConversation(), pipeline: Pipeline.forApp(confirmer: NoConfirmation()))
        let settings = AppSettings.shared
        let voice = settings.resolvedVoice().identifier
        let jobSummary = SentinelFeed.shared.latestImportantSummary(showSender: settings.showSenderInAlerts)
        let c = LYRACall(purpose: purpose, session: session, output: SystemSpeaker(voiceIdentifier: voice, rateScale: settings.speechRate)) {
            let now = Date()
            let source = await PersonalSources.choose(using: SystemPermissions(), now: now)
            switch purpose {
            case .morningBriefing: return (try? await BriefingBuilder.build(.morning, source: source, now: now, calendar: .current).text) ?? "I couldn't build your briefing."
            case .eveningSummary: return (try? await BriefingBuilder.build(.evening, source: source, now: now, calendar: .current).text) ?? "I couldn't build your summary."
            case .jobAlert: return jobSummary ?? "This is your LYRA job update alarm, but the update is no longer in memory. Check Sentinel in LYRA."
            }
        }
        call = c; inCall = true; self.purpose = purpose
        lines = ["LYRA: " + (await c.answer())]
    }

    func send() async {
        guard let call, !followUpText.isEmpty else { return }
        let t = followUpText; followUpText = ""
        let r = await call.followUp(t)
        lines += ["You: " + t, "LYRA: " + r.text]
    }

    /// Hang up: speech stops and the call's context is discarded.
    func hangUp() async {
        await call?.hangUp()
        call = nil; inCall = false; lines = []; purpose = nil
    }

    func scheduleMorningCall() async {
        let parts = Calendar.current.dateComponents([.hour, .minute], from: alarmTime)
        let hour = parts.hour ?? 7, minute = parts.minute ?? 0
        let req = CallAlarmRequest(purpose: .morningBriefing, schedule: BriefingSchedule(kind: .morning, hour: hour, minute: minute, useAlarm: true))
        do throws(AlarmSchedulingError) {
            try await CallAlarms.schedule(req, with: scheduler)
            note = "LYRA alarm set for \(hour):\(String(format: "%02d", minute)). It rings as an alarm, never as a phone call."
        } catch {
            note = switch error {
            case .notAuthorized: "LYRA needs permission to set alarms. Allow it in Settings → Permissions."
            case .unavailable: "Alarms need an iPhone with iOS 26. On this device you can try a practice call."
            case .invalidSchedule: "That time isn't valid."
            case .dishonestTitle: "That alarm text isn't allowed."
            }
        }
    }

    var alarmPermission: PermissionState { get async { await scheduler.authorization() } }

    /// Rings a one-off LYRA alarm for urgent job news (called from the Sentinel Shortcuts action). Returns a note.
    static func ringForJobNews(scheduler: any AlarmScheduling) async -> String? {
        let daily = BriefingSchedule(kind: .morning, hour: 7, minute: 0, useAlarm: true)
        let req = CallAlarmRequest(purpose: .jobAlert, schedule: daily, fireAt: Date().addingTimeInterval(5))
        do throws(AlarmSchedulingError) { try await CallAlarms.schedule(req, with: scheduler); return nil }
        catch { return "LYRA couldn't ring (\(error))." }
    }

    /// User-initiated only (iPhone).
    func allowAlarms() async {
        #if os(iOS) && canImport(AlarmKit)
        _ = await AlarmKitScheduler().requestAuthorization()
        #endif
    }
}
