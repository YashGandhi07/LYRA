import LYRAKit
import SwiftUI

/// The Assistant tab: the reference's conversation screen. Voice and typing share one temporary conversation.
struct ChatView: View {
    @Bindable var model: TalkModel
    var body: some View {
        NavigationStack { ConversationScreen(model: model, presented: false) }
    }

    /// Smart suggestions: things LYRA answers well on this device. Career is one of several, not the first.
    static let suggestions: [(symbol: String, text: String)] = [
        ("calendar", "What's on my schedule today?"), ("checklist", "What should I focus on first?"),
        ("moon.stars", "Help me plan my evening"), ("briefcase", "Any new career updates?"),
    ]

    /// Follow-ups offered under the latest reply, by the card it carried.
    static func followUps(_ card: ResponseCard?) -> [String] {
        switch card {
        case .schedule: ["What should I focus on first?", "Am I free this afternoon?"]
        case .tasks: ["What's on my schedule today?", "Which tasks are overdue?"]
        case nil: []
        }
    }

    static func stamp(_ d: Date) -> String {
        Calendar.current.isDateInToday(d) ? "Today, \(d.formatted(date: .omitted, time: .shortened))" : d.formatted(date: .abbreviated, time: .shortened)
    }
}

/// The voice screen opened by Siri ("connect me to LYRA"), the Action Button or Control Center: the same
/// conversation screen, full screen, with a close button.
struct VoiceView: View {
    @Bindable var model: TalkModel
    var body: some View {
        NavigationStack { ConversationScreen(model: model, presented: true) }
            .environment(\.colorScheme, .dark)
    }
}

/// From the top: the wordmark and options, the champagne waveform, the status in serif ("Listening…"), the
/// transcript with "You" and "LYRA" over each turn, then mute, end and keyboard, and the message field.
/// The microphone is on only while this screen shows it is, and only after the user taps.
struct ConversationScreen: View {
    @Environment(\.scenePhase) private var scenePhase
    @Bindable var model: TalkModel
    var presented: Bool
    @Environment(AppSettings.self) private var settings
    @Environment(AppRouter.self) private var router
    @State private var permissionsOK: Bool?
    @State private var showVoiceSettings = false
    @FocusState private var focused: Bool

    private var waveState: VoiceWave.OrbState {
        if model.isMuted && model.state == .speaking { return .muted }
        return switch model.state { case .idle: .idle; case .listening: .listening; case .thinking: .thinking; case .speaking: .speaking }
    }

    /// Something is live: the microphone, a reply being worked out or spoken, or hands-free waiting to listen.
    private var live: Bool { model.state != .idle || model.handsFreeRunning }

