import Foundation
import LYRAKit
import Observation

/// Productivity history on this device: focus and study sessions LYRA timed, and activity the user recorded.
/// One JSON file in Application Support (kept across app updates, excluded from nothing, never synced), written
/// atomically and protected until first unlock. Validation, pruning and every calculation live in LYRAKit.
@MainActor @Observable
final class ActivityStore {
    static let shared = ActivityStore()

    private(set) var archive = ActivityArchive()
    private(set) var lastError: String?
    private let url: URL

    init(directory: URL? = nil) {
        let base = directory ?? (try? FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                                              appropriateFor: nil, create: true))
            ?? FileManager.default.temporaryDirectory
        url = base.appendingPathComponent("LYRA", isDirectory: true).appendingPathComponent("activity.json")
        load()
    }

    var records: [ActivityRecord] { archive.records }
    /// True once anything has been measured or recorded; before that Insights shows how to start, not a 0%.
    var isTracking: Bool { !archive.records.isEmpty }

    func add(_ record: ActivityRecord) throws {
        var next = archive
        try next.add(record, now: Date())
        try save(next)
        archive = next
    }

    func remove(_ id: UUID) {
        var next = archive
        next.remove(id: id)
        if (try? save(next)) != nil { archive = next }
    }

    /// Settings → Privacy → Delete activity history.
    func deleteAll() {
        try? FileManager.default.removeItem(at: url)
        archive = ActivityArchive()
    }

    private func load() {
        guard let data = try? Data(contentsOf: url) else { return }   // first run: nothing yet
        do { archive = try ActivityArchive.decode(data) }
        catch {
            // Keep the unreadable file aside instead of overwriting it, then start fresh.
            let aside = url.deletingLastPathComponent().appendingPathComponent("activity-unreadable.json")
            try? FileManager.default.removeItem(at: aside)
            try? FileManager.default.moveItem(at: url, to: aside)
            lastError = "Your activity history couldn't be read, so LYRA started a new one. The old file was kept."
        }
    }

    private func save(_ a: ActivityArchive) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        #if os(iOS)
        try a.encoded().write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        #else
        try a.encoded().write(to: url, options: [.atomic])
        #endif
    }
}
