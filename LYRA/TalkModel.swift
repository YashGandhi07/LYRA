import AVFoundation
import Foundation
import LYRAKit
import Observation
import Speech

/// State for the conversation screen (Module 2). No view code. The microphone runs only while the user
/// holds Talk; permissions are requested only when the user taps "Allow microphone and speech".
@MainActor @Observable
final class TalkModel {
    private(set) var transcript: [Turn] = []
    private(set) var state: DialogueState = .idle
    private(set) var notice: String?
    private(set) var pendingConfirmation: PendingAction?
    var typed = ""

    private var confirmationContinuation: CheckedContinuation<ConfirmationDecision, Never>?
    private var conversation: VoiceConversation?
    let voiceNote: String?

    init() {
        let choice = VoiceSelector.choose(from: SystemVoiceCatalog.installed())
        voiceNote = choice?.suggestion
        voiceIdentifier = choice?.voice.identifier
    }
    private let voiceIdentifier: String?

    private func current() -> VoiceConversation {
        if let conversation { return conversation }
        let pipeline = Pipeline.forApp(confirmer: ClosureConfirmation { [weak self] action in
            guard let self else { return .declined }
            return await self.presentConfirmation(action)
        })
        let session = DialogueSession(responder: OnDeviceConversation(), pipeline: pipeline)
        let c = VoiceConversation(session: session, input: OnDeviceListener(permissions: SystemPermissions()),
                                  output: SystemSpeaker(voiceIdentifier: voiceIdentifier))
        conversation = c
        return c
    }

    func talkPressed() async {
        let c = current()
        state = .listening
        let r = await c.talk()
        await refresh(c, r)
    }

    func talkReleased() async { await conversation?.release() }

    func send() async {
        let text = typed; typed = ""
        let c = current()
        let r = await c.type(text)
        await refresh(c, r)
    }

    func stopSpeaking() async { await conversation?.interrupt() }

    /// Ends the conversation and wipes its memory.
    func end() async {
        await conversation?.end()
        conversation = nil
        transcript = []; state = .idle; notice = nil
        resolveConfirmation(.declined)
    }

    /// User-initiated only.
    func requestVoicePermissions() async {
        _ = await AVAudioApplication.requestRecordPermission()
        _ = await withCheckedContinuation { (c: CheckedContinuation<SFSpeechRecognizerAuthorizationStatus, Never>) in
            SFSpeechRecognizer.requestAuthorization { c.resume(returning: $0) }
        }
    }

    func confirm() { resolveConfirmation(.confirmed) }
    func cancel() { resolveConfirmation(.declined) }

    private func refresh(_ c: VoiceConversation, _ r: DialogueResponse?) async {
        transcript = await c.transcript
        state = await c.state
        notice = (r?.kind == .refusal && transcript.last?.text != r?.text) ? r?.text : nil
    }

    private func presentConfirmation(_ action: PendingAction) async -> ConfirmationDecision {
        await withTaskCancellationHandler {
            await withCheckedContinuation { c in
                if Task.isCancelled { c.resume(returning: .timedOut); return }
                confirmationContinuation = c
                pendingConfirmation = action
            }
        } onCancel: {
            Task { @MainActor [weak self] in self?.resolveConfirmation(.timedOut) }
        }
    }

    private func resolveConfirmation(_ d: ConfirmationDecision) {
        pendingConfirmation = nil
        confirmationContinuation?.resume(returning: d)
        confirmationContinuation = nil
    }
}
