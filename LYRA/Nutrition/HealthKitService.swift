import Foundation
import LYRAKit
import Observation
#if canImport(HealthKit)
import HealthKit
#endif

/// Apple Health, read and written only after the user turns it on in Health & Nutrition.
/// - Reads happen when a screen opens or the user pulls to refresh. No background delivery, no observers.
/// - Sums use HealthKit statistics queries, which already merge iPhone and Apple Watch samples for the same time,
///   so steps and energy are never double-counted. Sleep intervals are merged in LYRAKit (SleepSummary).
/// - Apps can't see whether *read* access was granted (Apple hides it on purpose); missing numbers are shown as
///   "No data", with a hint to check Health → Sharing.
/// - Meals are written with a sync identifier per meal and nutrient, so an edited meal replaces its old samples.
@MainActor @Observable
final class HealthKitService {
    static let shared = HealthKitService()

    enum State: Equatable { case unavailable, off, connected, failed(String) }

    private(set) var state: State
    private(set) var today = ActivityDay()
    private(set) var sleepLastNight: TimeInterval?
    private(set) var workouts: [WorkoutSummary] = []
    private(set) var latestWeightKg: Double?
    private(set) var externalNutrition = NutrientAmounts()
    /// Steps for each of the last 7 days (oldest first), for Insights and the weekly answer; nil = no data that day.
    private(set) var weekSteps: [Double?] = []
    private(set) var lastRefresh: Date?
    private var refreshing = false

    /// Off until the user asks; remembered across launches.
    private let enabledKey = "healthkit.enabled"
    var writeMeals: Bool {
        get { UserDefaults.standard.object(forKey: "healthkit.writeMeals") as? Bool ?? false }
        set { UserDefaults.standard.set(newValue, forKey: "healthkit.writeMeals") }
    }

    #if canImport(HealthKit)
    private let store = HKHealthStore()
    #endif

    init() {
        #if canImport(HealthKit)
        if !HKHealthStore.isHealthDataAvailable() { state = .unavailable }
        else { state = UserDefaults.standard.bool(forKey: "healthkit.enabled") ? .connected : .off }
        #else
        state = .unavailable
        #endif
    }

    var statusText: String {
        switch state {
        case .unavailable: "Not available on this device"
        case .off: "Off"
        case .connected: "On"
        case .failed(let m): m
        }
    }

    #if canImport(HealthKit)
    // Only what the Health & Nutrition screens show. Nothing clinical (no ECG, records, medications ...).
    private var readTypes: Set<HKObjectType> {
        var s: Set<HKObjectType> = [HKObjectType.workoutType(), HKCategoryType(.sleepAnalysis)]
        for id in [HKQuantityTypeIdentifier.activeEnergyBurned, .basalEnergyBurned, .stepCount, .distanceWalkingRunning,
                   .appleExerciseTime, .restingHeartRate, .bodyMass] + Self.dietary.map(\.1) {
            s.insert(HKQuantityType(id))
        }
        return s
    }
    private var writeTypes: Set<HKSampleType> { Set(Self.dietary.map { HKQuantityType($0.1) } as [HKSampleType]).union([HKObjectType.workoutType()]) }

    static let dietary: [(Nutrient, HKQuantityTypeIdentifier, HKUnit)] = [
        (.energy, .dietaryEnergyConsumed, .kilocalorie()), (.protein, .dietaryProtein, .gram()),
        (.carbohydrate, .dietaryCarbohydrates, .gram()), (.fat, .dietaryFatTotal, .gram()), (.sugar, .dietarySugar, .gram()),
        (.fibre, .dietaryFiber, .gram()), (.sodium, .dietarySodium, .gramUnit(with: .milli)), (.water, .dietaryWater, .literUnit(with: .milli)),
    ]
    #endif

    func turnOn() async {
        #if canImport(HealthKit)
        guard HKHealthStore.isHealthDataAvailable() else { state = .unavailable; return }
        do {
            try await store.requestAuthorization(toShare: writeTypes, read: readTypes)
            UserDefaults.standard.set(true, forKey: enabledKey)
            state = .connected
            await refresh()
        } catch {
            // Most often: this build isn't signed with the HealthKit capability.
            state = .failed("Apple Health couldn't be connected")
            HealthLog.shared.record("Apple Health", "Apple Health couldn't be connected. This build may not include the HealthKit capability.")
        }
        #endif
    }

    /// Saves a strength workout logged in LYRA to Apple Health (when connected). Returns false if it wasn't saved.
    func saveStrengthWorkout(start: Date, end: Date) async -> Bool {
        #if canImport(HealthKit)
        guard state == .connected, store.authorizationStatus(for: HKObjectType.workoutType()) == .sharingAuthorized else { return false }
        let config = HKWorkoutConfiguration(); config.activityType = .traditionalStrengthTraining
        let builder = HKWorkoutBuilder(healthStore: store, configuration: config, device: .local())
        do {
            try await builder.beginCollection(at: start)
            try await builder.endCollection(at: end)
            _ = try await builder.finishWorkout()
            await refresh()
            return true
        } catch { return false }
        #else
        return false
        #endif
    }

