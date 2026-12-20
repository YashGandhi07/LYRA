import Foundation
import LYRAKit
import Observation

/// Meals, saved foods and goals on this device. One JSON file in Application Support, written atomically and
/// protected until first unlock; never synced to an account. Validation and every calculation live in LYRAKit.
/// An unreadable file is kept aside, never overwritten.
@MainActor @Observable
final class NutritionStore {
    static let shared = NutritionStore()

    private(set) var archive = NutritionArchive()
    private(set) var lastError: String?
    private let url: URL

    init(directory: URL? = nil) {
        let base = directory ?? (try? FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                                              appropriateFor: nil, create: true))
            ?? FileManager.default.temporaryDirectory
        url = base.appendingPathComponent("LYRA", isDirectory: true).appendingPathComponent("nutrition.json")
        load()
    }

    var meals: [Meal] { archive.meals }
    var goals: NutritionGoals { archive.goals }
    var hasData: Bool { !archive.meals.isEmpty }

    func upsert(_ meal: Meal) throws { try mutate { try $0.upsert(meal, now: Date()) } }
    func delete(_ id: UUID) { try? mutate { $0.remove(meal: id) } }
    func markSynced(_ id: UUID, version: Int) { try? mutate { $0.markSynced(id, version: version) } }
    func save(food: Food) throws { try mutate { try $0.save(food: food) } }
    func remove(food id: String) { try? mutate { $0.remove(food: id) } }

    func toggleFavourite(_ id: String) {
        try? mutate { a in if a.favourites.contains(id) { a.favourites.remove(id) } else { a.favourites.insert(id) } }
    }

    /// Returns false when the goal is out of range; nothing is changed then.
    @discardableResult
    func setGoals(_ g: NutritionGoals) -> Bool {
        guard let v = g.validated() else { return false }
        return (try? mutate { $0.goals = v }) != nil
    }

    func days(_ count: Int, now: Date = Date()) -> [NutritionDay] { NutritionHistory.days(archive.meals, ending: now, count: count) }
    func today(now: Date = Date()) -> NutritionDay? { days(1, now: now).first }

    /// The file a user can share from Your Data: the same JSON LYRA stores.
    func exportData() throws -> Data { try archive.encoded() }

    /// Your Data → Delete nutrition history. Apple Health copies are removed separately (and only with permission).
    func deleteAll() {
        try? FileManager.default.removeItem(at: url)
        archive = NutritionArchive()
    }

    private func mutate(_ change: (inout NutritionArchive) throws -> Void) throws {
        var next = archive
        try change(&next)
        try write(next)
        archive = next
    }

    private func load() {
        guard let data = try? Data(contentsOf: url) else { return }
        do { archive = try NutritionArchive.decode(data) }
        catch {
            let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
            let aside = url.deletingLastPathComponent().appendingPathComponent("nutrition-unreadable-\(stamp).json")
            try? FileManager.default.moveItem(at: url, to: aside)
            HealthLog.shared.record("Nutrition log", "Your nutrition log couldn't be read. LYRA kept the old file and started a new one.")
            lastError = "Your nutrition log couldn't be read, so LYRA started a new one. The old file was kept."
        }
    }

    private func write(_ a: NutritionArchive) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        #if os(iOS)
        try a.encoded().write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        #else
        try a.encoded().write(to: url, options: [.atomic])
        #endif
    }
}

extension HealthSnapshot {
    /// What the assistant may use to answer a health question in the app. Calls never use this.
    @MainActor static func current(now: Date = Date()) -> HealthSnapshot {
        let store = NutritionStore.shared, health = HealthKitService.shared
        return HealthSnapshot(today: store.today(now: now), week: store.days(7, now: now), goals: store.goals,
                              healthConnected: health.state == .connected, activity: health.today,
                              sleepLastNight: health.sleepLastNight, latestWorkout: health.workouts.first, weekSteps: health.weekSteps)
    }
}
