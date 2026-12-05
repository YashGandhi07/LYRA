import LYRAKit
import SwiftUI

/// The voice conversation. Opened from Home, Chat, Siri ("connect me to LYRA"), the Action Button or Control Center.
struct VoiceView: View {
    @Bindable var model: TalkModel
    @Environment(AppSettings.self) private var settings
    @Environment(AppRouter.self) private var router
    @Environment(\.dismiss) private var dismiss
    @State private var permissionsOK: Bool?
    @State private var showKeyboard = false
    @FocusState private var keyboardFocused: Bool

    private var orbState: VoiceOrb.OrbState {
        if model.isMuted && model.state != .listening { return .muted }
        return switch model.state { case .idle: .idle; case .listening: .listening; case .thinking: .thinking; case .speaking: .speaking }
    }

    private var status: String {
        switch model.state {
        case .idle: model.handsFreeRunning ? "…" : "Tap the microphone to talk"
        case .listening: "Listening…"
        case .thinking: "Thinking…"
        case .speaking: model.isMuted ? "Reply shown (voice muted)" : "Speaking — tap to interrupt"
        }
    }

    var body: some View {
        VStack(spacing: 18) {
            HStack {
                Button { close() } label: { Image(systemName: "chevron.down").font(.title3) }
                    .accessibilityLabel("Close voice screen")
                Spacer()
                if model.state == .listening {
                    Label("Microphone on", systemImage: "mic.fill").font(.caption.weight(.semibold)).foregroundStyle(Theme.urgent)
                }
                Spacer()
                Button { model.isMuted.toggle() } label: { Image(systemName: model.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill") }
                    .accessibilityLabel(model.isMuted ? "Unmute LYRA" : "Mute LYRA")
            }
            .font(.title3)
            .buttonStyle(.plain)

            Spacer(minLength: 8)
            VoiceOrb(state: orbState, level: model.level, size: 220)
            Text(status).font(.headline).foregroundStyle(.secondary).animation(nil, value: status)

            if let why = model.availabilityMessage {
                Text(why).font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
            if permissionsOK == false {
                Card(title: "Microphone and speech recognition", symbol: "mic") {
                    Text("LYRA listens only while this screen shows the microphone is on, and speech is turned into text on this device. You can still type.")
                        .font(.callout).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Button("Allow microphone and speech") {
                        Task {
                            await model.requestVoicePermissions()
                            permissionsOK = await model.voicePermissionsGranted()
                        }
                    }
                    .buttonStyle(.borderedProminent)
                }
            }

            if settings.showTranscript {
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 8) {
                            ForEach(model.messages.suffix(6)) { MessageBubble(message: $0) }
                        }
                        .padding(.horizontal)
                    }
                    .onChange(of: model.messages.count) { _, _ in if let l = model.messages.last { proxy.scrollTo(l.id, anchor: .bottom) } }
                }
                .frame(maxHeight: 220)
            } else {
                Spacer()
            }
            if let action = model.pendingConfirmation {
                ConfirmationCard(action: action, confirm: model.confirm, cancel: model.cancel).padding(.horizontal)
            }

            if showKeyboard {
                InputBar(text: $model.typed, focused: $keyboardFocused, busy: model.state == .thinking) {
                    Task { await model.send() }
                }
            }

            HStack(spacing: 36) {
                CircleButton(symbol: "keyboard", label: "Type instead", active: showKeyboard) {
                    showKeyboard.toggle(); keyboardFocused = showKeyboard
                }
                Button { Task { await micTapped() } } label: {
                    Image(systemName: model.state == .listening ? "stop.fill" : model.state == .speaking ? "hand.raised.fill" : "mic.fill")
                        .font(.system(size: 28, weight: .medium))
                        .foregroundStyle(.white)
                        .frame(width: 76, height: 76)
                        .background(LinearGradient(colors: [Theme.accent, Theme.violet], startPoint: .topLeading, endPoint: .bottomTrailing), in: Circle())
                }
                .buttonStyle(.plain)
                .disabled(model.state == .thinking || permissionsOK == false)
                .accessibilityLabel(model.state == .listening ? "Finish speaking" : model.state == .speaking ? "Interrupt LYRA" : "Start talking")
                CircleButton(symbol: "xmark", label: "End conversation", active: false, tint: Theme.urgent) {
                    Task { await model.end(); router.voiceOpen = false }
                }
            }
            .padding(.bottom, 12)
        }
        .padding()
        .background(Theme.background.ignoresSafeArea())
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

private struct CircleButton: View {
    var symbol: String
    var label: String
    var active: Bool
    var tint: Color = .primary
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.title3).foregroundStyle(active ? Theme.accent : tint)
                .frame(width: 54, height: 54)
                .background(Theme.card, in: Circle())
                .overlay(Circle().strokeBorder(Theme.cardBorder, lineWidth: 0.5))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}
