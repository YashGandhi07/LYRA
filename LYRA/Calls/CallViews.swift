import LYRAKit
import SwiftUI

/// You → Calls. On the Mac: answer calls and show the pairing code. On the iPhone: pair once, then call LYRA.
struct CallsSettingsView: View {
    var body: some View {
        Form {
            #if os(macOS)
            MacEndpointSection()
            #else
            PhoneCallSection()
            #endif
            #if os(iOS)
            ReachOutSection()
            #endif
            Section("How calls work") {
                Text("A LYRA call is a real, encrypted voice call over your home network between your iPhone and LYRA on your Mac. Your Mac hears you, thinks and speaks on the device; nothing goes to the internet. It isn't a phone number, so it can't be reached from other phones or outside your network. LYRA always introduces itself as an AI assistant, and calls aren't recorded.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
    }
}

/// LYRA reaching out: off by default, with the rules it follows, its history and an instant off switch.
private struct ReachOutSection: View {
    @State private var caller = ProactiveCaller.shared
    var body: some View {
        Section {
            Toggle("Let LYRA ask me to call", isOn: Binding(get: { caller.settings.enabled }, set: { on in on ? caller.update { $0.enabled = true } : caller.stopAll() }))
            if caller.settings.enabled {
                Picker("Only for", selection: Binding(get: { caller.settings.minimumUrgency }, set: { u in caller.update { $0.minimumUrgency = u } })) {
                    Text("Urgent news").tag(Urgency.high)
                    Text("Important news").tag(Urgency.normal)
                }
                Stepper("Quiet from \(Self.hour(caller.settings.quietStartHour))", value: Binding(get: { caller.settings.quietStartHour }, set: { h in caller.update { $0.quietStartHour = h } }), in: 0...23)
                Stepper("Quiet until \(Self.hour(caller.settings.quietEndHour))", value: Binding(get: { caller.settings.quietEndHour }, set: { h in caller.update { $0.quietEndHour = h } }), in: 0...23)
                Stepper("At most \(caller.settings.maxCallsPerDay) a day", value: Binding(get: { caller.settings.maxCallsPerDay }, set: { n in caller.update { $0.maxCallsPerDay = n } }), in: 1...5)
            }
            if let why = caller.lastDecision { LabeledContent("Last decision") { Text(why).foregroundStyle(.secondary) } }
        } header: { Text("LYRA reaching out") } footer: {
            Text("When genuinely important news arrives, LYRA can send a notification asking you to call, with Call LYRA and Stop LYRA calls buttons. It never asks twice about the same thing, stays quiet in quiet hours, waits at least an hour between asks, and won't ask again the same day if you dismiss one. LYRA can't ring your iPhone like a phone call: that needs VoIP push (PushKit), which requires a paid Apple Developer Program membership.")
        }
        if !caller.ledger.entries.isEmpty {
            Section {
                ForEach(Array(caller.ledger.entries.suffix(10).reversed().enumerated()), id: \.offset) { _, e in
                    LabeledContent(Self.label(e.reason.kind)) {
                        Text("\(e.date.formatted(date: .abbreviated, time: .shortened)) · \(Self.outcome(e.outcome))").foregroundStyle(.secondary)
                    }
                }
                Button("Clear history", role: .destructive) { caller.clearHistory() }
            } header: { Text("Recent asks") } footer: { Text("Only the date, the kind of news and what happened, for 30 days. No message text.") }
        }
    }

    static func hour(_ h: Int) -> String {
        Calendar.current.date(bySettingHour: h, minute: 0, second: 0, of: Date())?.formatted(date: .omitted, time: .shortened) ?? "\(h):00"
    }
    static func label(_ k: CallReason.Kind) -> String {
        switch k {
        case .wakeUp: "Wake-up"; case .appointment: "Appointment"; case .deadline: "Deadline"
        case .importantMessage: "Important message"; case .jobNews: "Job news"; case .scheduledConversation: "Scheduled talk"
        }
    }
    static func outcome(_ o: CallEndReason?) -> String {
        switch o {
        case nil: "no answer yet"
        case .declined?: "dismissed"
        default: "you called"
        }
    }
}

#if os(macOS)
private struct MacEndpointSection: View {
    @State private var endpoint = LYRAEndpoint.shared
    var body: some View {
        Section {
            Toggle("Answer calls on this Mac", isOn: Binding(get: { endpoint.status != .off }, set: { $0 ? endpoint.start() : endpoint.stop() }))
                .disabled(endpoint.pairing == nil)
            switch endpoint.status {
            case .off: Text("Off. Your Mac isn't listening.").foregroundStyle(.secondary)
            case .waiting: Label("Waiting for your iPhone. Keep LYRA open and the Mac awake.", systemImage: "antenna.radiowaves.left.and.right")
            case .inCall(let who): Label("In a call with \(who)", systemImage: "phone.fill").foregroundStyle(Theme.teal)
            case .failed(let why): Label(why, systemImage: "exclamationmark.triangle").foregroundStyle(Theme.amber)
            }
            ForEach(Array(endpoint.captions.enumerated()), id: \.offset) { _, line in Text(line).font(.callout) }
        } header: { Text("This Mac") }
        Section {
            if let code = endpoint.pairing {
                LabeledContent("Pairing code") { Text(code.display).font(.body.monospaced()).textSelection(.enabled) }
                Button("New code (unpairs your iPhone)") { endpoint.newPairingCode() }
                Button("Forget pairing", role: .destructive) { endpoint.forgetPairing() }
            } else {
                Button("Create a pairing code") { endpoint.newPairingCode() }
            }
        } header: { Text("Pairing") } footer: {
            Text("Type this code once in LYRA on your iPhone (You → Calls). It's stored in the Keychain on both devices and encrypts every call.")
        }
    }
}
#else
private struct PhoneCallSection: View {
    @State private var client = LYRACallClient.shared
    @State private var typed = ""
    @State private var problem: String?
    var body: some View {
        Section {
            if client.isPaired {
                Button { client.call() } label: { Label("Call LYRA", systemImage: "phone.fill") }
                    .disabled(client.state == .dialing || client.state == .authenticating || client.state == .active)
                Button("Forget my Mac", role: .destructive) { client.forget() }
            } else {
                TextField("Pairing code from your Mac", text: $typed)
                    .textInputAutocapitalization(.characters).autocorrectionDisabled()
                    .font(.body.monospaced())
                Button("Pair") { problem = client.pair(typed) ? nil : "That code isn't valid. It has 20 letters and digits." ; if problem == nil { typed = "" } }
                    .disabled(typed.isEmpty)
                if let problem { Text(problem).foregroundStyle(Theme.urgent) }
            }
            if case .ended(let why) = client.state, why != .localHangUp, why != .remoteHangUp {
                Text(CallText.ended(why)).font(.footnote).foregroundStyle(.secondary)
            }
        } header: { Text("Call LYRA") } footer: {
            Text("On your Mac: open LYRA → Settings → Calls, create a pairing code and turn on Answer calls. Your iPhone and Mac must be on the same Wi-Fi. Calls also appear in Phone → Recents, so you can call LYRA back from there.")
        }
    }
}

/// The in-call screen. CallKit shows the system call UI on the lock screen; this is what LYRA shows when open.
struct LiveCallView: View {
    @State private var client = LYRACallClient.shared
    var body: some View {
        VStack(spacing: 28) {
            Spacer()
            VoiceOrb(state: client.lyraSpeaking ? .speaking : (client.state == .active ? .listening : .thinking),
                     level: client.lyraSpeaking ? 0.6 : 0.2, lastWord: client.lyraSpeaking ? Date() : nil, size: 220)
            VStack(spacing: 6) {
                Text("LYRA").font(.title.weight(.semibold)).foregroundStyle(.white)
                Text(CallText.status(client.state)).font(.callout).foregroundStyle(.white.opacity(0.7))
            }
            Text(client.caption).font(.body).foregroundStyle(.white.opacity(0.9)).multilineTextAlignment(.center)
                .padding(.horizontal, 28).frame(minHeight: 80, alignment: .top).animation(.easeOut, value: client.caption)
            Spacer()
            HStack(spacing: 44) {
                CallButton(symbol: client.isMuted ? "mic.slash.fill" : "mic.fill", label: client.isMuted ? "Unmute" : "Mute", tint: .white.opacity(0.14)) {
                    client.isMuted.toggle()
                }
                CallButton(symbol: "phone.down.fill", label: "End", tint: Theme.urgent) { client.hangUp() }
                CallButton(symbol: "hand.raised.fill", label: "Interrupt", tint: .white.opacity(0.14)) { client.interrupt() }
                    .disabled(!client.lyraSpeaking)
            }
            .padding(.bottom, 40)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(NightBackground().ignoresSafeArea())
        .sensoryFeedback(.impact(weight: .medium), trigger: client.state == .active)
    }
}

private struct CallButton: View {
    var symbol: String, label: String, tint: Color
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            VStack(spacing: 8) {
                Image(systemName: symbol).font(.title2).foregroundStyle(.white).frame(width: 68, height: 68).background(tint, in: Circle())
                Text(label).font(.caption).foregroundStyle(.white.opacity(0.8))
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}
#endif

enum CallText {
    static func status(_ s: CallState) -> String {
        switch s {
        case .idle: ""
        case .dialing: "Finding LYRA on your Mac…"
        case .ringing: "Ringing…"
        case .authenticating: "Connecting securely…"
        case .active: "Connected · encrypted · on your network"
        case .ended(let why): ended(why)
        }
    }
    static func ended(_ why: CallEndReason) -> String {
        switch why {
        case .localHangUp, .remoteHangUp: "Call ended."
        case .declined: "Declined."
        case .unanswered, .unreachable: "LYRA's Mac didn't answer. Check that LYRA is open on the Mac, Answer calls is on, and both are on the same Wi-Fi."
        case .connectionLost: "The connection dropped."
        case .authenticationFailed: "Your Mac didn't accept this iPhone. The pairing code may have changed; pair again."
        case .timedOut: "Your Mac didn't complete the secure connection in time. If its pairing code changed, pair again."
        case .busy: "LYRA is already in a call."
        }
    }
}