    /// Stops reading and writing. Data already in Apple Health stays there (remove it in the Health app).
    func turnOff() {
        UserDefaults.standard.set(false, forKey: enabledKey)
        if state != .unavailable { state = .off }
        today = ActivityDay(); weekSteps = []; sleepLastNight = nil; workouts = []; latestWeightKg = nil; externalNutrition = NutrientAmounts()
    }

    /// For the assistant: reads again only if the last read is over 5 minutes old (one question = at most one read).
    func refreshIfStale(now: Date = Date()) async {
        guard state == .connected else { return }
        if let r = lastRefresh, now.timeIntervalSince(r) < 300, Calendar.current.isDate(r, inSameDayAs: now) { return }
        await refresh(now: now)
    }

    func refresh(now: Date = Date()) async {
        #if canImport(HealthKit)
        guard state == .connected, !refreshing else { return }
        refreshing = true
        defer { refreshing = false }
        let cal = Calendar.current
        let start = cal.startOfDay(for: now)
        async let steps = sum(.stepCount, .count(), start, now)
        async let distance = sum(.distanceWalkingRunning, .meter(), start, now)
        async let exercise = sum(.appleExerciseTime, .minute(), start, now)
        async let active = sum(.activeEnergyBurned, .kilocalorie(), start, now)
        async let resting = sum(.basalEnergyBurned, .kilocalorie(), start, now)
        async let heart = average(.restingHeartRate, HKUnit.count().unitDivided(by: .minute()), start, now)
        today = await ActivityDay(steps: steps, walkingDistanceMetres: distance, exerciseMinutes: exercise,
                                  energy: EnergyBurned(active: active, resting: resting), restingHeartRate: heart)
        sleepLastNight = await sleep(morning: now)
        workouts = await recentWorkouts(since: cal.date(byAdding: .day, value: -7, to: start) ?? start)
        latestWeightKg = await latest(.bodyMass, .gramUnit(with: .kilo))
        externalNutrition = await otherAppsNutrition(start, now)
        var week: [Double?] = []
        for i in stride(from: 6, through: 0, by: -1) {
            guard let d = cal.date(byAdding: .day, value: -i, to: start), let e = cal.date(byAdding: .day, value: 1, to: d) else { continue }
            week.append(await sum(.stepCount, .count(), d, min(e, now)))
        }
        weekSteps = week
        lastRefresh = now
        #endif
    }

    #if canImport(HealthKit)
    private func sum(_ id: HKQuantityTypeIdentifier, _ unit: HKUnit, _ from: Date, _ to: Date) async -> Double? {
        let p = HKQuery.predicateForSamples(withStart: from, end: to)
        let q = HKStatisticsQueryDescriptor(predicate: .quantitySample(type: HKQuantityType(id), predicate: p), options: .cumulativeSum)
        return try? await q.result(for: store)?.sumQuantity()?.doubleValue(for: unit)
    }

    private func average(_ id: HKQuantityTypeIdentifier, _ unit: HKUnit, _ from: Date, _ to: Date) async -> Double? {
        let p = HKQuery.predicateForSamples(withStart: from, end: to)
        let q = HKStatisticsQueryDescriptor(predicate: .quantitySample(type: HKQuantityType(id), predicate: p), options: .discreteAverage)
        return try? await q.result(for: store)?.averageQuantity()?.doubleValue(for: unit)
    }

    private func latest(_ id: HKQuantityTypeIdentifier, _ unit: HKUnit) async -> Double? {
        let q = HKSampleQueryDescriptor(predicates: [.quantitySample(type: HKQuantityType(id))],
                                        sortDescriptors: [SortDescriptor(\.endDate, order: .reverse)], limit: 1)
        return try? await q.result(for: store).first?.quantity.doubleValue(for: unit)
    }

    private func sleep(morning: Date) async -> TimeInterval? {
        let day = Calendar.current.startOfDay(for: morning)
        let p = HKQuery.predicateForSamples(withStart: day.addingTimeInterval(-6 * 3600), end: day.addingTimeInterval(12 * 3600))
        let q = HKSampleQueryDescriptor(predicates: [.categorySample(type: HKCategoryType(.sleepAnalysis), predicate: p)], sortDescriptors: [])
        guard let samples = try? await q.result(for: store) else { return nil }
        let asleep = samples.filter { HKCategoryValueSleepAnalysis.allAsleepValues.map(\.rawValue).contains($0.value) }
            .map { SleepInterval(start: $0.startDate, end: $0.endDate, source: $0.sourceRevision.source.name) }
        return SleepSummary.asleep(asleep, morning: morning)
    }

