#if DEBUG
import Foundation

/// Debug builds only, for testing LYRA as a new user on the owner's own iPhone without deleting the app
/// (scripts/fresh-user-test.sh). Runs before any of LYRA's stores load. Touches LYRA's own container only.
///   -debugFreshUser YES   clear LYRA's settings, documents and app data: starts at the welcome screen, signed out
///   -debugRestore YES     the same, then put back a backup staged in tmp/restore (Documents, Library)
/// The wallet's encryption key stays in the Keychain, so a restored wallet opens again.
enum DebugReset {
    static func run() {
        let d = UserDefaults.standard
        let restore = d.bool(forKey: "debugRestore"), fresh = d.bool(forKey: "debugFreshUser")
        guard restore || fresh else { return }
        let fm = FileManager.default
        let docs = fm.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let lib = fm.urls(for: .libraryDirectory, in: .userDomainMask)[0]
        let support = lib.appendingPathComponent("Application Support")
        let staging = fm.temporaryDirectory.appendingPathComponent("restore")
        if restore, !fm.fileExists(atPath: staging.appendingPathComponent("Library").path) { return }   // nothing staged: change nothing

        for dir in [docs, support] {
            for item in (try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? [] { try? fm.removeItem(at: item) }
        }
        if let id = Bundle.main.bundleIdentifier { d.removePersistentDomain(forName: id) }

        if restore {
            func copyContents(_ from: URL, _ to: URL) {
                try? fm.createDirectory(at: to, withIntermediateDirectories: true)
                for item in (try? fm.contentsOfDirectory(at: from, includingPropertiesForKeys: nil)) ?? [] {
                    try? fm.copyItem(at: item, to: to.appendingPathComponent(item.lastPathComponent))
                }
            }
            copyContents(staging.appendingPathComponent("Documents"), docs)
            copyContents(staging.appendingPathComponent("Library/Application Support"), support)
            if let id = Bundle.main.bundleIdentifier,
               let prefs = NSDictionary(contentsOf: staging.appendingPathComponent("Library/Preferences/\(id).plist")) as? [String: Any] {
                d.setPersistentDomain(prefs, forName: id)
            }
            try? fm.removeItem(at: staging)
        }
        d.synchronize()
    }
}
#endif
