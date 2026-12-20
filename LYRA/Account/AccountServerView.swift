import SwiftUI

/// Sign in, register, email codes, two-factor, devices, sign out and deletion for the LYRA account server.
struct AccountServerView: View {
    @State private var client = AccountClient.shared
    @State private var mode = Mode.signIn
    @State private var email = ""
    @State private var password = ""
    @State private var name = ""
    @State private var code = ""
    @State private var mfaToken: String?
    @State private var codeSent = false
    @State private var devices: [AccountClient.Device] = []
    @State private var busy = false
    @State private var message: String?
    @State private var confirmDelete = false
    @State private var deletePassword = ""

    enum Mode: String, CaseIterable { case signIn = "Sign in", register = "Create account", code = "Email code", reset = "Reset password" }

    var body: some View {
        Form {
            if !client.isConfigured {
                Section {
                    Text("LYRA's account server isn't running anywhere yet, so there's nothing to sign in to. Everything in LYRA keeps working on this device.")
                        .font(.callout).foregroundStyle(.secondary)
                }
                #if DEBUG
                Section("Development server") {
                    TextField("http://your-mac.local:8000", text: Binding(get: { client.serverURL }, set: { client.serverURL = $0 }))
                        .autocorrectionDisabled()
                }
                #endif
            } else if let p = client.profile {
                signedIn(p)
            } else if let token = mfaToken {
                Section {
                    TextField("6-digit code or a recovery code", text: $code).textContentType(.oneTimeCode)
                    action("Continue") { try await client.secondFactor(token: token, code: code); mfaToken = nil; await loadDevices() }
                } header: { Text("Two-factor authentication") } footer: { Text("Use the code from your authenticator app.") }
            } else {
                form
            }
        }
        .navigationTitle("LYRA account")
        .disabled(busy)
        .task { if client.isConfigured, client.hasSession, client.profile == nil { try? await client.loadProfile(); await loadDevices() } }
        .alert("Account", isPresented: .init(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(message ?? "") }
    }

    @ViewBuilder private var form: some View {
        Section {
            Picker("", selection: $mode) { ForEach(Mode.allCases, id: \.self) { Text($0.rawValue).tag($0) } }
                .pickerStyle(.menu).onChange(of: mode) { codeSent = false; code = "" }
            TextField("Email", text: $email).textContentType(.emailAddress).autocorrectionDisabled()
                #if os(iOS)
                .keyboardType(.emailAddress).textInputAutocapitalization(.never)
                #endif
            if mode == .register { TextField("Your name", text: $name).textContentType(.name) }
            if mode == .signIn || mode == .register || (mode == .reset && codeSent) {
                SecureField(mode == .reset ? "New password" : "Password", text: $password)
                    .textContentType(mode == .signIn ? .password : .newPassword)
            }
            if codeSent { TextField("6-digit code", text: $code).textContentType(.oneTimeCode) }
        } footer: {
            Text(mode == .register ? "At least 10 characters. We'll email you a code to confirm the address." : "Only your email, name, settings and signed-in devices are kept on the server.")
        }
        Section {
            switch (mode, codeSent) {
            case (.signIn, _): action("Sign in") { handle(try await client.login(email: email, password: password)) }
            case (.register, false): action("Create account") { try await client.register(email: email, password: password, name: name); codeSent = true }
            case (.register, true): action("Confirm email") { handle(try await client.verifyEmail(email: email, code: code)) }
            case (.code, false): action("Email me a code") { try await client.requestCode(email: email, purpose: "login"); codeSent = true }
            case (.code, true): action("Sign in") { handle(try await client.login(email: email, code: code)) }
            case (.reset, false): action("Email me a code") { try await client.requestCode(email: email, purpose: "reset_password"); codeSent = true }
            case (.reset, true): action("Change password") {
                try await client.resetPassword(email: email, code: code, newPassword: password)
                mode = .signIn; message = "Password changed. Sign in with your new password."
            }
            }
        }
    }

    @ViewBuilder private func signedIn(_ p: AccountClient.Profile) -> some View {
        Section("Signed in") {
            LabeledContent("Name", value: p.displayName.isEmpty ? "—" : p.displayName)
            LabeledContent("Email", value: p.email ?? "Hidden by Apple")
            LabeledContent("Two-factor", value: p.mfaEnabled ? "On" : "Off")
        }
        Section {
            ForEach(devices) { d in
                HStack {
                    VStack(alignment: .leading) {
                        Text(d.deviceName + (d.current ? " (this device)" : ""))
                        Text(d.platform).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if !d.current {
                        Button("Sign out", role: .destructive) { run { try await client.revoke(d.id); await loadDevices() } }.buttonStyle(.borderless)
                    }
                }
            }
        } header: { Text("Signed-in devices") }
        Section {
            Button("Sign out") { Task { await client.signOut() } }
            Button("Delete account", role: .destructive) { confirmDelete = true }
        }
        .alert("Delete your LYRA account?", isPresented: $confirmDelete) {
            if p.hasPassword { SecureField("Password", text: $deletePassword) }
            Button("Delete", role: .destructive) { run { try await client.deleteAccount(password: p.hasPassword ? deletePassword : nil) } }
            Button("Cancel", role: .cancel) {}
        } message: { Text("Your account, devices and security log are deleted from the server. What's stored on this device stays.") }
    }

    private func handle(_ r: AccountClient.SignIn) {
        if case .needsCode(let t) = r { mfaToken = t; code = "" } else { Task { await loadDevices() } }
        password = ""
    }
    private func loadDevices() async { devices = (try? await client.devices()) ?? [] }
    private func action(_ title: String, _ work: @escaping () async throws -> Void) -> some View {
        Button(title) { run(work) }.frame(maxWidth: .infinity)
    }
    private func run(_ work: @escaping () async throws -> Void) {
        busy = true
        Task {
            do { try await work() } catch { message = error.localizedDescription }
            busy = false
        }
    }
}