    private func recentWorkouts(since: Date) async -> [WorkoutSummary] {
        let p = HKQuery.predicateForSamples(withStart: since, end: nil)
        let q = HKSampleQueryDescriptor(predicates: [.workout(p)], sortDescriptors: [SortDescriptor(\.startDate, order: .reverse)], limit: 20)
        guard let ws = try? await q.result(for: store) else { return [] }
        return ws.map { w in
            WorkoutSummary(id: w.uuid, activity: w.workoutActivityType.label, start: w.startDate, end: w.endDate,
                           activeEnergy: w.statistics(for: HKQuantityType(.activeEnergyBurned))?.sumQuantity()?.doubleValue(for: .kilocalorie()),
                           distanceMetres: w.totalDistance?.doubleValue(for: .meter()), sourceName: w.sourceRevision.source.name)
        }
    }

    /// Other apps' food logs for today, with LYRA's own samples removed (HealthMerge), so nothing is counted twice.
    private func otherAppsNutrition(_ from: Date, _ to: Date) async -> NutrientAmounts {
        let p = HKQuery.predicateForSamples(withStart: from, end: to)
        let own = Bundle.main.bundleIdentifier ?? ""
        var samples: [ExternalNutritionSample] = []
        for (n, id, unit) in Self.dietary {
            let q = HKSampleQueryDescriptor(predicates: [.quantitySample(type: HKQuantityType(id), predicate: p)], sortDescriptors: [], limit: 2000)
            guard let r = try? await q.result(for: store) else { continue }
            samples += r.map { s in
                ExternalNutritionSample(nutrient: n, value: s.quantity.doubleValue(for: unit), date: s.startDate,
                                        sourceBundleID: s.sourceRevision.source.bundleIdentifier,
                                        syncIdentifier: s.metadata?[HKMetadataKeySyncIdentifier] as? String)
            }
        }
        return HealthMerge.totals(HealthMerge.externalOnly(samples, ownBundleID: own))
    }
    #endif

    /// Writes one meal to Apple Health (only when the user turned on "Save meals to Apple Health").
    /// Returns the sync version written, or nil when nothing was written.
    func write(_ meal: Meal) async -> Int? {
        #if canImport(HealthKit)
        guard state == .connected, writeMeals else { return nil }
        let version = (meal.healthKitSyncVersion ?? 0) + 1
        let base = HealthMerge.syncIdentifier(for: meal.id)
        var amounts = meal.totals.amounts
        if let w = meal.waterMillilitres, w > 0 { amounts[.water] = (amounts[.water] ?? 0) + w }
        var samples: [HKQuantitySample] = []
        for (n, id, unit) in Self.dietary {
            guard let v = amounts[n], v > 0, store.authorizationStatus(for: HKQuantityType(id)) == .sharingAuthorized else { continue }
            samples.append(HKQuantitySample(type: HKQuantityType(id), quantity: HKQuantity(unit: unit, doubleValue: v),
                                            start: meal.eatenAt, end: meal.eatenAt,
                                            metadata: [HKMetadataKeySyncIdentifier: "\(base).\(n.rawValue)", HKMetadataKeySyncVersion: version,
                                                       HKMetadataKeyFoodType: meal.type.label]))
        }
        guard !samples.isEmpty else { return nil }
        do { try await store.save(samples); return version }
        catch { HealthLog.shared.record("Apple Health", "A meal couldn't be saved to Apple Health. It is still in LYRA."); return nil }
        #else
        return nil
        #endif
    }

    /// Removes the samples LYRA wrote for a deleted meal (other apps' data is never touched).
    func deleteWritten(_ mealID: UUID) async {
        #if canImport(HealthKit)
        guard state == .connected else { return }
        let base = HealthMerge.syncIdentifier(for: mealID)
        for (n, id, _) in Self.dietary {
            let p = HKQuery.predicateForObjects(withMetadataKey: HKMetadataKeySyncIdentifier, allowedValues: ["\(base).\(n.rawValue)"])
            _ = try? await store.deleteObjects(of: HKQuantityType(id), predicate: p)
        }
        #endif
    }
}

#if canImport(HealthKit)
extension HKWorkoutActivityType {
    var label: String {
        switch self {
        case .running: "Running"
        case .walking: "Walking"
        case .cycling: "Cycling"
        case .swimming: "Swimming"
        case .hiking: "Hiking"
        case .yoga: "Yoga"
        case .traditionalStrengthTraining, .functionalStrengthTraining: "Strength training"
        case .highIntensityIntervalTraining: "HIIT"
        case .dance: "Dance"
        case .elliptical: "Elliptical"
        case .rowing: "Rowing"
        case .cricket: "Cricket"
        case .badminton: "Badminton"
        case .soccer: "Soccer"
        case .basketball: "Basketball"
        default: "Workout"
        }
    }
}
#endif