    private var status: String {
        switch model.state {
        case .idle: model.messages.isEmpty ? (settings.displayName.isEmpty ? "How can I help?" : "Hello, \(settings.displayName).") : "Ready when you are."
        case .listening: "Listening…"
        case .thinking: "Thinking…"
        case .speaking: model.isMuted ? "Reply below, voice muted" : "Speaking…"
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            LYRAHeaderBar { options }
                .padding(.horizontal, 22)
                .padding(.top, 4)
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        VoiceWave(state: waveState, level: model.level, lastWord: model.lastWord,
                                  speechLevel: { model.speechLevel() }, size: 300)
                            .padding(.leading, -22).padding(.trailing, -22)
                            .padding(.top, 6)
                        Text(status).font(Theme.serif(28)).foregroundStyle(Theme.ink)
                            .contentTransition(.opacity).animation(.easeInOut(duration: 0.2), value: status)
                            .padding(.top, 14).padding(.bottom, 20)
                            .accessibilityAddTraits(.isHeader)
                        if model.state == .listening {
                            Label("Microphone on", systemImage: "mic.fill").font(.caption.weight(.medium)).foregroundStyle(Theme.accent)
                                .padding(.top, -12).padding(.bottom, 16)
                        }
                        notices
                        if model.messages.isEmpty {
                            suggestions
                        } else {
                            if let start = model.startedAt {
                                Text(ChatView.stamp(start)).font(.caption).foregroundStyle(Theme.muted).padding(.bottom, 14)
                            }
                            if settings.showTranscript || !presented {
                                VStack(alignment: .leading, spacing: 22) {
                                    ForEach(model.messages) { MessageBubble(message: $0) }
                                }
                            }
                            followUps.padding(.top, 16)
                        }
                        if let action = model.pendingConfirmation {
                            ConfirmationCard(action: action, confirm: model.confirm, cancel: model.cancel).padding(.top, 16)
                        }
                        Color.clear.frame(height: 1).id("bottom")
                    }
                    .padding(.horizontal, 22)
                    .padding(.bottom, 12)
                }
                .scrollIndicators(.hidden)
                .scrollDismissesKeyboard(.interactively)
                .onChange(of: model.messages.count) { _, _ in withAnimation(.easeOut(duration: 0.25)) { proxy.scrollTo("bottom") } }
                .onChange(of: model.pendingConfirmation?.prompt) { _, _ in withAnimation { proxy.scrollTo("bottom") } }
            }
            controls.padding(.top, 8).fixedSize(horizontal: false, vertical: true).layoutPriority(1)
            InputBar(text: $model.typed, focused: $focused, busy: model.state == .thinking || model.pendingConfirmation != nil) {
                Task { await model.send() }
            }
            .padding(.top, 14).padding(.bottom, 10)
            .fixedSize(horizontal: false, vertical: true)
            .layoutPriority(1)
        }
        .background { Theme.night.ignoresSafeArea() }
        .environment(\.colorScheme, .dark)
        #if os(iOS)
        .toolbar(.hidden, for: .navigationBar)
        #endif
        .sheet(isPresented: $showVoiceSettings) {
            NavigationStack {
                VoiceSettingsView(talk: model)
                    .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { showVoiceSettings = false } } }
            }
        }
        .task {
            model.voiceScreenOpen = true
            permissionsOK = await model.voicePermissionsGranted()
            if router.listenOnOpen {
                router.listenOnOpen = false
                if permissionsOK == true, model.availabilityMessage == nil { await model.startListening() }
            }
        }
        .onAppear { model.voiceScreenOpen = true }
        // Coming back from the background (lock, app switch) marks the screen open again; without this the
        // microphone button did nothing until the screen was closed and reopened.
        .onChange(of: scenePhase) { _, p in if p == .active { model.voiceScreenOpen = true } }
        .onDisappear { Task { await model.voiceScreenClosed() } }
    }

    // MARK: Pieces

    private var options: some View {
        HStack(spacing: 0) {
            Menu {
                Toggle("Mute LYRA’s voice", isOn: $model.isMuted)
                Toggle("Show transcript while talking", isOn: Binding(get: { settings.showTranscript }, set: { settings.showTranscript = $0 }))
                Toggle("Hands-free follow-ups", isOn: Binding(get: { settings.handsFreeFollowUps }, set: { settings.handsFreeFollowUps = $0 }))
                Button("Voice settings", systemImage: "slider.horizontal.3") { showVoiceSettings = true }
                #if os(iOS)
                if LYRACallClient.shared.isPaired {
                    Button("Call LYRA on your Mac", systemImage: "phone") { LYRACallClient.shared.call() }
                }
                #endif
                Divider()
                Button("New conversation (forgets this one)", systemImage: "square.and.pencil", role: .destructive) {
                    Task { await model.end(); model.voiceScreenOpen = true }
                }
                .disabled(model.messages.isEmpty)
            } label: {
                Image(systemName: "ellipsis").font(.system(size: 19, weight: .regular)).frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Conversation options")
            if presented {
                HeaderIconButton(symbol: "xmark", label: "Close voice screen") {
                    Task { await model.voiceScreenClosed() }
                    router.voiceOpen = false
                }
            }
        }
        .padding(.trailing, -10)
    }

    @ViewBuilder private var notices: some View {
        if let why = model.availabilityMessage {
            Label(why, systemImage: "exclamationmark.triangle").font(.footnote).foregroundStyle(Theme.amber).padding(.bottom, 16)
        }
        if permissionsOK == false {
            VStack(alignment: .leading, spacing: 10) {
                Text("Microphone and speech recognition").font(.headline).foregroundStyle(Theme.ink)
                Text("LYRA listens only while this screen shows the microphone is on, and speech is turned into text on this device. You can always type instead.")
                    .font(.callout).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
                Button("Allow microphone and speech") {
                    Task { await model.requestVoicePermissions(); permissionsOK = await model.voicePermissionsGranted() }
                }
                .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.accent)
            }
            .padding(.leading, 14)
            .overlay(alignment: .leading) { Rectangle().fill(Theme.accent).frame(width: 1) }
            .padding(.bottom, 20)
        }
    }

    private var suggestions: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Try asking").font(.caption).foregroundStyle(Theme.accent).padding(.bottom, 4)
            ForEach(Array(ChatView.suggestions.enumerated()), id: \.offset) { i, s in
                Button { Task { await model.send(s.text) } } label: {
                    HStack(spacing: 14) {
                        Image(systemName: s.symbol).font(.system(size: 16, weight: .light)).foregroundStyle(Theme.accent).frame(width: 22)
                        Text(s.text).font(.callout).foregroundStyle(Theme.ink)
                        Spacer()
                        Image(systemName: "arrow.up.right").font(.caption).foregroundStyle(Theme.muted)
                    }
                    .padding(.vertical, 13).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                if i < ChatView.suggestions.count - 1 { Hairline().padding(.leading, 36) }
            }
            Text("Conversations stay on this device and are forgotten when you start a new one or close LYRA.")
                .font(.caption).foregroundStyle(Theme.muted).padding(.top, 14)
        }
    }

    @ViewBuilder private var followUps: some View {
        if model.state == .idle, let last = model.messages.last, last.role == .lyra, model.pendingConfirmation == nil {
            let next = ChatView.followUps(last.card)
            if !next.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(next, id: \.self) { f in
                            Button { Task { await model.send(f) } } label: {
                                Text(f).font(.subheadline).foregroundStyle(Theme.ink)
                                    .padding(.horizontal, 14).padding(.vertical, 9)
                                    .overlay(Capsule().strokeBorder(Theme.cardBorder.opacity(2), lineWidth: 0.75))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
    }

    /// Mute (microphone), end (champagne), keyboard: the reference's three controls.
    private var controls: some View {
        HStack {
            GlassCircleButton(symbol: model.state == .listening ? "mic.slash" : model.state == .speaking ? "hand.raised" : "mic",
                              label: model.state == .listening ? "Stop listening" : model.state == .speaking ? "Interrupt LYRA" : "Start talking",
                              size: 60) { Task { await micTapped() } }
                .disabled(model.state == .thinking || permissionsOK == false)
            Spacer()
            Button {
                Task { live ? await model.stopVoice() : await micTapped() }
            } label: {
                Image(systemName: live ? "phone.down.fill" : "waveform")
                    .font(.system(size: 26, weight: .regular))
                    .foregroundStyle(Theme.night)
                    .frame(width: 74, height: 74)
                    .background(Theme.champagne, in: Circle())
                    .contentTransition(.symbolEffect(.replace))
            }
            .buttonStyle(.plain)
            .disabled(!live && (permissionsOK == false || model.availabilityMessage != nil))
            .accessibilityLabel(live ? "End voice conversation" : "Talk to LYRA")
            .sensoryFeedback(.impact(weight: .medium), trigger: live)
            Spacer()
            GlassCircleButton(symbol: "keyboard", label: focused ? "Hide keyboard" : "Type instead", size: 60) { focused.toggle() }
        }
        .padding(.horizontal, 44)
    }

    private func micTapped() async {
        model.voiceScreenOpen = true          // this screen is showing (a closed voice cover may have cleared it)
        if model.state == .idle, permissionsOK != true {
            permissionsOK = await model.voicePermissionsGranted()
            guard permissionsOK == true else { return }
        }
        await model.micTapped()
    }
}

/// The live card under a reply: today's schedule as a timeline, or the prioritised tasks. Read-only.
private struct ResponseCardView: View {
    var card: ResponseCard
    @Environment(BriefingModel.self) private var briefing
    @Environment(AppRouter.self) private var router
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label(card == .schedule ? "Your Schedule" : "Top Priorities", systemImage: card == .schedule ? "calendar" : "checklist")
                    .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                Spacer()
                if briefing.isSimulated { Badge(text: "Sample data", tint: Theme.amber) }
            }
            switch card {
            case .schedule:
                let items = TodayPlanCard.entries(briefing).prefix(4)
                if items.isEmpty { Text("Nothing else on your calendar today.").font(.callout).foregroundStyle(.secondary) }
                ForEach(Array(items)) { e in
                    HStack(spacing: 10) {
                        Text(e.time.formatted(date: .omitted, time: .shortened)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                            .frame(width: 62, alignment: .leading)
                        RoundedRectangle(cornerRadius: 2).fill(e.isFocus ? Theme.teal : Theme.accentSoft).frame(width: 3, height: 28)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(e.title).font(.callout).lineLimit(1)
                            Text(e.detail).font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                    .accessibilityElement(children: .combine)
                }
            case .tasks:
                if briefing.ranked.isEmpty { Text("Nothing pending.").font(.callout).foregroundStyle(.secondary) }
                ForEach(Array(briefing.ranked.prefix(4).enumerated()), id: \.offset) { i, t in
                    HStack(spacing: 10) {
                        Text("\(i + 1)").font(.caption.weight(.bold)).foregroundStyle(Theme.accentSoft).frame(width: 18)
                        Text(t.item.title).font(.callout).lineLimit(1)
                        Spacer()
                        if let due = t.item.due, due < Date() { Badge(text: "Overdue", tint: Theme.urgent) }
                    }
                }
            }
            Button(card == .schedule ? "Open schedule" : "Open reminders") { router.show(card == .schedule ? .schedule : .tasks) }
                .font(.caption.weight(.semibold)).tint(Theme.accent)
        }
        .padding(12)
        .surface(raised: true, corner: 16)
        .task { if briefing.loadedAt == nil { await briefing.load() } }
    }
}

/// One turn, as in the reference: a thin rule on the left, "You" or "LYRA" in champagne, then the words.
/// LYRA's turns carry their live cards, an approved search link or career updates underneath.
struct MessageBubble: View {
    var message: TalkModel.Message
    @Environment(AppRouter.self) private var router
    @Environment(SentinelFeed.self) private var feed
    @Environment(\.openURL) private var openURL

    var body: some View {
        switch message.role {
        case .user: turn("You") { Text(message.text).textSelection(.enabled) }
        case .lyra:
            turn("LYRA") {
                if message.kind == .action { Badge(text: "Checked action", tint: Theme.accent) }
                Text(message.text).textSelection(.enabled)
                if let card = message.card { ResponseCardView(card: card).padding(.top, 4) }
                if let link = message.link {
                    // Opened only by this tap; the search runs in Safari, not in LYRA.
                    Button { openURL(link) } label: {
                        Label("Open in Safari", systemImage: "safari").font(.subheadline.weight(.semibold))
                            .foregroundStyle(Theme.night).padding(.horizontal, 14).padding(.vertical, 8)
                            .background(Theme.champagne, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("Opens \(link.host() ?? "the page") in Safari")
                }
                if !message.updates.isEmpty {
                    VStack(spacing: 0) {
                        ForEach(Array(message.updates.enumerated()), id: \.element.id) { i, item in
                            Button { feed.markSeen(item); feed.filter = .all; router.showCareer() } label: {
                                UpdateRow(item: item, isNew: false)
                            }
                            .buttonStyle(.plain)
                            if i < message.updates.count - 1 { Hairline().padding(.leading, 66) }
                        }
                    }
                    .surface()
                }
            }
        case .notice:
            Label(message.text, systemImage: "info.circle").font(.callout).foregroundStyle(Theme.muted)
        }
    }

    private func turn<C: View>(_ who: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(who).font(.subheadline).foregroundStyle(Theme.accent)
            content()
        }
        .font(.system(size: 16.5))
        .foregroundStyle(Theme.ink)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.leading, 18)
        .overlay(alignment: .leading) { Rectangle().fill(Theme.muted.opacity(0.5)).frame(width: 1) }
        .accessibilityElement(children: .combine)
    }
}

struct ConfirmationCard: View {
    var action: PendingAction
    var confirm: () -> Void
    var cancel: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(action.kind == .clarification ? "Did you mean…" : "Confirm action", systemImage: "hand.raised")
                .font(.headline).foregroundStyle(Theme.ink)
            Text(action.prompt).font(.callout).foregroundStyle(Theme.ink)
            Text("Nothing happens until you confirm. Searches open in Safari when you tap Open.").font(.caption).foregroundStyle(Theme.muted)
            HStack(spacing: 10) {
                Button(action: cancel) {
                    Text(action.kind == .clarification ? "No" : "Cancel").font(.subheadline.weight(.medium)).foregroundStyle(Theme.ink)
                        .padding(.horizontal, 18).padding(.vertical, 9).background(Theme.control, in: Capsule())
                }
                Button(action: confirm) {
                    Text(action.kind == .clarification ? "Yes" : "Confirm").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.night)
                        .padding(.horizontal, 18).padding(.vertical, 9).background(Theme.champagne, in: Capsule())
                }
            }
            .buttonStyle(.plain)
            .sensoryFeedback(.impact(weight: .light), trigger: action.prompt)
        }
        .padding(16)
        .surface()
    }
}

