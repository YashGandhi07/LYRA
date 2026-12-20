import Foundation

// Module 2: turn-taking. A pure state machine (testable without audio) plus a driver that connects
// push-to-talk listening, the dialogue session and speech output. The microphone is used only between
// `talk()` and the end of that one utterance; there is no wake word and no background listening.

public enum DialogueState: String, Sendable, Equatable { case idle, listening, thinking, speaking }

public enum DialogueEvent: Sendable, Equatable {
    case talkPressed          // user starts a turn (also barge-in while LYRA speaks)
    case heard(String)        // one utterance finished
    case heardNothing         // listening ended with no words, an error, or the time limit
    case replyReady           // text to speak is ready
    case speechEnded          // finished or interrupted
    case cancel               // user cancels / conversation ends
}

public enum DialogueEffect: Sendable, Equatable {
    case startListening, stopSpeaking, handle(String), speak, none
}

public enum TurnTaking {
    /// Next state and the effect to perform. Unexpected events are ignored (no effect), never crash.
    public static func next(_ s: DialogueState, _ e: DialogueEvent) -> (DialogueState, DialogueEffect) {
        switch (s, e) {
        case (_, .cancel): return (.idle, s == .speaking ? .stopSpeaking : .none)
        case (.idle, .talkPressed): return (.listening, .startListening)
        case (.speaking, .talkPressed): return (.listening, .stopSpeaking)          // barge-in, then listen
        case (.listening, .heard(let t)): return (.thinking, .handle(t))
        case (.listening, .heardNothing): return (.idle, .none)
        case (.thinking, .replyReady): return (.speaking, .speak)
        case (.speaking, .speechEnded): return (.idle, .none)
        default: return (s, .none)
        }
    }
}

/// Drives one spoken conversation. Each `talk()` is one user turn and one LYRA turn.
public actor VoiceConversation {
    public private(set) var state: DialogueState = .idle
    /// What the last spoken turn heard; nil if it heard nothing (or before the first turn).
    public private(set) var lastHeard: String?
    public private(set) var transcript: [Turn] = []          // what the screen shows; cleared by end()
    let session: DialogueSession
    let input: any SpeechInput
    let output: any SpeechOutput
    let maxListen: Duration
    private var speaking: Task<SpeechEnd, Never>?
    /// Answers some questions from the app's own data instead of the model (health and nutrition), so that data
    /// never enters the model's context. Returns nil to let the question take the usual path.
    private var localAnswer: (@Sendable (String) async -> String?)?
    public func setLocalAnswer(_ f: (@Sendable (String) async -> String?)?) { localAnswer = f }

    public init(session: DialogueSession, input: any SpeechInput, output: any SpeechOutput, maxListen: Duration = .seconds(15)) {
        self.session = session; self.input = input; self.output = output; self.maxListen = maxListen
    }

    /// Push-to-talk. While LYRA is speaking this interrupts her first (barge-in).
    /// Returns LYRA's answer (also spoken), or nil if nothing was heard.
    @discardableResult
    public func talk() async -> DialogueResponse? {
        let (s1, effect) = TurnTaking.next(state, .talkPressed)
        guard s1 == .listening else { return nil }            // already listening or thinking: ignore
        lastHeard = nil
        if effect == .stopSpeaking { await stopSpeech() }
        state = .listening
        let heard: String
        do { heard = try await input.listen(maxDuration: maxListen); lastHeard = heard }
        catch {
            state = TurnTaking.next(state, .heardNothing).0
            return DialogueResponse(kind: .refusal, text: error.message)
        }
        return await respond(to: heard)
    }

    /// Typed turn (same path as speech, without the microphone).
    @discardableResult
    public func type(_ text: String) async -> DialogueResponse? {
        guard state == .idle || state == .speaking else { return nil }
        if state == .speaking { await stopSpeech() }
        state = .listening
        return await respond(to: text)
    }

    /// Release of the talk button.
    public func release() async { await input.stopListening() }

    /// Returns when the current reply has finished playing or was interrupted (at once if nothing is playing).
    /// Awaits the speech task itself: no polling.
    public func speechFinished() async { _ = await speaking?.value }

    /// Barge-in without starting a new turn.
    public func interrupt() async {
        guard state == .speaking else { return }
        await stopSpeech()
    }

    /// Cancels the speaking task as well as calling stop(): a barge-in can arrive after the reply is ready but
    /// before speech has actually started, when stop() alone has nothing to stop.
    private func stopSpeech() async {
        let task = speaking
        task?.cancel()
        await output.stop()
        _ = await task?.value
        if speaking == task { speaking = nil }
    }

    private func respond(to heard: String) async -> DialogueResponse {
        state = TurnTaking.next(state, .heard(heard)).0                   // thinking
        let output = self.output
        let style = DeliveryStyle.choose(userText: heard)
        await output.setStyle(style)
        // Streaming: the first checked piece starts playing while the model is still writing the rest.
        let (pieces, feed) = AsyncStream<String>.makeStream()
        let task = Task { await output.speak(pieces: pieces) }
        speaking = task
        state = TurnTaking.next(state, .replyReady).0                     // speaking (as soon as audio is ready)
        let r: DialogueResponse
        if let local = await localAnswer?(heard) {
            r = DialogueResponse(kind: .reply, text: local); feed.yield(local)
        } else {
            r = await session.handleStreaming(heard) { feed.yield($0) }
        }
        feed.finish()
        transcript.append(Turn(.user, heard)); transcript.append(Turn(.lyra, r.text))
        if transcript.count > DialogueSession.memoryTurns { transcript.removeFirst(transcript.count - DialogueSession.memoryTurns) }
        Task { [weak self] in
            _ = await task.value
            await self?.speechDone(task)
        }
        return r
    }

    private func speechDone(_ task: Task<SpeechEnd, Never>) {
        guard speaking == task else { return }
        speaking = nil
        state = TurnTaking.next(state, .speechEnded).0
    }

    /// Ends the conversation: stops speech, wipes on-screen transcript and the session's memory.
    public func end() async {
        if state == .speaking { await stopSpeech() }
        await input.stopListening()
        state = .idle
        lastHeard = nil
        transcript.removeAll()
        await session.end()
    }
}
