import AVFoundation
import Foundation
import LYRAKit
import Observation
import Speech
import Synchronization

/// One conversation, shared by the Chat tab and the voice screen (typed and spoken turns share the same short
/// memory). No view code. The microphone is on only during a voice turn on the open voice screen; it stops by
/// itself when the user stops talking, and never runs in the background.
@MainActor @Observable
final class TalkModel {
    struct Message: Identifiable, Equatable {
        enum Role: Equatable { case user, lyra, notice }
        let id = UUID()
        var role: Role
        var text: String
        var kind: DialogueResponse.Kind?
        var updates: [SentinelFeed.Item] = []     // career-update cards attached to a local answer
        var card: ResponseCard?                    // a live schedule or task card under the reply
        var link: URL?                             // an approved search: opened only when the user taps Open
        var time = Date()
    }

    /// Set when the user asked to log a meal; the root view (or the voice screen) opens the logging sheet with it.
    /// Nothing is saved until the user confirms there.
    struct MealLogRequest: Identifiable, Equatable { let id = UUID(); var text: String }
    var mealToLog: MealLogRequest?

    /// When the conversation started (shown at the top of Chat).
    private(set) var startedAt: Date?

    private(set) var messages: [Message] = []
    private(set) var state: DialogueState = .idle
    private(set) var pendingConfirmation: PendingAction?
    private(set) var level: Float = 0
    /// When LYRA last started a spoken word (drives the orb while she speaks).
    private(set) var lastWord: Date?
    private(set) var handsFreeRunning = false
    var typed = ""
    var isMuted = false {
        didSet {
            mute.set(isMuted)
            if isMuted { Task { await stopSpeaking() } }
        }
    }
    /// The voice screen is showing. Voice turns only run while it is.
    var voiceScreenOpen = false

    static let maxMessages = 60                      // the on-screen log is bounded too
    static let maxHandsFreeTurns = 12

    private var confirmationContinuation: CheckedContinuation<ConfirmationDecision, Never>?
    private var conversation: VoiceConversation?
    private let mute = MuteFlag()
    private var nicole: NicoleSpeaker?

    /// The loudness of LYRA's voice as it is played (Nicole only), for the waveform. nil otherwise.
    func speechLevel() -> Float? { state == .speaking ? nicole?.playbackLevel() : nil }
    private let settings: AppSettings

    init(settings: AppSettings = .shared) { self.settings = settings }

    var availabilityMessage: String? {
        if case .unavailable(let why) = OnDeviceGenerator.availability() { return why }
        return nil
    }

    // MARK: Conversation

    private func current() -> VoiceConversation {
        if let conversation { return conversation }
        let pipeline = Pipeline.forApp(confirmer: ClosureConfirmation { [weak self] action in
            guard let self else { return .declined }
            return await self.presentConfirmation(action)
        })
        let session = DialogueSession(responder: OnDeviceConversation(), pipeline: pipeline, executor: AppExecution.executor())
        let inner = settings.makeSpeaker()
        nicole = inner
        inner.onWord = { [weak self] in self?.lastWord = Date() }
        let speaker = MutableSpeaker(inner: inner, muted: mute)
        let listener = OnDeviceListener(permissions: SystemPermissions(), endpointer: SilenceEndpointer(trailingSilence: 1.0)) { [weak self] level in
            Task { @MainActor in self?.level = level }
        }
        let c = VoiceConversation(session: session, input: listener, output: speaker)
        // Health questions are answered here from the user's own data; the model never sees them.
        Task { await c.setLocalAnswer { [weak self] heard in
            guard let q = HealthQuestion.classify(heard) else { return nil }
            await HealthKitService.shared.refreshIfStale()
            return await self?.healthAnswer(q)
        } }
        conversation = c
        return c
    }