/// The reference's message field: a rounded outline, "Type a message to LYRA…", and a champagne send button.
struct InputBar: View {
    @Binding var text: String
    var focused: FocusState<Bool>.Binding
    var busy: Bool
    var suggestions: [String] = []
    var suggest: (String) -> Void = { _ in }
    var mic: (() -> Void)?
    var send: () -> Void

    private var empty: Bool { text.trimmingCharacters(in: .whitespaces).isEmpty }

    var body: some View {
        HStack(spacing: 10) {
            TextField("", text: $text, prompt: Text("Type a message to LYRA…").foregroundStyle(Theme.muted), axis: .vertical)
                .lineLimit(1...4)
                .focused(focused)
                .onSubmit(send)
                .foregroundStyle(Theme.ink)
                .padding(.leading, 20)
                .padding(.vertical, 13)
            Button(action: send) {
                Image(systemName: "arrow.up").font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.night)
                    .frame(width: 32, height: 32)
                    .background(Theme.champagne.opacity(empty || busy ? 0.55 : 1), in: Circle())
            }
            .buttonStyle(.plain)
            .disabled(empty || busy)
            .padding(.trailing, 7)
            .accessibilityLabel("Send")
        }
        .background(Theme.night.opacity(0.001))
        .overlay(RoundedRectangle(cornerRadius: 23, style: .continuous).strokeBorder(Theme.muted.opacity(0.45), lineWidth: 0.9))
        .padding(.horizontal, 14)
    }
}
