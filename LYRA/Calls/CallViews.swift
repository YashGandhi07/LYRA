import LYRAKit
import SwiftUI

/// You → Calls. On the Mac: answer calls and show the pairing code. On the iPhone: pair once, then call LYRA.
struct CallsSettingsView: View {
    var body: some View {
        Form {
            #if os(macOS)
            MacEndpointSection()
            TelephoneLineSection()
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
/// Settings → Calls → Telephone line (Mac). Every status shown here comes from the running service.
private struct TelephoneLineSection: View {
    @State private var service = TelephoneService.shared
    @State private var registrar = ""
    @State private var port = "5061"
    @State private var username = ""
    @State private var password = ""
    @State private var lyraNumber = ""
    @State private var approvedNumber = ""
    @State private var ownerName = ""
    @State private var requireForwardSecrecy = true
    @State private var passphrase = ""
    @State private var passphraseAgain = ""
    @State private var message: String?
    @State private var settings = PhoneCallStore.settings
    @State private var triggers = PhoneCallStore.triggers

    var body: some View {
        Section {
            Toggle("Telephone line", isOn: Binding(get: { service.wanted },
                                                   set: { $0 ? service.start() : service.stop() }))
                .disabled(!service.isConfigured)
            statusRow
            if service.status == .registered {
                Button("Call my phone now") { message = service.testCall() ? "Calling your phone…" : (service.lastDecision ?? "LYRA couldn't call.") }
            }
            if case .inCall = service.status { Button("Hang up", role: .destructive) { service.hangUp() } }
            if let message { Text(message).font(.callout).foregroundStyle(.secondary) }
        } header: { Text("Telephone line") } footer: {
            Text("Gives LYRA a real phone number through a SIP carrier. The Mac connects out over TLS, so no ports are opened, and call audio between the Mac and the carrier is encrypted with SRTP. Beyond the carrier, phone calls use the ordinary telephone network, which isn't encrypted. Only your approved number is answered or called.")
        }
        Section {
            // Telnyx: TLS 1.3 with forward secrecy (handshake checked 13 Dec 2026). The SIP username and password come
            // from a credential connection in the Telnyx portal, with SRTP turned on for that connection.
            Button("Use Telnyx settings") { registrar = "sip.telnyx.com"; port = "5061" }
            TextField("Carrier server (for example sip.telnyx.com)", text: $registrar)
            TextField("TLS port", text: $port)
            TextField("SIP username (sub-account)", text: $username)
            SecureField(TelephoneKeychain.password() == nil ? "SIP password" : "SIP password (saved; type to replace)", text: $password)
            TextField("LYRA's number", text: $lyraNumber)
            TextField("Your phone number (the only one LYRA calls or answers)", text: $approvedNumber)
            TextField("Your name, for greetings", text: $ownerName)
            Toggle("Require forward secrecy", isOn: $requireForwardSecrecy)
            Button("Save carrier settings") { saveCarrier() }
                .disabled(registrar.isEmpty || username.isEmpty || lyraNumber.isEmpty || approvedNumber.isEmpty)
        } header: { Text("Carrier account") } footer: {
            Text("Stored in this Mac's Keychain only. The password is never shown again or written anywhere else. Forward secrecy means a later leak of the carrier's server key can't expose recorded calls; some carriers (voip.ms, as measured in December 2026) don't offer it.")
        }
        Section {
            Label(service.hasPassphrase ? "Passphrase set" : "No passphrase: LYRA won't use personal information on calls",
                  systemImage: service.hasPassphrase ? "checkmark.shield" : "shield.slash")
            SecureField("New passphrase (at least three words)", text: $passphrase)
            SecureField("Repeat it", text: $passphraseAgain)
            Button("Save passphrase") {
                guard passphrase == passphraseAgain else { message = "The two passphrases don't match."; return }
                message = service.setPassphrase(passphrase) ? "Passphrase saved." : "Use at least three words."
                passphrase = ""; passphraseAgain = ""
            }.disabled(passphrase.isEmpty)
        } header: { Text("Caller verification") } footer: {
            Text("Caller ID can be faked, so LYRA asks for this spoken passphrase before sharing anything personal. Only a salted PBKDF2 hash is kept, in the Keychain. Three wrong tries end the call; five in an hour pause checks for an hour.")
        }
        Section {
            Toggle("Let LYRA call my phone", isOn: $settings.enabled)
            Picker("Call for", selection: $settings.minimumUrgency) {
                Text("Urgent only").tag(Urgency.high); Text("Important and urgent").tag(Urgency.normal)
            }
            Stepper("Quiet hours from \(settings.quietStartHour):00", value: $settings.quietStartHour, in: 0...23)
            Stepper("Quiet hours until \(settings.quietEndHour):00", value: $settings.quietEndHour, in: 0...23)
            Stepper("At most \(settings.maxCallsPerDay) calls a day", value: $settings.maxCallsPerDay, in: 1...6)
            Toggle("Before appointments (\(triggers.appointmentLeadMinutes) min)", isOn: $triggers.appointments)
            Toggle("Urgent reminders due within \(triggers.reminderLeadMinutes) min", isOn: $triggers.urgentReminders)
            Toggle("Daily call at \(String(format: "%02d:%02d", triggers.scheduledHour, triggers.scheduledMinute))", isOn: $triggers.scheduledCall)
            if triggers.scheduledCall {
                Stepper("Hour \(triggers.scheduledHour)", value: $triggers.scheduledHour, in: 0...23)
            }
            if let d = service.lastDecision { Text("Last decision: \(d)").font(.callout).foregroundStyle(.secondary) }
        } header: { Text("Calls from LYRA") } footer: {
            Text("Off until you turn it on. Quiet hours, the daily limit and no-repeat rules always apply; a missed or declined call isn't retried that day, and voicemail never gets a message. Say “stop calling me” on any call to turn this off. Important career news from your iPhone can ask this Mac to call too.")
        }
        .onChange(of: settings) { _, v in PhoneCallStore.settings = v }
        .onChange(of: triggers) { _, v in PhoneCallStore.triggers = v }
        Section {
            if service.recentCalls.isEmpty { Text("No calls from LYRA yet.").foregroundStyle(.secondary) }
            ForEach(Array(service.recentCalls.enumerated()), id: \.offset) { _, e in
                LabeledContent(e.reason.kind.rawValue) {
                    Text("\(e.date.formatted(date: .abbreviated, time: .shortened)) · \(e.outcome.map(CallText.ended) ?? "ringing")")
                }
            }
            ForEach(Array(service.diagnostics.reversed().enumerated()), id: \.offset) { _, line in
                Text(line).font(.caption.monospaced()).foregroundStyle(.secondary)
            }
            Button("Forget telephone settings", role: .destructive) { service.forgetEverything(); message = "Telephone settings removed from this Mac." }
        } header: { Text("History and diagnostics") } footer: {
            Text("Kept on this Mac: when, why (the kind only) and the outcome. No numbers, words or audio.")
        }
        .onAppear(perform: load)
    }

    @ViewBuilder private var statusRow: some View {
        switch service.status {
        case .off: Text(service.isConfigured ? "Off." : "Add a carrier account below first.").foregroundStyle(.secondary)
        case .notConfigured: Text("Add a carrier account below first.").foregroundStyle(.secondary)
        case .connecting: Label("Connecting to the carrier…", systemImage: "arrow.triangle.2.circlepath")
        case .registered: Label("Registered\(service.registeredAt.map { " at \($0.formatted(date: .omitted, time: .shortened))" } ?? ""). LYRA's number is live while this Mac is awake and LYRA is open.", systemImage: "phone.connection").foregroundStyle(Theme.teal)
        case .inCall(let who): Label("In a call: \(who)", systemImage: "phone.fill").foregroundStyle(Theme.teal)
        case .failed(let why): Label(why, systemImage: "exclamationmark.triangle").foregroundStyle(Theme.amber)
        }
    }

    private func load() {
        guard let c = TelephoneKeychain.configuration() else { return }
        registrar = c.registrar; port = String(c.port); username = c.username
        lyraNumber = c.lyraNumber.e164; approvedNumber = c.approvedNumber.e164; ownerName = c.ownerName
        requireForwardSecrecy = c.requireForwardSecrecy
    }

    private func saveCarrier() {
        guard let lyra = PhoneNumber(lyraNumber), let mine = PhoneNumber(approvedNumber) else {
            message = "Enter both numbers as Canadian or US numbers, for example 416 555 0142."; return
        }
        do {
            try service.save(configuration: TelephonyConfiguration(registrar: registrar.trimmingCharacters(in: .whitespaces),
                                                                    port: Int(port) ?? 5061, username: username,
                                                                    lyraNumber: lyra, approvedNumber: mine, ownerName: ownerName,
                                                                    requireForwardSecrecy: requireForwardSecrecy),
                             password: password)
            password = ""
            message = TelephoneKeychain.password() == nil ? "Saved. Add the SIP password too." : "Carrier settings saved."
        } catch {
            message = "Check the server name (a host name, not an address), the port, and that the two numbers differ."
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
            VoiceWave(state: client.lyraSpeaking ? .speaking : (client.state == .active ? .listening : .thinking),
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
                CallButton(symbol: "phone.down.fill", label: "End", tint: Theme.champagne) { client.hangUp() }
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
                Image(systemName: symbol).font(.title2).foregroundStyle(tint == Theme.champagne ? Theme.night : .white)
                    .frame(width: 68, height: 68).background(tint, in: Circle())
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
