import Foundation

// Values read from Apple Health, reduced to plain types so every rule here is testable without HealthKit.
// The app's HealthKit adapter fills these in; LYRAKit decides what may be shown, summed or spoken.

/// A dietary sample from Apple Health (energy, protein, water ...), with what is needed to avoid counting it twice.
public struct ExternalNutritionSample: Sendable, Equatable {
    public var nutrient: Nutrient
    public var value: Double
    public var date: Date
    /// Bundle identifier of the app that wrote it.
    public var sourceBundleID: String
    /// HKMetadataKeySyncIdentifier, when the writer set one. LYRA sets "lyra.meal.<uuid>".
    public var syncIdentifier: String?

    public init(nutrient: Nutrient, value: Double, date: Date, sourceBundleID: String, syncIdentifier: String? = nil) {
        self.nutrient = nutrient; self.value = value; self.date = date
        self.sourceBundleID = sourceBundleID; self.syncIdentifier = syncIdentifier
    }
}

public enum HealthMerge {
    /// The sync identifier LYRA writes on every sample of a meal. HealthKit replaces samples with the same
    /// identifier and a higher version, so re-saving an edited meal updates it instead of adding a second copy.
    public static func syncIdentifier(for meal: UUID) -> String { "lyra.meal.\(meal.uuidString.lowercased())" }

    /// Other apps' nutrition for a day, to show next to LYRA's own log. Samples LYRA wrote itself are dropped
    /// (they are already counted from the local log), by sync identifier and by source, so a reinstall with a
    /// new bundle suffix is still caught by the identifier.
    public static func externalOnly(_ samples: [ExternalNutritionSample], ownBundleID: String) -> [ExternalNutritionSample] {
        samples.filter { s in
            if s.sourceBundleID == ownBundleID { return false }
            if let id = s.syncIdentifier, id.hasPrefix("lyra.meal.") { return false }
            return s.value.isFinite && s.value >= 0
        }
    }

    /// Totals from other apps, kept separate from LYRA's totals and labelled by source in the UI.
    public static func totals(_ samples: [ExternalNutritionSample]) -> NutrientAmounts {
        var a = NutrientAmounts()
        for s in samples { a[s.nutrient] = (a[s.nutrient] ?? 0) + s.value }
        return a
    }
}

/// A day of activity from Apple Health. Every field is optional: no permission or no data stays `nil`, and the
/// UI says "No data" rather than 0.
public struct ActivityDay: Sendable, Equatable {
    public var steps: Double?
    public var walkingDistanceMetres: Double?
    public var exerciseMinutes: Double?
    public var energy: EnergyBurned
    public var restingHeartRate: Double?
    public init(steps: Double? = nil, walkingDistanceMetres: Double? = nil, exerciseMinutes: Double? = nil,
                energy: EnergyBurned = EnergyBurned(active: nil, resting: nil), restingHeartRate: Double? = nil) {
        self.steps = steps; self.walkingDistanceMetres = walkingDistanceMetres; self.exerciseMinutes = exerciseMinutes
        self.energy = energy; self.restingHeartRate = restingHeartRate
    }
    public var isEmpty: Bool {
        steps == nil && walkingDistanceMetres == nil && exerciseMinutes == nil && energy.active == nil
            && energy.resting == nil && restingHeartRate == nil
    }
}

public struct WorkoutSummary: Sendable, Equatable, Identifiable {
    public var id: UUID
    public var activity: String       // e.g. "Running", from HKWorkoutActivityType
    public var start: Date
    public var end: Date
    public var activeEnergy: Double?
    public var distanceMetres: Double?
    public var sourceName: String
    public init(id: UUID = UUID(), activity: String, start: Date, end: Date, activeEnergy: Double?, distanceMetres: Double?, sourceName: String) {
        self.id = id; self.activity = activity; self.start = start; self.end = end
        self.activeEnergy = activeEnergy; self.distanceMetres = distanceMetres; self.sourceName = sourceName
    }
    public var minutes: Double { max(end.timeIntervalSince(start), 0) / 60 }
}

/// One asleep interval from Apple Health (any of the asleep stages; "in bed" and "awake" are not sleep).
public struct SleepInterval: Sendable, Equatable {
    public var start: Date
    public var end: Date
    public var source: String
    public init(start: Date, end: Date, source: String) { self.start = start; self.end = end; self.source = source }
}

public enum SleepSummary {
    /// Time asleep for the night that ends on `morning`'s day: intervals from 18:00 the evening before to 12:00
    /// that day. An iPhone and an Apple Watch often both record the same night, so overlapping intervals are
    /// merged (union of time), never added together.
    public static func asleep(_ intervals: [SleepInterval], morning: Date, calendar: Calendar = .current) -> TimeInterval? {
        let day = calendar.startOfDay(for: morning)
        guard let from = calendar.date(byAdding: .hour, value: -6, to: day),
              let to = calendar.date(byAdding: .hour, value: 12, to: day) else { return nil }
        let clipped = intervals.compactMap { i -> (Date, Date)? in
            let s = max(i.start, from), e = min(i.end, to)
            return e > s ? (s, e) : nil
        }.sorted { $0.0 < $1.0 }
        guard !clipped.isEmpty else { return nil }
        var total: TimeInterval = 0
        var cur = clipped[0]
        for next in clipped.dropFirst() {
            if next.0 <= cur.1 { cur.1 = max(cur.1, next.1) }
            else { total += cur.1.timeIntervalSince(cur.0); cur = next }
        }
        total += cur.1.timeIntervalSince(cur.0)
        return total
    }
}

/// What may be said about health aloud. On a telephone call nothing health-related is spoken unless the user
/// turned on "Health on calls" separately (a phone line is not a private screen).
public enum HealthDisclosure {
    public static func maySpeak(onCall: Bool, healthOnCallsAllowed: Bool) -> Bool { !onCall || healthOnCallsAllowed }
}
