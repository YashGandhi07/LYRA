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
    var hour = 7
    var minute = 0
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
        let voice = VoiceSelector.choose(from: SystemVoiceCatalog.installed())?.voice.identifier
        let c = LYRACall(purpose: purpose, session: session, output: SystemSpeaker(voiceIdentifier: voice)) {
            let now = Date()
            let source = await PersonalSources.choose(using: SystemPermissions(), now: now)
            switch purpose {
            case .morningBriefing: return (try? await BriefingBuilder.build(.morning, source: source, now: now, calendar: .current).text) ?? "I couldn't build your briefing."
            case .eveningSummary: return (try? await BriefingBuilder.build(.evening, source: source, now: now, calendar: .current).text) ?? "I couldn't build your summary."
            case .jobAlert: return "This is your LYRA job update alarm. The details are in the app; I don't read messages aloud on an alarm."
            }
        }
        call = c; inCall = true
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
        call = nil; inCall = false; lines = []
    }

    func scheduleMorningCall() async {
        let req = CallAlarmRequest(purpose: .morningBriefing, schedule: BriefingSchedule(kind: .morning, hour: hour, minute: minute, useAlarm: true))
        do throws(AlarmSchedulingError) {
            try await CallAlarms.schedule(req, with: scheduler)
            note = "LYRA alarm set for \(hour):\(String(format: "%02d", minute)). It rings as an alarm, never as a phone call."
        } catch {
            note = switch error {
            case .notAuthorized: "LYRA needs permission to set alarms. Tap “Allow alarms…” first."
            case .unavailable: "Alarms need an iPhone with iOS 26. On this device you can try a practice call."
            case .invalidSchedule: "That time isn't valid."
            case .dishonestTitle: "That alarm text isn't allowed."
            }
        }
    }

    /// User-initiated only (iPhone).
    func allowAlarms() async {
        #if os(iOS) && canImport(AlarmKit)
        _ = await AlarmKitScheduler().requestAuthorization()
        #endif
    }
}
