import LYRAKit
import SwiftUI

/// The voice conversation, as in the design. Opened from Home, Chat, Siri ("connect me to LYRA"), the Action
/// Button or Control Center.
struct VoiceView: View {
    @Bindable var model: TalkModel
    @Environment(AppSettings.self) private var settings
    @Environment(AppRouter.self) private var router
    @State private var permissionsOK: Bool?
    @State private var showKeyboard = false
    @State private var showVoiceSettings = false
    @FocusState private var keyboardFocused: Bool

    private var orbState: VoiceOrb.OrbState {
        if model.isMuted && model.state != .listening { return .muted }
        return switch model.state { case .idle: .idle; case .listening: .listening; case .thinking: .thinking; case .speaking: .speaking }
    }

    private var status: String {
        switch model.state {
        case .idle: model.handsFreeRunning ? " " : "Tap the microphone to talk"
        case .listening: "I’m listening…"
        case .thinking: "Thinking…"
        case .speaking: model.isMuted ? "Reply shown below (voice muted)" : "Speaking — tap to interrupt"
        }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                Spacer(minLength: 0)
                VoiceOrb(state: orbState, level: model.level, size: 230)
                Text(status).font(.title3).foregroundStyle(.primary.opacity(0.9))
                LYRAWave(width: 240).opacity(0.85).padding(.top, 4)
                if model.state == .listening {
                    Label("Microphone on", systemImage: "mic.fill").font(.caption.weight(.semibold)).foregroundStyle(Theme.urgent)
                }
                if let why = model.availabilityMessage {
                    Text(why).font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center).padding(.horizontal)
                }
                if permissionsOK == false {
                    Card(title: "Microphone and speech recognition", symbol: "mic") {
                        Text("LYRA listens only while this screen shows the microphone is on, and speech is turned into text on this device. You can still type.")
                            .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        Button("Allow microphone and speech") {
                            Task {
                                await model.requestVoicePermissions()
                                permissionsOK = await model.voicePermissionsGranted()
                            }
                        }
                        .buttonStyle(.borderedProminent)
                    }
                    .padding(.horizontal)
                }
                if settings.showTranscript, !model.messages.isEmpty {
                    ScrollViewReader { proxy in
                        ScrollView {
                            VStack(alignment: .leading, spacing: 8) {
                                ForEach(model.messages.suffix(6)) { MessageBubble(message: $0) }
                                Color.clear.frame(height: 1).id("end")
                            }
                            .padding(.horizontal)
                        }
                        .onChange(of: model.messages.count) { _, _ in proxy.scrollTo("end") }
                    }
                    .frame(maxHeight: 200)
                }
                Spacer(minLength: 0)
                if let action = model.pendingConfirmation {
                    ConfirmationCard(action: action, confirm: model.confirm, cancel: model.cancel).padding(.horizontal)
                }
                if showKeyboard {
                    InputBar(text: $model.typed, focused: $keyboardFocused, busy: model.state == .thinking) { Task { await model.send() } }
                }
                HStack {
                    RoundButton(symbol: "keyboard", label: showKeyboard ? "Hide keyboard" : "Type instead", active: showKeyboard) {
                        showKeyboard.toggle(); keyboardFocused = showKeyboard
                    }
                    Spacer()
                    Button { Task { await micTapped() } } label: {
                        Image(systemName: model.state == .listening ? "stop.fill" : model.state == .speaking ? "hand.raised.fill" : "mic")
                            .font(.system(size: 30, weight: .regular))
                            .foregroundStyle(.white)
                            .frame(width: 84, height: 84)
                            .background(Theme.buttonGradient, in: Circle())
                            .shadow(color: Theme.accent.opacity(0.5), radius: 18)
                    }
                    .buttonStyle(.plain)
                    .disabled(model.state == .thinking || permissionsOK == false)
                    .accessibilityLabel(model.state == .listening ? "Finish speaking" : model.state == .speaking ? "Interrupt LYRA" : "Start talking")
                    Spacer()
                    Menu {
                        Toggle("Mute LYRA’s voice", isOn: $model.isMuted)
                        Toggle("Show transcript", isOn: Binding(get: { settings.showTranscript }, set: { settings.showTranscript = $0 }))
                        Toggle("Hands-free follow-ups", isOn: Binding(get: { settings.handsFreeFollowUps }, set: { settings.handsFreeFollowUps = $0 }))
                        Divider()
                        Button("End conversation", systemImage: "xmark.circle", role: .destructive) {
                            Task { await model.end(); router.voiceOpen = false }
                        }
                    } label: {
                        Image(systemName: model.isMuted ? "speaker.slash" : "waveform")
                            .font(.title3).foregroundStyle(.primary)
                            .frame(width: 56, height: 56).background(Theme.card, in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Audio and conversation options")
                }
                .padding(.horizontal, 36)
                .padding(.bottom, 16)
            }
            .scrollContentBackground(.hidden)
            .background { NightBackground().ignoresSafeArea() }
            .lyraHeader()
            .toolbar {
                ToolbarItem(placement: .navigation) {
                    Button { close() } label: { Image(systemName: "chevron.down") }.accessibilityLabel("Close voice screen")
                }
                ToolbarItem(placement: .primaryAction) {
                    Button { showVoiceSettings = true } label: { Image(systemName: "gearshape") }.accessibilityLabel("Voice settings")
                }
            }
            .sheet(isPresented: $showVoiceSettings) {
                NavigationStack {
                    VoiceSettingsView(talk: model)
                        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { showVoiceSettings = false } } }
                }
            }
        }
        // The design's voice screen is always night plum, in light and dark mode alike.
        .environment(\.colorScheme, .dark)
        .task {
            model.voiceScreenOpen = true
            permissionsOK = await model.voicePermissionsGranted()
            if router.listenOnOpen {
                router.listenOnOpen = false
                if permissionsOK == true, model.availabilityMessage == nil { await model.startListening() }
            }
        }
        .onDisappear { Task { await model.voiceScreenClosed() } }
    }

    private func micTapped() async {
        if model.state == .idle, permissionsOK != true { permissionsOK = await model.voicePermissionsGranted(); guard permissionsOK == true else { return } }
        await model.micTapped()
    }

    private func close() {
        Task { await model.voiceScreenClosed() }
        router.voiceOpen = false
    }
}

private struct RoundButton: View {
    var symbol: String
    var label: String
    var active: Bool
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.title3).foregroundStyle(active ? Theme.accentSoft : .primary)
                .frame(width: 56, height: 56)
                .background(Theme.card, in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}
