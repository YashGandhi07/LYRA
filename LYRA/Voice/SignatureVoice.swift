import Foundation
import LYRAKit
import LYRAVoice

/// LYRA's one voice: the owner-approved signature voice (20 Dec 2026), rendered on this device by Qwen3-TTS.
/// Installed into the build by scripts/install-signature-voice.sh; the reference clip never leaves the device.
/// There is no voice choice: when the signature voice can't speak, LYRA shows the reply as text instead of
/// switching to another voice (the owner's instruction).
enum SignatureVoice {
    static var assets: SignatureVoiceEngine.Assets? {
        #if targetEnvironment(simulator)
        return nil                                     // MLX needs the device GPU; the Simulator has none
        #endif
        guard let url = Bundle.main.url(forResource: "SignatureVoice", withExtension: "bundle") else { return nil }
        let a = SignatureVoiceEngine.Assets(folder: url)
        return a.isComplete ? a : nil
    }
    static var isInstalled: Bool { assets != nil }

    /// Loads the model in the background (a few seconds, once). Skipped in Low Power Mode until it is first needed.
    static func prepare(force: Bool = false) {
        guard let a = assets, force || !ProcessInfo.processInfo.isLowPowerModeEnabled else { return }
        Task(priority: .userInitiated) {
            let t0 = ContinuousClock.now
            do { try await SignatureVoiceEngine.shared.load(a); VoiceTrace.note("signature.loaded", "\(t0.duration(to: .now))") }
            catch { VoiceTrace.note("signature.loadFailed", String(describing: error)) }
        }
    }

    /// Frees about 1–2 GB when LYRA leaves the screen; reloaded on return.
    static func release() { Task { await SignatureVoiceEngine.shared.unload() } }

    /// Ensures the model is loaded; false when it can't be.
    static func ready() async -> Bool {
        guard let a = assets else { return false }
        do { try await SignatureVoiceEngine.shared.load(a); return true }
        catch { VoiceTrace.note("signature.loadFailed", String(describing: error)); return false }
    }
}
