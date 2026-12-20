import LYRAKit
import SwiftUI

/// First run, from the approved onboarding and personalisation references: welcome, email, the six-digit code,
/// "Make it yours" (name and Face ID), the look, the home layout, permissions and the wallet. Every step after the
/// welcome can be skipped, and "Use LYRA offline" skips the account entirely: nothing in LYRA requires one.
struct OnboardingFlow: View {
    var talk: TalkModel
    var call: CallModel
    @Environment(AppSettings.self) private var settings
    @State private var client = AccountClient.shared
    @State private var step = Step.welcome
    @State private var email = ""
    @State private var password = ""
    @State private var usePassword = false
    @State private var code = ""
    @State private var mfaToken: String?
    @State private var firstName = ""
    @State private var preferredName = ""
    @State private var faceID = false
    @State private var look = LYRALook.executive
    @State private var background = "toronto"
    @State private var showBriefing = true
    @State private var showSchedule = true
    @State private var showHealth = true
    @State private var addingCard = false
    @State private var resetting = false
    @State private var speechModel: String?
    @State private var busy = false
    @State private var message: String?
    @State private var resendAt = Date.distantPast
    @State private var legalDoc: String?
    @FocusState private var focus: Bool

    enum Step: Int { case welcome, email, code, yours, look, home, permissions, wallet }
    private static let ink = Color(red: 0.165, green: 0.149, blue: 0.137)       // charcoal text
    private static let forest = Color(red: 0.204, green: 0.286, blue: 0.173)    // final design: buttons and controls
    private static let ivory = Color(red: 0.969, green: 0.945, blue: 0.910)

