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

    init() { ProactiveCaller.shared.register() }

    var body: some Scene {
        WindowGroup {
            RootView(talk: talk, briefing: briefing, call: call)
                .environment(settings)
                .environment(briefing)
                .environment(router)
                .environment(feed)
                .preferredColorScheme(settings.colorScheme)
                .tint(Theme.accentSoft)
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

    var body: some View {
        @Bindable var router = router
        Group {
            if settings.onboardingComplete {
                TabView(selection: $router.tab) {
                    Tab(value: AppRouter.Destination.home) {
                        HomeView(talk: talk, briefing: briefing, call: call)
                    } label: { TabLabel(title: "Home", symbol: "house") }
                    Tab(value: AppRouter.Destination.chat) {
                        ChatView(model: talk)
                    } label: { TabLabel(title: "Assistant", symbol: "sparkles") }
                    Tab(value: AppRouter.Destination.automations) {
                        AutomationsView(call: call)
                    } label: { TabLabel(title: "Automations", symbol: "square.stack.3d.up") }
                    Tab(value: AppRouter.Destination.insights) {
                        InsightsView()
                    } label: { TabLabel(title: "Insights", symbol: "chart.bar") }
                    Tab(value: AppRouter.Destination.you) {
                        NavigationStack { SettingsView(talk: talk, call: call) }
                    } label: { TabLabel(title: "You", symbol: "person.crop.circle") }
                }
            } else {
                OnboardingView()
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
        .task(priority: .utility) {
            // Prepare Nicole ahead of time: her first render takes seconds. Skipped in Low Power Mode or when off.
            guard NicoleEngine.isInstalled, NicoleEngine.isEnabled, !ProcessInfo.processInfo.isLowPowerModeEnabled else { return }
            try? await Task.sleep(for: .seconds(5))
            try? await NicoleEngine.shared.prepare()
        }
        #if os(macOS)
        .task { TelephoneService.shared.restoreAfterLaunch() }
        #else
        .task { await AppSigning.scheduleReminder() }
        #endif
        #if DEBUG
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
        .overlay { if appLock.locked { LockScreen(lock: appLock) } }
        .onChange(of: phase) { _, p in
            if p == .background { appLock.wentAway() } else if p == .active { appLock.cameBack() }
        }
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

/// A tab label with an outline symbol, as in the design (the tab bar would otherwise fill it).
private struct TabLabel: View {
    var title: String
    var symbol: String
    var body: some View {
        Label { Text(title) } icon: { Image(systemName: symbol).environment(\.symbolVariants, .none) }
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
