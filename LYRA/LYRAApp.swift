import LYRAKit
import SwiftUI

@main
struct LYRAApp: App {
    #if DEBUG
    private let debugReset: Void = DebugReset.run()          // first: before any store below loads (see DebugReset)
    #endif
    @State private var settings = AppSettings.shared
    @State private var router = AppRouter.shared
    @State private var talk = TalkModel()
    @State private var briefing = BriefingModel()
    @State private var call = CallModel()
    @State private var feed = SentinelFeed.shared

    static func prepareNicole() {
        guard NicoleEngine.isInstalled, NicoleEngine.isEnabled, !ProcessInfo.processInfo.isLowPowerModeEnabled else { return }
        Task(priority: .userInitiated) { try? await NicoleEngine.shared.prepare() }     // a no-op once prepared
    }

    init() {
        ProactiveCaller.shared.register()
        #if DEBUG
        PerfProbe.mark("init"); PerfProbe.start(); VoiceTraceFile.install()
        #endif
    }

    var body: some Scene {
        WindowGroup {
            RootView(talk: talk, briefing: briefing, call: call)
                .environment(settings)
                .environment(briefing)
                .environment(router)
                .environment(feed)
                .tint(Theme.accent)
                .environment(ActivityStore.shared)
                .environment(WeatherService.shared)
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
    @State private var appLock = AppLock.shared
    @AppStorage(LYRALook.key) private var look = LYRALook.executive.rawValue

    private func lockAndVoice(_ p: ScenePhase) {
        if p == .background { appLock.wentAway(); return }
        guard p == .active else { return }
        appLock.cameBack()
        // Ava (Premium) downloaded in Settings while LYRA was away: use it from the next reply.
        if settings.adoptAvaPremiumIfInstalled() { Task { await talk.settingsChanged() } }
    }

    var body: some View {
        @Bindable var router = router
        Group {
            if settings.onboardingComplete {
                VStack(spacing: 0) {
                TabView(selection: $router.tab) {
                    Tab(value: AppRouter.Destination.home) {
                        HomeView(talk: talk, briefing: briefing, call: call).tabPage(scheme(for: .home))
                    } label: { Label("Home", systemImage: "house") }
                    Tab(value: AppRouter.Destination.chat) {
                        ChatView(model: talk).tabPage(.dark)
                    } label: { Label("Assistant", systemImage: "waveform") }
                    Tab(value: AppRouter.Destination.automations) {
                        AutomationsView(call: call).tabPage(scheme(for: .automations))
                    } label: { Label("Automations", systemImage: "square.3.layers.3d") }
                    Tab(value: AppRouter.Destination.insights) {
                        InsightsView().tabPage(.light)
                    } label: { Label("Insights", systemImage: "chart.bar") }
                    Tab(value: AppRouter.Destination.you) {
                        NavigationStack { SettingsView(talk: talk, call: call) }.tabPage(.light)
                    } label: { Label("You", systemImage: "person") }
                }
                #if os(iOS)
                // Below the pages, not over them, so nothing on a page is ever hidden behind it.
                LYRATabBar(selection: $router.tab).environment(\.colorScheme, scheme(for: router.tab))
                #endif
                }
            } else {
                OnboardingFlow(talk: talk, call: call)
            }
        }
        .voiceCover(isPresented: $router.voiceOpen) {
            VoiceView(model: talk)
                .sheet(item: Binding(get: { router.voiceOpen ? talk.mealToLog : nil }, set: { talk.mealToLog = $0 })) { r in
                    NavigationStack { LogMealView(existing: nil, text: r.text) }
                }
        }
        .sheet(item: Binding(get: { router.voiceOpen ? nil : talk.mealToLog }, set: { talk.mealToLog = $0 })) { r in
            NavigationStack { LogMealView(existing: nil, text: r.text) }
        }
        #if os(iOS)
        .fullScreenCover(isPresented: Binding(get: { LYRACallClient.shared.state.isLive }, set: { if !$0 { LYRACallClient.shared.hangUp() } })) {
            LiveCallView()
        }
        // Phone → Recents → LYRA: calling back starts a new LYRA call.
        .onContinueUserActivity("INStartCallIntent") { _ in LYRACallClient.shared.call() }
        #endif
        .sheet(isPresented: Binding(get: { call.inCall }, set: { if !$0 { Task { await call.hangUp() } } })) {
            CallView(model: call)
        }
        .onChange(of: inbox.pending) { _, purpose in
            guard let purpose else { return }
            inbox.pending = nil
            Task { await call.answer(purpose) }
        }
        // Nicole's model takes ~4-5 s of CPU to prepare (measured on the iPhone). Prepared only when voice is about to be
        // used: the Assistant opened, or the voice screen (listening takes long enough for it to finish). Not at launch.
        .modifier(PrepareNicoleWhenNeeded(router: router))
        #if os(macOS)
        .task { TelephoneService.shared.restoreAfterLaunch() }
        #else
        .task { await AppSigning.scheduleReminder() }
        #endif
        .task { await AccountClient.shared.refreshAtLaunch() }
        #if DEBUG
        .onAppear { PerfProbe.mark("firstScreen") }
        #endif
        #if DEBUG
        .task { DebugDesignImport.runIfRequested() }
        .task { WalletSelfTest.runIfRequested() }
        .task { await VoiceSelfTest.runIfRequested() }
        .task { if UserDefaults.standard.bool(forKey: "debugVoicePreviews") { await VoicePreviews.run() } }
        .task {
            // Simulator screenshots only (launch arguments): load the labelled sample messages, then ask the
            // local career-updates question. No model call. Not in release builds.
            let d = UserDefaults.standard
            if d.bool(forKey: "debugSamples") { await SentinelFeed.shared.loadSamples() }
            if d.bool(forKey: "debugNicole") { await NicoleEngine.debugMeasure(speaker: settings.makeSpeaker()) }
            if d.integer(forKey: "debugNicoleMinutes") > 0 {   // sustained-speech energy test (Debug only)
                let s = settings.makeSpeaker(), end = Date().addingTimeInterval(Double(min(d.integer(forKey: "debugNicoleMinutes"), 10)) * 60)
                var n = 0, peak: UInt64 = 0, thermal = Set<String>()
                let cpu0 = DebugUsage.cpuSeconds(), t0 = Date()
                while Date() < end {
                    _ = await s.speak("Here is your afternoon. You have two meetings, the first at three thirty. It will stay cloudy, with a high of four degrees, and you have walked six thousand steps so far.")
                    n += 1; peak = max(peak, DebugUsage.footprint()); thermal.insert("\(ProcessInfo.processInfo.thermalState.rawValue)")
                }
                let wall = Date().timeIntervalSince(t0), cpu = DebugUsage.cpuSeconds() - cpu0
                print(String(format: "NICOLE loop: %d replies in %.0f s, nicole=%@, CPU %.1f s (%.1f %% of one core), peak footprint %.0f MB, thermal states %@ (0 nominal, 1 fair, 2 serious, 3 critical)",
                             n, wall, s.lastUsedNicole ? "yes" : "no", cpu, 100 * cpu / wall, Double(peak) / 1_048_576, thermal.sorted().joined(separator: ",")))
            }
            if let n = d.string(forKey: "debugMembershipName") { MembershipStore.shared.create(name: n) }   // Simulator only
            if d.bool(forKey: "debugInsights") { ActivityStore.shared.loadScreenshotSamples() }
            if d.bool(forKey: "debugChat") { await talk.send("What's on my schedule today?") }
            if d.bool(forKey: "debugCall") { await call.answer(.jobAlert) }   // practice call screen; no model call
            // Call transport test on one Mac (Simulator ↔ Mac app). A throwaway code is passed on both sides.
            if let typed = d.string(forKey: "debugCallPairing"), let code = PairingCode(typed: typed) {
                CallKeychain.save(code)
                #if os(macOS)
                LYRAEndpoint.shared.debugUse(code)
                #else
                _ = LYRACallClient.shared.pair(typed)
                if d.bool(forKey: "debugCallDial") {
                    #if targetEnvironment(simulator)
                    if let names = d.string(forKey: "debugCallUtterances") {
                        let docs = URL.documentsDirectory
                        LYRACallClient.shared.debugQueue(names.split(separator: ",").map { docs.appending(path: String($0)) })
                    }
                    LYRACallClient.shared.debugTransportCall(purpose: d.string(forKey: "debugCallPurpose").flatMap(CallReason.Kind.init(rawValue:)))
                    #else
                    LYRACallClient.shared.call()
                    #endif
                    let after = d.double(forKey: "debugCallHangUpAfter")
                    if after > 0 { try? await Task.sleep(for: .seconds(after)); LYRACallClient.shared.hangUp() }
                }
                #endif
            }
        }
        #endif
        .id(look)                                                // a new look redraws every ground
        .overlay { if appLock.locked { LockScreen(lock: appLock) } }
        // The window follows the selected tab, so the status bar and any sheet match the page beneath.
        .preferredColorScheme(settings.onboardingComplete ? scheme(for: router.tab) : .light)
        .onChange(of: phase) { _, p in lockAndVoice(p) }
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

extension RootView {
    /// The reference fixes each tab's appearance: Home and the Assistant are obsidian, Insights and You are ivory.
    /// Automations isn't in the reference: it follows Appearance in You → Personalisation, obsidian when that is System.
    func scheme(for tab: AppRouter.Destination) -> ColorScheme {
        switch tab {
        case .home: look == LYRALook.editorial.rawValue ? .light : .dark
        case .chat: .dark
        case .insights, .you: .light
        default: settings.colorScheme ?? .dark
        }
    }
}

extension View {
    /// A tab's page: its fixed appearance, and the system tab bar hidden in favour of LYRATabBar.
    func tabPage(_ scheme: ColorScheme) -> some View {
        self.environment(\.colorScheme, scheme)
            #if os(iOS)
            .toolbar(.hidden, for: .tabBar)
            #endif
    }
}

/// The reference's tab bar: flat, the page's own colour, a hairline on top, line icons with small labels; the
/// selected tab in champagne. Drawn here because the system bar on iOS 27 floats over the page in glass.
struct LYRATabBar: View {
    static let height: CGFloat = 58
    @Binding var selection: AppRouter.Destination
    @Environment(\.colorScheme) private var scheme

    static let items: [(AppRouter.Destination, String, String)] = [
        (.home, "Home", "house"), (.chat, "Assistant", "waveform"), (.automations, "Automations", "square.3.layers.3d"),
        (.insights, "Insights", "chart.bar"), (.you, "You", "person"),
    ]

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Self.items, id: \.1) { tab, title, symbol in
                let on = selection == tab
                Button { selection = tab } label: {
                    VStack(spacing: 4) {
                        Image(systemName: symbol).symbolVariant(on ? .fill : .none)
                            .font(.system(size: 21, weight: .light)).frame(height: 26)
                        Text(title).font(.system(size: 10.5, weight: on ? .medium : .regular))
                    }
                    // Obsidian pages: the selected tab in champagne. Ivory pages: in ink, on a soft pill (newest reference).
                    .foregroundStyle(on ? (scheme == .dark ? Theme.accent : Theme.ink) : Theme.ink.opacity(scheme == .dark ? 0.78 : 0.82))
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .background {
                        if on && scheme == .light { RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.control).padding(.horizontal, 4) }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(title)
                .accessibilityAddTraits(on ? [.isSelected, .isButton] : .isButton)
            }
        }
        .padding(.top, 8)
        .padding(.horizontal, 6)
        .frame(height: Self.height, alignment: .top)
        .background { Theme.background.ignoresSafeArea(edges: .bottom) }
        .overlay(alignment: .top) { Hairline() }
        .sensoryFeedback(.selection, trigger: selection)
    }
}

#if DEBUG
/// Debug measurements only: this process's CPU time and memory footprint.
enum DebugUsage {
    static func cpuSeconds() -> Double {
        var u = rusage(); getrusage(RUSAGE_SELF, &u)
        return Double(u.ru_utime.tv_sec + u.ru_stime.tv_sec) + Double(u.ru_utime.tv_usec + u.ru_stime.tv_usec) / 1_000_000
    }
    static func footprint() -> UInt64 {
        var info = task_vm_info_data_t(); var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let r = withUnsafeMutablePointer(to: &info) { $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) } }
        return r == KERN_SUCCESS ? info.phys_footprint : 0
    }
}
#endif


/// Prepares Nicole when the Assistant tab or the voice screen opens (see RootView).
private struct PrepareNicoleWhenNeeded: ViewModifier {
    var router: AppRouter
    func body(content: Content) -> some View {
        content
            .onChange(of: router.tab, initial: true) { _, t in if t == .chat { LYRAApp.prepareNicole() } }
            .onChange(of: router.voiceOpen, initial: true) { _, open in if open { LYRAApp.prepareNicole() } }
    }
}