    var body: some View {
        Group {
            if step == .welcome { welcome } else { page }
        }
        #if DEBUG
        .onAppear { if let s = Step(rawValue: UserDefaults.standard.integer(forKey: "debugOnboardingStep")), s != .welcome { step = s } }   // screenshots
        #endif
        .disabled(busy)
        .animation(.easeInOut(duration: 0.25), value: step)
        .alert("LYRA", isPresented: .init(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(message ?? "") }
        .sheet(item: Binding(get: { legalDoc.map(LegalID.init) }, set: { legalDoc = $0?.id })) { d in
            NavigationStack {
                MarkdownDocView(name: d.id).screenBackground()
                    .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { legalDoc = nil } } }
            }
        }
        .sheet(isPresented: $addingCard) { NavigationStack { CardEditorView(card: nil) } }
        .sheet(isPresented: $resetting) { NavigationStack { AccountServerView() } }
    }

    // MARK: Welcome

    private var welcome: some View {
        // The photo keeps roughly its own shape (it is 1152 x 450): stretched to the full screen height it would blur.
        ZStack(alignment: .top) {
            Theme.ink.ignoresSafeArea()
            CityPhoto(phase: DayPhase.at(hour: AppClock.hour()), focus: .trailing)
                .aspectRatio(1.2, contentMode: .fit)
                .overlay { LinearGradient(colors: [.black.opacity(0.45), .clear, .clear, Theme.ink], startPoint: .top, endPoint: .bottom) }
                .ignoresSafeArea(edges: .top)
            VStack(spacing: 0) {
                Text("LYRA").font(.system(size: 24, weight: .regular, design: .serif)).tracking(10).foregroundStyle(.white).padding(.top, 24)
                Spacer()
                Text("Your day,\nin harmony.").font(.system(size: 40, weight: .regular, design: .serif)).foregroundStyle(.white)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.bottom, 12)
                Text("Your plans, health and progress in one quiet place. Private by design, and it works offline.")
                    .font(.callout).foregroundStyle(.white.opacity(0.7)).frame(maxWidth: .infinity, alignment: .leading).padding(.bottom, 28)
                if client.isConfigured {
                    Button { go(.email) } label: { Text("Continue with email").frame(maxWidth: .infinity, minHeight: 50) }
                        .buttonStyle(.plain).foregroundStyle(Self.ink).background(.white, in: RoundedRectangle(cornerRadius: 10))
                }
                Button { go(.yours) } label: { Text("Use LYRA offline").frame(maxWidth: .infinity, minHeight: 46) }
                    .buttonStyle(.plain).foregroundStyle(.white)
                    .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(.white.opacity(client.isConfigured ? 0.5 : 0.8)))
                    .padding(.top, 10)
                HStack(spacing: 8) {
                    Button("Privacy") { legalDoc = "legal-privacy" }; Text("·"); Button("Terms") { legalDoc = "legal-terms" }
                }
                .font(.caption).foregroundStyle(.white.opacity(0.75)).buttonStyle(.plain).padding(.top, 14).padding(.bottom, 8)
            }
            .padding(.horizontal, 26)
        }
        .environment(\.colorScheme, .dark)
    }

    // MARK: Pages

    private var page: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Button { back() } label: { Image(systemName: "chevron.left").font(.title3) }.buttonStyle(.plain)
                    .accessibilityLabel("Back")
                Spacer()
                Text("LYRA").font(.system(size: 17, design: .serif)).tracking(7)
                Spacer()
                Image(systemName: "chevron.left").font(.title3).hidden()
            }
            .padding(.top, 8)
            if step.rawValue >= Step.yours.rawValue { dots.padding(.top, 14) }
            ScrollView {
                VStack(alignment: .leading, spacing: 0) { content }.padding(.top, 30)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .padding(.horizontal, 24)
        .foregroundStyle(Self.ink)
        .background(Self.ivory.ignoresSafeArea())
        .environment(\.colorScheme, .light)
    }

    private var dots: some View {
        let steps: [Step] = [.yours, .permissions, .wallet]
        return HStack(spacing: 0) {
            ForEach(Array(steps.enumerated()), id: \.offset) { i, s in
                Circle().fill(s.rawValue <= step.rawValue ? Self.forest : Self.ink.opacity(0.25)).frame(width: 7, height: 7)
                if i < steps.count - 1 { Rectangle().fill(Self.ink.opacity(0.25)).frame(width: 34, height: 1) }
            }
        }
        .frame(maxWidth: .infinity)
        .accessibilityLabel("Step \((steps.firstIndex(of: step) ?? 0) + 1) of \(steps.count)")
    }

    @ViewBuilder private var content: some View {
        switch step {
        case .welcome: EmptyView()
        case .email: emailPage
        case .code: codePage
        case .yours: yoursPage
        case .look: lookPage
        case .home: homePage
        case .permissions: permissionsPage
        case .wallet: walletPage
        }
    }

    private func title(_ t: String, _ sub: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(t).font(.system(size: 36, weight: .regular, design: .serif)).accessibilityAddTraits(.isHeader)
            if let sub { Text(sub).font(.callout).foregroundStyle(Self.ink.opacity(0.7)) }
        }
        .padding(.bottom, 26)
    }

    private func field(_ label: String, _ text: Binding<String>, secure: Bool = false, prompt: String = "") -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(label).font(.subheadline)
            Group {
                if secure { SecureField(prompt, text: text) } else { TextField(prompt, text: text) }
            }
            .padding(.horizontal, 14).frame(height: 48)
            .background(.white.opacity(0.55), in: RoundedRectangle(cornerRadius: 9))
            .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(Self.ink.opacity(0.2)))
        }
        .padding(.bottom, 18)
    }

    private func primary(_ label: String, enabled: Bool = true, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Text(label).font(.body.weight(.medium)).frame(maxWidth: .infinity, minHeight: 50) }
            .buttonStyle(.plain).foregroundStyle(.white)
            .background(Self.forest.opacity(enabled ? 1 : 0.4), in: RoundedRectangle(cornerRadius: 10))
            .disabled(!enabled).padding(.top, 8)
    }

    private func link(_ label: String, _ action: @escaping () -> Void) -> some View {
        Button(label, action: action).font(.subheadline).underline().buttonStyle(.plain).frame(maxWidth: .infinity).padding(.top, 18)
    }

    // MARK: Account

    private var emailPage: some View {
        VStack(alignment: .leading, spacing: 0) {
            title("Welcome.", "Sign in or create your account with your email address.")
            field("Email address", $email)
                .textContentType(.emailAddress).autocorrectionDisabled()
                #if os(iOS)
                .keyboardType(.emailAddress).textInputAutocapitalization(.never)
                #endif
            if usePassword { field("Password", $password, secure: true).textContentType(.password) }
            primary("Continue", enabled: AccountClient.looksLikeEmail(email)) {
                run {
                    if usePassword { handle(try await client.login(email: email, password: password)) }
                    else {
                        email = AccountClient.clean(email)
                        try await client.emailStart(email: email); code = ""; resendAt = .now + 30; go(.code)
                    }
                }
            }
            link(usePassword ? "Email me a code instead" : "Use a password instead") { usePassword.toggle() }
            if usePassword { link("Forgot password?") { resetting = true } }
            Text("New to LYRA? The code creates your account. Only your email, name, settings and signed-in devices are kept on LYRA's server.")
                .font(.footnote).foregroundStyle(Self.ink.opacity(0.6)).padding(.top, 26)
        }
    }

    private var codePage: some View {
        VStack(alignment: .leading, spacing: 0) {
            if mfaToken != nil {
                title("Two-factor code.", "Enter the code from your authenticator app, or a recovery code.")
                field("Code", $code).textContentType(.oneTimeCode)
                primary("Continue", enabled: code.count >= 6) {
                    run { try await client.secondFactor(token: mfaToken!, code: code); mfaToken = nil; signedIn() }
                }
            } else {
                title("Check your email.", "Enter the six-digit code we sent to \(email).")
                ZStack {
                    TextField("", text: $code).textContentType(.oneTimeCode).focused($focus).opacity(0.02)
                        #if os(iOS)
                        .keyboardType(.numberPad)
                        #endif
                        .onChange(of: code) { _, v in code = String(v.filter(\.isNumber).prefix(6)) }
                    HStack(spacing: 10) {
                        ForEach(0..<6, id: \.self) { i in
                            let chars = Array(code)
                            Text(i < chars.count ? String(chars[i]) : "").font(.title2.monospacedDigit())
                                .frame(maxWidth: .infinity, minHeight: 52)
                                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Self.ink.opacity(i == chars.count && focus ? 0.8 : 0.22)))
                        }
                    }
                    .allowsHitTesting(false)
                }
                .onTapGesture { focus = true }
                .onAppear { focus = true }
                .accessibilityLabel("Six-digit code")
                .padding(.bottom, 26)
                primary("Verify email", enabled: code.count == 6) {
                    run { handle(try await client.emailVerify(email: email, code: code)) }
                }
                TimelineView(.periodic(from: .now, by: 1)) { ctx in
                    let wait = Int(resendAt.timeIntervalSince(ctx.date).rounded(.up))
                    if wait > 0 {
                        Text("Resend code in \(wait) s").font(.subheadline).foregroundStyle(Self.ink.opacity(0.45))
                            .padding(.top, 14).monospacedDigit()
                    } else {
                        link("Resend code") {
                            run { try await client.emailStart(email: email); code = ""; resendAt = .now + 30; message = "A new code is on its way. Only the newest code works." }
                        }
                    }
                }
                Text("No email after a minute? Check Junk or Spam, and Promotions in Gmail. Work and school addresses can take a few minutes.")
                    .font(.footnote).foregroundStyle(Self.ink.opacity(0.55)).padding(.top, 14)
                link("Change email") { go(.email) }
            }
        }
    }

    private func handle(_ r: AccountClient.SignIn) {
        password = ""
        if case .needsCode(let t) = r { mfaToken = t; code = ""; go(.code) } else { signedIn() }
    }

    private func signedIn() {
        // A returning account brings its name; a new one starts with what's on the device.
        let name = client.profile?.displayName ?? ""
        if firstName.isEmpty { firstName = name.isEmpty ? settings.preferredName : name }
        go(.yours)
    }

    // MARK: Personalisation

    private var yoursPage: some View {
        VStack(alignment: .leading, spacing: 0) {
            title("Make it yours.", "A few quick details to personalise LYRA for you.")
            field("First name", $firstName).textContentType(.givenName)
            field("Preferred name (optional)", $preferredName, prompt: "What LYRA calls you").textContentType(.nickname)
            HStack(alignment: .top, spacing: 14) {
                Image(systemName: "faceid").font(.title2).frame(width: 46, height: 46)
                    .background(Self.ink.opacity(0.06), in: RoundedRectangle(cornerRadius: 10))
                VStack(alignment: .leading, spacing: 3) {
                    Text("Use \(DeviceAuth.biometryName)").font(.body.weight(.medium))
                    Text("Lock LYRA when you've been away, and unlock it with \(DeviceAuth.biometryName).").font(.footnote).foregroundStyle(Self.ink.opacity(0.65))
                }
                Spacer()
                Toggle("", isOn: $faceID).labelsHidden().tint(Self.forest)
            }
            .padding(.vertical, 12)
            primary("Continue") {
                let chosen = UserName.normalized(preferredName.isEmpty ? firstName : preferredName)
                if !chosen.isEmpty { settings.preferredName = chosen }        // device copy; sent to the account if signed in
                settings.nameAsked = true
                Task { if faceID != AppLock.shared.enabled { await AppLock.shared.set(faceID) } }
                go(.permissions)
            }
        }
        .onAppear { faceID = AppLock.shared.enabled; if firstName.isEmpty { firstName = settings.preferredName } }
    }

    private var lookPage: some View {
        VStack(alignment: .leading, spacing: 0) {
            title("Make it yours.", "Choose a look and feel for LYRA. You can change it anytime.")
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 16), GridItem(.flexible())], spacing: 18) {
                ForEach(LYRALook.allCases) { l in
                    Button { look = l } label: { LookTile(look: l, name: shownName, selected: look == l) }.buttonStyle(.plain)
                        .accessibilityLabel(l.name + (look == l ? ", selected" : ""))
                }
            }
            primary("Continue") { go(.home) }.padding(.top, 18)
        }
    }

    private var homePage: some View {
        VStack(alignment: .leading, spacing: 0) {
            title("Your home.", "Choose your home background and set up your daily layout.")
            Group {
                if background == "toronto" { CityPhoto(phase: DayPhase.at(hour: AppClock.hour())) } else { Rectangle().fill(look == .editorial ? Color(red: 0.93, green: 0.90, blue: 0.86) : Color(red: 0.12, green: 0.12, blue: 0.11)) }
            }
            .frame(height: 170).frame(maxWidth: .infinity).clipShape(RoundedRectangle(cornerRadius: 12))
            Text("Background").font(.headline).padding(.top, 20).padding(.bottom, 10)
            HStack(spacing: 12) {
                ForEach([("toronto", "Toronto"), ("minimal", "Minimal")], id: \.0) { key, name in
                    Button { background = key } label: {
                        VStack(spacing: 6) {
                            Group {
                                if key == "toronto" { CityPhoto(phase: .dusk) } else { Rectangle().fill(Color(red: 0.90, green: 0.87, blue: 0.82)) }
                            }
                            .frame(height: 70).frame(maxWidth: .infinity).clipShape(RoundedRectangle(cornerRadius: 8))
                            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Self.ink, lineWidth: background == key ? 2 : 0))
                            Text(name).font(.subheadline)
                        }
                    }
                    .buttonStyle(.plain).accessibilityLabel(name + (background == key ? ", selected" : ""))
                }
            }
            VStack(spacing: 0) {
                layoutRow("sun.max", "Daily briefing", "A summary to start your day", $showBriefing)
                layoutRow("calendar", "Today's schedule", "Your meetings, tasks and commitments", $showSchedule)
                layoutRow("heart", "Health & focus", "Steps from Apple Health and your focus time", $showHealth)
            }
            .padding(.top, 14)
            primary("Save layout") { go(.permissions) }.padding(.top, 10)
        }
    }

    private func layoutRow(_ symbol: String, _ title: String, _ detail: String, _ on: Binding<Bool>) -> some View {
        HStack(spacing: 14) {
            Image(systemName: symbol).frame(width: 26)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.body.weight(.medium))
                Text(detail).font(.caption).foregroundStyle(Self.ink.opacity(0.65))
            }
            Spacer()
            Toggle("", isOn: on).labelsHidden().tint(Self.forest)
        }
        .padding(.vertical, 12)
        .overlay(alignment: .bottom) { Rectangle().fill(Self.ink.opacity(0.12)).frame(height: 0.5) }
    }

    private var permissionsPage: some View {
        VStack(alignment: .leading, spacing: 0) {
            title("Permissions.", "Allow only what you want LYRA to use. Each one can be changed later in Settings.")
            PermissionsView(talk: talk, call: call).frame(height: 430).scrollContentBackground(.hidden)
            HStack(spacing: 14) {
                Image(systemName: "waveform").frame(width: 26)
                VStack(alignment: .leading, spacing: 2) {
                    Text("English speech model").font(.body.weight(.medium))
                    Text(speechModel ?? "Apple's on-device model, so LYRA hears you without a connection. Free, once.")
                        .font(.caption).foregroundStyle(Self.ink.opacity(0.65))
                }
                Spacer()
                if speechModel == nil {
                    Button("Download") {
                        speechModel = "Downloading…"
                        Task {
                            do { try await SpeechModel.install(); speechModel = await SpeechModel.isInstalled() ? "Installed" : "Not ready yet: try again later" }
                            catch { speechModel = "Couldn't download: check your connection" }
                        }
                    }
                    .buttonStyle(.bordered).tint(Self.ink)
                }
            }
            .padding(.vertical, 10)
            .task { if await SpeechModel.isInstalled() { speechModel = "Installed" } }
            primary("Continue") { go(.wallet) }
        }
    }

    private var walletPage: some View {
        VStack(alignment: .leading, spacing: 0) {
            title("Your wallet.", "Keep membership, loyalty, student and card profiles in your cardholder. Encrypted on this iPhone only.")
            CardholderView(selected: .constant(nil), onEdit: { _ in }).frame(height: 300).allowsHitTesting(false)
            primary("Add your first card") { addingCard = true }
            link("Finish") { finish() }
                .font(.body.weight(.medium))
        }
    }

    // MARK: Flow

    private var shownName: String {
        let n = UserName.normalized(preferredName.isEmpty ? firstName : preferredName)
        return n.isEmpty ? settings.displayName : n
    }

    private func go(_ s: Step) { focus = false; step = s }

    private func back() {
        switch step {
        case .email: go(.welcome)
        case .code: mfaToken = nil; go(.email)
        case .yours: go(client.profile == nil ? .welcome : .yours)
        default: go(Step(rawValue: step.rawValue - 1) ?? .welcome)
        }
    }

    private func finish() {
        let d = UserDefaults.standard
        d.set(background, forKey: "home.background")
        d.set(showBriefing, forKey: "home.briefing"); d.set(showSchedule, forKey: "home.schedule"); d.set(showHealth, forKey: "home.health")
        let prefs: [String: Any] = ["look": look.rawValue, "home_background": background, "home_briefing": showBriefing,
                                    "home_schedule": showSchedule, "home_health": showHealth]
        if client.profile != nil { Task { try? await client.updatePreferences(prefs) } }
        settings.completeOnboarding(name: settings.preferredName)
        d.set(look.rawValue, forKey: LYRALook.key)                       // last: the new look redraws the app
    }

    private func run(_ work: @escaping () async throws -> Void) {
        busy = true
        Task {
            do { try await work() } catch { message = error.localizedDescription }
            busy = false
        }
    }
}

