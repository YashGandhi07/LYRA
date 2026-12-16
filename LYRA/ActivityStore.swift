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
    /// Debug screenshots only: a synthetic history held in memory, never saved, labelled "Sample data" in Insights.
    private(set) var isSample = false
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
        guard !isSample else { return }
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

    #if DEBUG
    /// `-debugInsights YES` (Simulator screenshots): 30 days of synthetic focus, study and deep-work sessions,
    /// in memory only. Nothing is written, and a real history on disk is untouched.
    func loadScreenshotSamples(now: Date = Date(), calendar: Calendar = .current) {
        var a = ActivityArchive()
        let today = calendar.startOfDay(for: now)
        for day in 0..<30 {
            guard let d = calendar.date(byAdding: .day, value: -day, to: today) else { continue }
            let weekday = calendar.component(.weekday, from: d), weekend = weekday == 1 || weekday == 7
            let plan: [(ActivityKind, Evidence, String, Int, Int)] = weekend
                ? [(.study, .recorded, "Reading", 11, 40 + (day * 7) % 30)]
                : [(.focus, .measured, "Focus", 9, 25 + (day * 13) % 50),
                   (.study, .measured, "Study session", 14, 30 + (day * 11) % 45),
                   (.deepWork, .recorded, "Project work", 16, day % 3 == 0 ? 60 : 0)]
            for (kind, evidence, title, hour, minutes) in plan where minutes > 0 {
                guard let start = calendar.date(bySettingHour: hour, minute: 0, second: 0, of: d) else { continue }
                let end = start.addingTimeInterval(Double(minutes) * 60)
                guard end <= now else { continue }
                try? a.add(ActivityRecord(kind: kind, evidence: evidence, title: title, start: start, end: end), now: now)
            }
        }
        archive = a
        isSample = true
    }
    #endif

    private func load() {
        guard let data = try? Data(contentsOf: url) else { return }   // first run: nothing yet
        do { archive = try ActivityArchive.decode(data) }
        catch {
            // Keep the unreadable file aside instead of overwriting it, then start fresh.
            // Timestamped, so a second failure never overwrites the first kept copy.
            let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
            let aside = url.deletingLastPathComponent().appendingPathComponent("activity-unreadable-\(stamp).json")
            try? FileManager.default.moveItem(at: url, to: aside)
            HealthLog.shared.record("Activity history", "Your activity history couldn't be read. LYRA kept the old file and started a new one.")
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
