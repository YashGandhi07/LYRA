import LYRAKit
import SwiftUI

@main
struct LYRAApp: App {
    @State private var settings = AppSettings.shared
    @State private var router = AppRouter.shared
    @State private var talk = TalkModel()
    @State private var briefing = BriefingModel()
    @State private var call = CallModel()
    @State private var feed = SentinelFeed.shared

    var body: some Scene {
        WindowGroup {
            RootView(talk: talk, briefing: briefing, call: call)
                .environment(settings)
                .environment(router)
                .environment(feed)
                .preferredColorScheme(settings.colorScheme)
                .tint(Theme.accentSoft)
        }
    }
}

struct RootView: View {
    @Bindable var talk: TalkModel
    @Bindable var briefing: BriefingModel
    @Bindable var call: CallModel
    @Environment(AppSettings.self) private var settings
    @Environment(AppRouter.self) private var router
    @Environment(\.scenePhase) private var phase
    @State private var inbox = CallInbox.shared

    var body: some View {
        @Bindable var router = router
        Group {
            if settings.onboardingComplete {
                TabView(selection: $router.tab) {
                    Tab("Home", systemImage: "house", value: AppRouter.Destination.home) {
                        HomeView(talk: talk, briefing: briefing)
                    }
                    Tab("Chat", systemImage: "bubble.left", value: AppRouter.Destination.chat) {
                        ChatView(model: talk)
                    }
                    Tab("Sentinel", systemImage: "checkmark.shield", value: AppRouter.Destination.sentinel) {
                        SentinelView()
                    }
                    Tab("Briefing", systemImage: "list.clipboard", value: AppRouter.Destination.briefing) {
                        BriefingView(model: briefing, call: call)
                    }
                    Tab("Settings", systemImage: "gearshape", value: AppRouter.Destination.settings) {
                        SettingsView(talk: talk, call: call)
                    }
                }
            } else {
                OnboardingView()
            }
        }
        .voiceCover(isPresented: $router.voiceOpen) { VoiceView(model: talk) }
        .sheet(isPresented: Binding(get: { call.inCall }, set: { if !$0 { Task { await call.hangUp() } } })) {
            CallView(model: call)
        }
        .onChange(of: inbox.pending) { _, purpose in
            guard let purpose else { return }
            inbox.pending = nil
            Task { await call.answer(purpose) }
        }
        #if DEBUG
        .task {
            // Simulator screenshots only (launch arguments): load the labelled sample messages, then ask the
            // local career-updates question. No model call. Not in release builds.
            let d = UserDefaults.standard
            if d.bool(forKey: "debugSamples") { await SentinelFeed.shared.loadSamples() }
            if d.bool(forKey: "debugChat") { await talk.send("Do I have any new job updates today?") }
        }
        #endif
        .onChange(of: phase) { _, p in
            // Leaving the app stops the microphone and speech at once; nothing keeps running in the background.
            guard p == .background else { return }
            Task {
                await talk.voiceScreenClosed()
                await briefing.stopSpeaking()
            }
            router.voiceOpen = false
        }
    }
}

extension View {
    /// Full screen on iPhone, a sheet on the Mac.
    @ViewBuilder
    func voiceCover<C: View>(isPresented: Binding<Bool>, @ViewBuilder content: @escaping () -> C) -> some View {
        #if os(iOS)
        fullScreenCover(isPresented: isPresented, content: content)
        #else
        sheet(isPresented: isPresented) { content().frame(minWidth: 420, minHeight: 620) }
        #endif
    }
}

/// The voice button used on Home and in Chat.
struct TalkButton: View {
    @Environment(AppRouter.self) private var router
    var compact = false
    var body: some View {
        Button { router.openVoice(listen: false) } label: {
            if compact {
                Image(systemName: "waveform").accessibilityLabel("Talk to LYRA")
            } else {
                Label("Talk to LYRA", systemImage: "waveform")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .foregroundStyle(.white)
                    .background(LinearGradient(colors: [Theme.accent, Theme.violet], startPoint: .leading, endPoint: .trailing),
                                in: RoundedRectangle(cornerRadius: Theme.corner, style: .continuous))
            }
        }
        .buttonStyle(.plain)
    }
}