private struct LegalID: Identifiable { let id: String }

/// A small drawing of Home in each look, as in the reference's tiles: header, greeting, a photo band, a briefing row.
private struct LookTile: View {
    let look: LYRALook
    let name: String
    let selected: Bool
    var body: some View {
        let dark = look != .editorial
        let g = look.dark(.background), c = look.dark(.card)
        let ground = dark ? Color(red: g.0, green: g.1, blue: g.2) : Color(red: 0.969, green: 0.945, blue: 0.910)
        let raised = dark ? Color(red: c.0, green: c.1, blue: c.2) : Color(red: 0.93, green: 0.90, blue: 0.86)
        let text: Color = dark ? .white : Color(red: 0.165, green: 0.149, blue: 0.137)
        VStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 6) {
                Text("LYRA").font(.system(size: 8, design: .serif)).tracking(3).frame(maxWidth: .infinity)
                Text(name.isEmpty ? "Good morning" : "Good morning,\n\(name)").font(.system(size: 12, design: .serif)).lineLimit(2)
                CityPhoto(phase: look == .midnight ? .night : .dusk).frame(height: 46).clipShape(RoundedRectangle(cornerRadius: 4))
                RoundedRectangle(cornerRadius: 3).fill(raised).frame(height: 18)
                    .overlay(alignment: .leading) { Text("Your briefing").font(.system(size: 7)).padding(.leading, 5) }
                RoundedRectangle(cornerRadius: 3).fill(raised).frame(height: 26)
            }
            .foregroundStyle(text)
            .padding(10)
            .frame(height: 190)
            .background(ground, in: RoundedRectangle(cornerRadius: 12))
            .overlay(alignment: .topTrailing) {
                if selected { Image(systemName: "checkmark.circle.fill").font(.title3).foregroundStyle(.white, Color(red: 0.55, green: 0.48, blue: 0.38)).padding(6) }
            }
            .padding(4)
            .overlay(RoundedRectangle(cornerRadius: 15).strokeBorder(Color(red: 0.55, green: 0.48, blue: 0.38), lineWidth: selected ? 1.5 : 0))
            Text(look.name).font(.system(size: 16, design: .serif))
        }
    }
}