    /// A typed turn (Chat tab or the voice screen's keyboard).
    func send(_ text: String? = nil) async {
        let t = (text ?? typed).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        if text == nil { typed = "" }
        append(.init(role: .user, text: t))
        if LocalQueries.isCareerUpdatesQuestion(t) { answerCareerUpdates(); return }
        if let q = HealthQuestion.classify(t) {
            await HealthKitService.shared.refreshIfStale()
            append(.init(role: .lyra, text: healthAnswer(q), kind: .reply)); return
        }
        let c = current()
        state = .thinking
        let r = await c.type(t)
        state = await c.state
        if let r { append(.init(role: r.kind == .refusal ? .notice : .lyra, text: r.text, kind: r.kind,
                                card: r.kind == .refusal ? nil : ResponseCard.for(t), link: r.link)) }
        else { append(.init(role: .notice, text: "I'm listening right now. Finish speaking, or tap the microphone to stop.")) }
    }

    /// One spoken turn. Returns true if something was heard.
    @discardableResult
    private func voiceTurn() async -> Bool {
        let c = current()
        state = .listening
        VoiceTrace.note("turn.start")
        let r = await c.talk()
        VoiceTrace.note("turn.end", r.map { "\($0.kind), \($0.text.count) characters" } ?? "no reply")
        level = 0
        state = await c.state
        guard let heard = await c.lastHeard else {
            if let r { append(.init(role: .notice, text: r.text)) }
            return false
        }
        append(.init(role: .user, text: heard))
        if let r { append(.init(role: r.kind == .refusal ? .notice : .lyra, text: r.text, kind: r.kind,
                                card: r.kind == .refusal ? nil : ResponseCard.for(heard), link: r.link)) }
        return true
    }

    /// Starts listening. With hands-free follow-ups on, LYRA listens again after each reply until the user goes
    /// quiet, ends the conversation, or leaves the screen (bounded to `maxHandsFreeTurns`).
    func startListening() async {
        guard voiceScreenOpen, !handsFreeRunning else { return }
        guard await ensureSpeechModel() else { return }
        handsFreeRunning = true
        defer { handsFreeRunning = false; level = 0 }
        var turns = 0
        while voiceScreenOpen, turns < Self.maxHandsFreeTurns, !Task.isCancelled {
            turns += 1
            guard await voiceTurn() else { break }
            guard settings.handsFreeFollowUps, let c = conversation else { break }
            await c.speechFinished()
            state = await c.state
            // Let the room settle so the end of Nicole's reply isn't heard as the next question.
            try? await Task.sleep(for: .milliseconds(350))
            guard conversation === c, voiceScreenOpen, !inBackground else { break }
        }
    }

    /// Tapping the microphone is the request: if Apple's speech model is missing, download it once (with progress),
    /// then listen. Offline or unsupported: say so and keep typing available.
    private(set) var speechModelProgress: Double?
    func ensureSpeechModel() async -> Bool {
        if await SpeechModel.isInstalled() { return true }
        append(.init(role: .notice, text: "Downloading Apple's on-device English speech model. This happens once; after that, voice works offline."))
        speechModelProgress = 0
        defer { speechModelProgress = nil }
        do {
            try await SpeechModel.install { p in Task { @MainActor [weak self] in self?.speechModelProgress = p } }
        } catch {
            append(.init(role: .notice, text: "The speech model couldn't be downloaded (\(error.localizedDescription)). Check your connection and try again, or type instead."))
            return false
        }
        let ok = await SpeechModel.isInstalled()
        append(.init(role: .notice, text: ok ? "Speech model installed. Listening now." : "The speech model isn't ready yet. Try again in a moment."))
        return ok
    }

    /// The microphone button: start listening; while listening, finish the turn now; while LYRA speaks, stop her
    /// (barge-in; hands-free then listens straight away).
    func micTapped() async {
        switch state {
        case .listening: await conversation?.release()
        case .speaking: await stopSpeaking()
        case .thinking: break
        case .idle: await startListening()
        }
    }

    func stopSpeaking() async {
        await conversation?.interrupt()
        if let c = conversation { state = await c.state }
    }

    /// Leaving the voice screen stops the microphone and speech but keeps the conversation for the Chat tab.
    /// The voice screen was closed or the app left the foreground (voiceScreenClosed): no further follow-ups.
    private var inBackground: Bool { !voiceScreenOpen }

    func voiceScreenClosed() async {
        voiceScreenOpen = false
        await conversation?.release()
        await conversation?.interrupt()
        if let c = conversation { state = await c.state }
    }

