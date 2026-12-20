import Foundation
import Security

/// Talks to the LYRA account server (backend/). Holds the refresh token in the Keychain (this device only) and the
/// short-lived access token in memory. Sends only what an account needs: email, password or code, display name,
/// preferences and a device name. Nothing from the wallet, health, messages or the assistant ever goes through here.
@MainActor @Observable
final class AccountClient {
    static let shared = AccountClient()

    struct Profile: Decodable, Equatable {
        let id: String; let email: String?; let emailVerified: Bool; let displayName: String
        let hasPassword: Bool; let appleLinked: Bool; let mfaEnabled: Bool
    }
    struct Device: Decodable, Identifiable, Equatable {
        let id: String; let deviceName: String; let platform: String; let lastSeenAt: String; let current: Bool
    }
    enum SignIn { case signedIn, needsCode(mfaToken: String) }
    struct Failure: LocalizedError { let message: String; var errorDescription: String? { message } }

    private(set) var profile: Profile?
    private var access: String?
    private static let keychainAccount = "refresh-token-v1"
    private static let keychainService = "app.lyra.account"

    /// The server address. Empty in Release until a server is deployed; DEBUG builds can point at a development server.
    var serverURL: String {
        get { UserDefaults.standard.string(forKey: "account.server") ?? "" }
        set { UserDefaults.standard.set(newValue.trimmingCharacters(in: .whitespaces), forKey: "account.server") }
    }
    var isConfigured: Bool { URL(string: serverURL)?.host != nil }
    var hasSession: Bool { Self.readRefresh() != nil }

    // MARK: Sign-in flows

    func register(email: String, password: String, name: String) async throws {
        _ = try await send("POST", "/v1/auth/register", ["email": email, "password": password, "display_name": name], auth: false)
    }
    func requestCode(email: String, purpose: String) async throws {
        _ = try await send("POST", "/v1/auth/code", ["email": email, "purpose": purpose], auth: false)
    }
    func verifyEmail(email: String, code: String) async throws -> SignIn {
        try await signIn(send("POST", "/v1/auth/verify-email", ["email": email, "code": code, "device": device], auth: false))
    }
    func login(email: String, password: String) async throws -> SignIn {
        try await signIn(send("POST", "/v1/auth/login", ["email": email, "password": password, "device": device], auth: false))
    }
    func login(email: String, code: String) async throws -> SignIn {
        try await signIn(send("POST", "/v1/auth/login/code", ["email": email, "code": code, "device": device], auth: false))
    }
    func secondFactor(token: String, code: String) async throws {
        _ = try await signIn(send("POST", "/v1/auth/mfa", ["mfa_token": token, "code": code], auth: false))
    }
    func resetPassword(email: String, code: String, newPassword: String) async throws {
        _ = try await send("POST", "/v1/auth/reset-password", ["email": email, "code": code, "new_password": newPassword], auth: false)
    }

    // MARK: Account

    func loadProfile() async throws { profile = try decode(Profile.self, await send("GET", "/v1/me")) }
    func devices() async throws -> [Device] { try decode([Device].self, await send("GET", "/v1/me/sessions")) }
    func revoke(_ id: String) async throws { _ = try await send("DELETE", "/v1/me/sessions/\(id)") }
    func signOut() async {
        _ = try? await send("POST", "/v1/auth/logout")
        clear()
    }
    func deleteAccount(password: String?) async throws {
        var body: [String: Any] = ["confirm": "DELETE"]
        if let password { body["password"] = password }
        _ = try await send("DELETE", "/v1/me", body)
        clear()
    }

    // MARK: Plumbing

    private var device: [String: String] {
        #if os(iOS)
        ["name": "iPhone", "platform": "ios"]
        #else
        ["name": "Mac", "platform": "macos"]
        #endif
    }

    private func signIn(_ data: Data) async throws -> SignIn {
        let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        if obj["mfa_required"] as? Bool == true, let t = obj["mfa_token"] as? String { return .needsCode(mfaToken: t) }
        guard let a = obj["access_token"] as? String, let r = obj["refresh_token"] as? String else { throw Failure(message: "The server's answer wasn't understood.") }
        access = a
        guard Self.writeRefresh(r) else { throw Failure(message: "This device couldn't store your sign-in securely.") }
        try await loadProfile()
        return .signedIn
    }

    private func clear() {
        access = nil; profile = nil
        Self.deleteRefresh()
    }

    private func decode<T: Decodable>(_ t: T.Type, _ data: Data) throws -> T {
        let d = JSONDecoder(); d.keyDecodingStrategy = .convertFromSnakeCase
        return try d.decode(t, from: data)
    }

    private func send(_ method: String, _ path: String, _ body: [String: Any]? = nil, auth: Bool = true, retried: Bool = false) async throws -> Data {
        guard let base = URL(string: serverURL), base.host != nil, let url = URL(string: path, relativeTo: base) else {
            throw Failure(message: "No account server is set up yet.")
        }
        if auth, access == nil, !retried { try await refresh() }
        var req = URLRequest(url: url, timeoutInterval: 20)
        req.httpMethod = method
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if auth, let access { req.setValue("Bearer \(access)", forHTTPHeaderField: "Authorization") }
        if let body { req.httpBody = try JSONSerialization.data(withJSONObject: body) }
        let (data, response) = try await URLSession.shared.data(for: req)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if status == 401, auth, !retried {                 // access token expired: refresh once and retry
            access = nil
            try await refresh()
            return try await send(method, path, body, auth: auth, retried: true)
        }
        guard (200..<300).contains(status) else {
            let detail = ((try? JSONSerialization.jsonObject(with: data)) as? [String: Any])?["detail"]
            throw Failure(message: (detail as? String) ?? "The account server answered with an error (\(status)).")
        }
        return data
    }

    private func refresh() async throws {
        guard let token = Self.readRefresh() else { throw Failure(message: "Please sign in.") }
        guard let base = URL(string: serverURL), let url = URL(string: "/v1/auth/refresh", relativeTo: base) else { return }
        var req = URLRequest(url: url, timeoutInterval: 20)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: ["refresh_token": token])
        let (data, response) = try await URLSession.shared.data(for: req)
        let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        guard (response as? HTTPURLResponse)?.statusCode == 200, let a = obj?["access_token"] as? String, let r = obj?["refresh_token"] as? String else {
            clear()                                       // revoked or expired: sign in again
            throw Failure(message: "Your session has ended. Please sign in again.")
        }
        access = a
        _ = Self.writeRefresh(r)
    }

    // MARK: Keychain

    private static func query() -> [String: Any] {
        var q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: keychainService,
                                kSecAttrAccount as String: keychainAccount]
        #if os(macOS)
        q[kSecUseDataProtectionKeychain as String] = true
        #endif
        return q
    }
    private static func readRefresh() -> String? {
        var q = query(); q[kSecReturnData as String] = true; q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return nil }
        return String(data: d, encoding: .utf8)
    }
    private static func writeRefresh(_ token: String) -> Bool {
        SecItemDelete(query() as CFDictionary)
        var q = query()
        q[kSecValueData as String] = Data(token.utf8)
        q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        return SecItemAdd(q as CFDictionary, nil) == errSecSuccess
    }
    private static func deleteRefresh() { SecItemDelete(query() as CFDictionary) }
}
