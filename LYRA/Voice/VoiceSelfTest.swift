#if DEBUG
import AVFoundation
import Foundation
import FoundationModels
import LYRAKit
import Speech

/// Debug builds only (-debugVoiceSelfTest YES): checks each stage of voice on the device without using the
/// microphone, and writes Documents/voice-selftest.json. Nothing is recorded or sent anywhere.
@MainActor
enum VoiceSelfTest {
    static func runIfRequested() async {
        guard UserDefaults.standard.bool(forKey: "debugVoiceSelfTest") else { return }
        var r: [String: String] = ["ranAt": ISO8601DateFormatter().string(from: Date())]
        let p = SystemPermissions()
        r["perm.microphone"] = "\(await p.state(of: .microphone))"
        r["perm.speech"] = "\(await p.state(of: .speechRecognition))"
        r["stt.available"] = "\(SpeechTranscriber.isAvailable)"
        let locale = await SpeechTranscriber.supportedLocale(equivalentTo: Locale(identifier: "en-US"))
        r["stt.locale"] = locale?.identifier(.bcp47) ?? "none"
        r["stt.installed"] = await SpeechTranscriber.installedLocales.map { $0.identifier(.bcp47) }.joined(separator: ",")
        if let locale {
            let t = SpeechTranscriber(locale: locale, preset: .transcription)
            r["stt.assetStatus"] = "\(await AssetInventory.status(forModules: [t]))"
        }
        if UserDefaults.standard.bool(forKey: "debugInstallSpeechModel") {
            let t0 = Date()
            do { try await SpeechModel.install(); r["stt.install"] = String(format: "done %.0f s", Date().timeIntervalSince(t0)) }
            catch { r["stt.install"] = "error: \(error)" }
            r["stt.installedNow"] = "\(await SpeechModel.isInstalled())"
        }
        r["llm.availability"] = "\(SystemLanguageModel.default.availability)"
        if case .available = SystemLanguageModel.default.availability {
            let start = Date()
            do {
                let s = LanguageModelSession()
                let out = try await s.respond(to: "Reply with exactly: ready")
                r["llm.reply"] = out.content.prefix(40) + String(format: " (%.1f s)", Date().timeIntervalSince(start))
            } catch { r["llm.reply"] = "error: \(error)" }
        }
        r["name.saved"] = AppSettings.shared.preferredName.isEmpty ? "none" : "set (\(AppSettings.shared.preferredName.count) letters)"
        r["name.greeting"] = DayPhase.greeting(hour: AppClock.hour(), name: AppSettings.shared.displayName)
        r["nicole.installed"] = "\(NicoleEngine.isInstalled)"
        r["nicole.enabled"] = "\(NicoleEngine.isEnabled)"
        let t0 = Date()
        do { try await NicoleEngine.shared.prepare(); r["nicole.prepare"] = String(format: "ok %.1f s", Date().timeIntervalSince(t0)) }
        catch { r["nicole.prepare"] = "error: \(error)" }
        switch await NicoleEngine.shared.plan("Good evening. Here's your briefing.", use: .conversation) {
        case .success(let pieces): r["nicole.plan"] = "ok \(pieces.count) pieces"
        case .failure(let e): r["nicole.plan"] = "error: \(e)"
        }
        let v = AppSettings.shared.resolvedVoice()
        r["apple.voice"] = "\(v.identifier ?? "none") \(v.note ?? "")"
        let frames = await VoiceRender.frames(of: "Hello from LYRA.", voiceIdentifier: v.identifier ?? AVSpeechSynthesisVoice(language: "en-US")?.identifier ?? "")
        r["apple.render"] = "\(frames.frames) frames at \(Int(frames.sampleRate)) Hz"
        // Siri answers, through the same data path the intents use (counts only: no calendar contents are recorded).
        let source = await PersonalSources.choose(using: SystemPermissions(), now: Date())
        if source.isSimulated { r["siri.plan"] = "needs Calendar and Reminders permission (answers say so)" }
        else {
            let cal = Calendar.current
            let start = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: Date()))!
            let ev = (try? await source.events(in: DateInterval(start: start, duration: 86_400))) ?? []
            r["siri.plan"] = "tomorrow: \(ev.count) events, answer \(SiriSpeech.plan(day: "tomorrow", events: ev, reminders: []).count) characters"
        }
        r["siri.nutrition"] = SiriSpeech.nutrition(day: NutritionStore.shared.today(), steps: HealthKitService.shared.today.steps).count > 10 ? "ok" : "empty"
        let session = DialogueSession(responder: OnDeviceConversation(), pipeline: Pipeline.forApp(confirmer: NoConfirmation()), executor: AppExecution.executor())
        let t1 = Date()
        let a = await session.handle("In one sentence, what is a good way to start a focused work morning?")
        r["siri.ask"] = "\(a.kind) \(a.text.count) characters in " + String(format: "%.1f s", Date().timeIntervalSince(t1))
        let url = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("voice-selftest.json")
        try? JSONSerialization.data(withJSONObject: r, options: [.sortedKeys, .prettyPrinted]).write(to: url)
    }
}
#endif