    /// The Assistant's end button: stops listening and speaking now, keeps the conversation on screen.
    func stopVoice() async {
        await conversation?.release()
        await conversation?.interrupt()
        if let c = conversation { state = await c.state }
        level = 0
    }

    /// Ends the conversation and wipes its memory and the on-screen log.
    func end() async {
        voiceScreenOpen = false
        await conversation?.end()
        conversation = nil; nicole = nil
        messages = []; state = .idle; level = 0; startedAt = nil
        resolveConfirmation(.declined)
    }

    /// Settings changed (voice or speed): the next turn builds a fresh conversation with them.
    func settingsChanged() async { await end() }

    /// Answered from Sentinel's in-memory list: no model call, no action.
    /// Answers from NutritionStore and Apple Health (already read when a health screen was opened). Logging opens
    /// the logging sheet; it never saves by itself.
    /// Siri: the same local answer, without the Assistant's meal-logging sheet.
    static func healthAnswerForSiri(_ q: HealthQuestion) -> String {
        if case .logMeal = q { return "Open LYRA to log a meal, so you can check the amounts before they're saved." }
        return HealthAnswers.answer(q, HealthSnapshot.current())
    }

    func healthAnswer(_ q: HealthQuestion) -> String {
        if case .logMeal(let text) = q { mealToLog = MealLogRequest(text: text) }
        return HealthAnswers.answer(q, HealthSnapshot.current())
    }

    private func answerCareerUpdates() {
        let feed = SentinelFeed.shared
        let items = Array(feed.items.filter { $0.category != .notJobRelated }.prefix(4))
        let text: String
        if items.isEmpty {
            text = "No career updates yet. Sentinel only sees messages that your Shortcuts automation sends it."
        } else {
            text = items.allSatisfy(\.isSample)
                ? "Here are the latest updates. They're LYRA's sample messages, not your own:"
                : "Yes — here are your latest updates:"
        }
        append(.init(role: .lyra, text: text, kind: .reply, updates: items))
    }

    private func append(_ m: Message) {
        if startedAt == nil { startedAt = m.time }
        messages.append(m)
        if messages.count > Self.maxMessages { messages.removeFirst(messages.count - Self.maxMessages) }
    }

    // MARK: Permissions (user-initiated only)

    func voicePermissionsGranted() async -> Bool {
        let p = SystemPermissions()
        let mic = await p.state(of: .microphone), speech = await p.state(of: .speechRecognition)
        return mic == .granted && speech == .granted
    }

    func requestVoicePermissions() async {
        _ = await AVAudioApplication.requestRecordPermission()
        _ = await Self.requestSpeechAuthorization()
    }

    /// iOS answers the speech-permission prompt on a background queue. The callback must not inherit
    /// this model's main-actor isolation, or Swift's runtime isolation check stops the app (seen on iPhone).
    nonisolated static func requestSpeechAuthorization() async -> SFSpeechRecognizerAuthorizationStatus {
        await withCheckedContinuation { c in
            SFSpeechRecognizer.requestAuthorization { @Sendable status in c.resume(returning: status) }
        }
    }

    // MARK: Confirmation

    func confirm() { resolveConfirmation(.confirmed) }
    func cancel() { resolveConfirmation(.declined) }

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

/// A thread-safe on/off switch read by the speech path.
final class MuteFlag: Sendable {
    private let m = Mutex(false)
    var isOn: Bool { m.withLock { $0 } }
    func set(_ v: Bool) { m.withLock { $0 = v } }
}

/// Speech output with a mute switch: while muted, replies are shown but not spoken.
struct MutableSpeaker: SpeechOutput {
    let inner: NicoleSpeaker
    let muted: MuteFlag
    func speak(_ text: String) async -> SpeechEnd {
        if muted.isOn { return .finished }
        return await inner.speak(text)
    }
    func stop() async { await inner.stop() }
    func setStyle(_ style: DeliveryStyle) async { inner.style = style }
    func speak(pieces: AsyncStream<String>) async -> SpeechEnd {
        if muted.isOn { for await _ in pieces {}; return .finished }
        return await inner.speak(pieces: pieces)
    }
}
