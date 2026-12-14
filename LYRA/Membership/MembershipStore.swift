import Foundation
import LocalAuthentication
import LYRAKit
import Observation

/// The owner's membership, saved atomically in Application Support (protected until first unlock on iOS). Created
/// once; a damaged file is kept aside and reported, never silently replaced.
@MainActor @Observable
final class MembershipStore {
    static let shared = MembershipStore()
    private(set) var membership: Membership?
    private(set) var problem: String?
    private let url: URL

    init(directory: URL? = nil) {
        let base = directory ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        url = base.appendingPathComponent("LYRA", isDirectory: true).appendingPathComponent("membership.json")
        load()
    }

    private func load() {
        guard let data = try? Data(contentsOf: url) else { return }
        do { membership = try Membership.decode(data) }
        catch {
            let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
            try? FileManager.default.moveItem(at: url, to: url.deletingLastPathComponent().appendingPathComponent("membership-unreadable-\(stamp).json"))
            problem = "Your membership record couldn't be read. It was kept aside; create the card again to continue."
            HealthLog.shared.record("Membership", "The membership record couldn't be read. A copy was kept.")
        }
    }

    /// Creates the membership once. The first membership on a device is the owner's Founder Edition card.
    /// Returns a message for the person on failure.
    @discardableResult
    func create(name: String) -> String? {
        switch Membership.create(name: name, tier: .founder, existing: membership, now: Date(), random: { UInt64.random(in: .min ... .max) }) {
        case .failure(let p): return p.message
        case .success(let m):
            guard membership == nil else { return nil }                  // already exists: same card, no duplicate
            do { try save(m); membership = m; problem = nil; return nil }
            catch { return "The card couldn't be saved, so nothing was created. Try again." }
        }
    }

    func rename(_ name: String) -> Membership.Problem? {
        guard var m = membership else { return nil }
        switch Membership.validName(name) {
        case .failure(let p): return p
        case .success(let n):
            m.name = n; m.passRevision += 1
            do { try save(m); membership = m } catch { problem = "The new name couldn't be saved." }
            return nil
        }
    }

    /// Locking is instant and needs no check (anyone holding the phone may lock it); unlocking needs the owner.
    /// While locked, details, the membership code and Wallet preparation are unavailable. Kept across restarts.
    private(set) var locked = UserDefaults.standard.bool(forKey: "membership.locked")

    func lock() { locked = true; UserDefaults.standard.set(true, forKey: "membership.locked") }

    #if DEBUG
    func debugUnlock() { locked = false; UserDefaults.standard.set(false, forKey: "membership.locked") }   // screenshots only
    #endif

    func unlock() async -> DeviceAuth.Outcome {
        let r = await DeviceAuth.confirm("Unlock your membership card")
        if r == .allowed { locked = false; UserDefaults.standard.set(false, forKey: "membership.locked") }
        return r
    }

    func delete() {
        try? FileManager.default.removeItem(at: url)
        membership = nil
        locked = false; UserDefaults.standard.removeObject(forKey: "membership.locked")
    }

    private func save(_ m: Membership) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        #if os(iOS)
        try m.encoded().write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        #else
        try m.encoded().write(to: url, options: [.atomic])
        #endif
    }
}

/// Face ID / Touch ID (or the device passcode) for sensitive actions. LYRA never sees biometric data; the system
/// answers yes or no. With no passcode set, sensitive actions are refused rather than allowed.
enum DeviceAuth {
    enum Outcome: Equatable { case allowed, cancelled, unavailable(String) }

    static var biometryName: String {
        let c = LAContext(); _ = c.canEvaluatePolicy(.deviceOwnerAuthentication, error: nil)
        switch c.biometryType { case .faceID: return "Face ID"; case .touchID: return "Touch ID"; case .opticID: return "Optic ID"; default: return "your passcode" }
    }

    static func confirm(_ reason: String) async -> Outcome {
        let c = LAContext()
        var err: NSError?
        guard c.canEvaluatePolicy(.deviceOwnerAuthentication, error: &err) else {
            return .unavailable("Set a device passcode to protect this.")
        }
        do { return try await c.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason) ? .allowed : .cancelled }
        catch { return .cancelled }
    }
}

/// Optional app lock: when on, LYRA asks for Face ID (or the passcode) when it returns after being away for more
/// than a minute. Off by default.
@MainActor @Observable
final class AppLock {
    static let shared = AppLock()
    var enabled: Bool { didSet { UserDefaults.standard.set(enabled, forKey: "security.appLock") } }
    private(set) var locked: Bool
    private var leftAt: Date?

    init() {
        let on = UserDefaults.standard.bool(forKey: "security.appLock")
        enabled = on; locked = on
    }

    func wentAway() { if enabled { leftAt = Date() } }

    func cameBack() {
        guard enabled, let t = leftAt, Date().timeIntervalSince(t) > 60 else { return }
        locked = true
    }

    func unlock() async {
        if await DeviceAuth.confirm("Unlock LYRA") == .allowed { locked = false; leftAt = nil }
    }

    /// Turning the lock on needs the owner first, so someone holding an unlocked phone can't lock them out of
    /// nothing; turning it off needs them too.
    func set(_ on: Bool) async {
        guard on != enabled, await DeviceAuth.confirm(on ? "Turn on the LYRA lock" : "Turn off the LYRA lock") == .allowed else { return }
        enabled = on; locked = false
    }
}

extension Membership.Problem {
    var message: String {
        switch self {
        case .emptyName: "Enter the name for your card."
        case .nameTooLong: "Use 40 characters or fewer."
        case .invalidCharacters: "Use letters, spaces, hyphens and apostrophes."
        case .unsupportedVersion: "This card was made by a newer version of LYRA."
        }
    }
}
