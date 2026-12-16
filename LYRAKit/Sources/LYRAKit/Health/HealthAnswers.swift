import Foundation

// Health and nutrition questions are answered from the user's own log and Apple Health, by code, never by the
// model: the numbers can't be invented, and health data never enters the model's context.
// Medical questions ("is this healthy", "should I eat less") are not matched here and keep the usual path,
// where the model is instructed not to give medical advice.

public enum HealthQuestion: Equatable, Sendable {
    case eatenToday                 // "how many calories have I eaten today"
    case nutrientToday(Nutrient)    // "how much protein have I had"
    case nutritionWeek              // "show my nutrition for this week"
    case steps                      // "how many steps did I walk today"
    case workout                    // "summarize my workout"
    case sleep                      // "how much sleep did I get"
    case trends                     // "show my weekly health and activity trends"
    case logMeal(String)            // "log my lunch: two rotis and dal" → opens logging, never saves by itself

    static let advice: Set<String> = ["better", "should", "healthy", "healthier", "improve", "tips", "why", "recommend", "good", "bad", "best", "lose", "gain"]
    static let changes: Set<String> = ["delete", "remove", "send", "share", "email", "text", "call", "post", "upload", "export", "remind", "reminder", "reminders"]
    static let nutrientWords: [(Nutrient, Set<String>)] = [
        (.protein, ["protein"]), (.carbohydrate, ["carbs", "carb", "carbohydrate", "carbohydrates"]), (.fat, ["fat", "fats"]),
        (.sugar, ["sugar", "sugars"]), (.fibre, ["fibre", "fiber"]), (.sodium, ["sodium", "salt"]), (.water, ["water", "hydration"]),
    ]

    public static func classify(_ raw: String) -> HealthQuestion? {
        let text = raw.lowercased()
        let words = text.split { !$0.isLetter }.map(String.init)
        guard !words.isEmpty, words.count <= 24 else { return nil }
        let set = Set(words)
        guard set.isDisjoint(with: changes) else { return nil }

        if set.contains("log") || (set.contains("add") && !set.isDisjoint(with: ["meal", "lunch", "dinner", "breakfast", "snack", "ate", "food"])) {
            guard !set.isDisjoint(with: ["meal", "lunch", "dinner", "breakfast", "snack", "food", "ate", "drink", "had"]) else { return nil }
            // Everything after a colon or "ate/had" is the meal description, handed to the logging screen.
            var rest = raw
            if let c = raw.firstIndex(of: ":") { rest = String(raw[raw.index(after: c)...]) }
            return .logMeal(String(rest.trimmingCharacters(in: .whitespaces).prefix(MealText.maxLength)))
        }
        // General knowledge ("calories in an apple") and advice ("how do I sleep better") are not about the user's
        // own records: they keep the usual path. Answering them from the log would be a wrong answer.
        if !set.isDisjoint(with: advice) { return nil }
        // "in lentils", "per 100 g", "in an apple": about a food, not the user's log ("in my lunch", "in the last week" are).
        if let r = text.range(of: #"\b(in|per)\s+([a-z0-9]+)"#, options: .regularExpression) {
            let next = text[r].split(separator: " ").last.map(String.init) ?? ""
            if !["my", "total", "last", "past", "this", "the"].contains(next) || text.range(of: #"\bin the (last|past)\b"#, options: .regularExpression) == nil && next == "the" {
                if !set.contains("my") { return nil }
            }
        }
        let personal = !set.isDisjoint(with: ["i", "i've", "me", "my", "today", "tonight", "yesterday", "week", "weekly", "so", "last"])
        let asking = personal || !set.isDisjoint(with: ["how", "what", "show", "much", "many", "did", "summary", "summarize", "summarise", "total", "count"])
        guard asking, personal || set.contains("today") else { return nil }
        if !set.isDisjoint(with: ["steps", "step", "walked"]) || (set.contains("walk") && set.contains("far")) { return .steps }
        if !set.isDisjoint(with: ["sleep", "slept", "asleep"]) { return .sleep }
        if !set.isDisjoint(with: ["workout", "workouts", "exercise", "exercised", "training", "train", "trained"]) { return .workout }
        if set.contains("trends") || (set.contains("health") && !set.isDisjoint(with: ["weekly", "week", "activity"])) { return .trends }
        let food = !set.isDisjoint(with: ["eaten", "eat", "ate", "consumed", "had", "intake", "nutrition", "calories", "calorie", "kcal", "drunk", "drank", "drink"])
        let period = !set.isDisjoint(with: ["week", "weekly", "days", "fortnight"])
        if period && (food || set.contains("nutrition")) { return .nutritionWeek }
        if !set.isDisjoint(with: ["calories", "calorie", "kcal"]) { return .eatenToday }
        for (n, ws) in nutrientWords where !set.isDisjoint(with: ws) { return .nutrientToday(n) }
        return nil
    }
}

/// What the answer may use. Built by the app from NutritionStore and HealthKitService.
public struct HealthSnapshot: Sendable {
    public var today: NutritionDay?
    public var week: [NutritionDay]
    public var goals: NutritionGoals
    public var healthConnected: Bool
    public var activity: ActivityDay
    public var sleepLastNight: TimeInterval?
    public var latestWorkout: WorkoutSummary?
    public var weekSteps: [Double?]
    public var onCall: Bool
    public var healthOnCallsAllowed: Bool

    public init(today: NutritionDay?, week: [NutritionDay], goals: NutritionGoals, healthConnected: Bool, activity: ActivityDay,
                sleepLastNight: TimeInterval?, latestWorkout: WorkoutSummary?, weekSteps: [Double?] = [], onCall: Bool = false,
                healthOnCallsAllowed: Bool = false) {
        self.today = today; self.week = week; self.goals = goals; self.healthConnected = healthConnected; self.activity = activity
        self.sleepLastNight = sleepLastNight; self.latestWorkout = latestWorkout; self.weekSteps = weekSteps
        self.onCall = onCall; self.healthOnCallsAllowed = healthOnCallsAllowed
    }
}

public enum HealthAnswers {
    public static let notOnCalls = "I keep health details off phone calls. You can turn that on in Health & Nutrition, or ask me in the app."

    public static func answer(_ q: HealthQuestion, _ s: HealthSnapshot) -> String {
        if !HealthDisclosure.maySpeak(onCall: s.onCall, healthOnCallsAllowed: s.healthOnCallsAllowed) { return notOnCalls }
        switch q {
        case .logMeal: return "Let's log it. Check the foods and amounts, then save."
        case .eatenToday:
            guard let t = s.today, t.mealCount > 0, let e = t.totals.amounts[.energy] else {
                return "You haven't logged anything today, so I don't know yet."
            }
            var out = "You've logged \(amount(e, lower: t.totals.isLowerBound(.energy))) kcal today across \(t.mealCount) \(t.mealCount == 1 ? "entry" : "entries")"
            switch GoalProgress.of(consumed: e, goal: s.goals.energy) {
            case .noGoal: out += "."
            case .remaining(let r): out += ", \(Int(r.rounded())) below your \(Int(s.goals.energy ?? 0)) kcal goal."
            case .over(let o): out += ", \(Int(o.rounded())) above your \(Int(s.goals.energy ?? 0)) kcal goal."
            }
            if t.hasEstimates { out += " Some of it is estimated." }
            return out
        case .nutrientToday(let n):
            if n == .water {
                guard let t = s.today, t.water > 0 else { return "You haven't logged any water today." }
                return "You've logged \(Int(t.water)) ml of water today."
            }
            guard let t = s.today, t.mealCount > 0 else { return "You haven't logged anything today, so I don't know yet." }
            guard let v = t.totals.amounts[n] else { return "The foods you logged today don't include \(n.label.lowercased()) values." }
            return "About \(amount(v, lower: t.totals.isLowerBound(n))) \(n.unit) of \(n.label.lowercased()) today, from what you've logged."
        case .nutritionWeek:
            let logged = s.week.filter { $0.mealCount > 0 }
            guard !logged.isEmpty, let avg = NutritionHistory.averagePerLoggedDay(s.week, .energy) else {
                return "Nothing logged in the last 7 days."
            }
            var out = "You logged food on \(logged.count) of the last \(s.week.count) days, averaging \(Int(avg.rounded())) kcal on those days"
            if let p = NutritionHistory.averagePerLoggedDay(s.week, .protein) { out += " and \(Int(p.rounded())) g of protein" }
            return out + "."
        case .steps:
            guard s.healthConnected else { return connectFirst }
            guard let st = s.activity.steps else { return "Apple Health has no steps for today yet." }
            var out = "\(Int(st).formatted()) steps today"
            if let d = s.activity.walkingDistanceMetres { out += ", about \(String(format: "%.1f", d / 1000)) km" }
            return out + ", from Apple Health."
        case .sleep:
            guard s.healthConnected else { return connectFirst }
            guard let sl = s.sleepLastNight else { return "Apple Health has no sleep recorded for last night." }
            let h = Int(sl) / 3600, m = (Int(sl) % 3600) / 60
            return "Apple Health shows \(h) h \(m) min asleep last night."
        case .workout:
            guard s.healthConnected else { return connectFirst }
            guard let w = s.latestWorkout else { return "No workouts in Apple Health in the last week." }
            var out = "Your last workout: \(w.activity), \(Int(w.minutes.rounded())) minutes"
            if let e = w.activeEnergy { out += ", \(Int(e.rounded())) active kcal" }
            if let d = w.distanceMetres, d > 0 { out += ", \(String(format: "%.1f", d / 1000)) km" }
            return out + "."
        case .trends:
            var parts: [String] = []
            let logged = s.week.filter { $0.mealCount > 0 }
            if let avg = NutritionHistory.averagePerLoggedDay(s.week, .energy) { parts.append("you averaged \(Int(avg.rounded())) kcal eaten on the \(logged.count) days you logged") }
            let steps = s.weekSteps.compactMap { $0 }
            if s.healthConnected, !steps.isEmpty { parts.append("\(Int((steps.reduce(0, +) / Double(steps.count)).rounded()).formatted()) steps a day on average over \(steps.count) days") }
            guard !parts.isEmpty else { return s.healthConnected ? "There isn't enough data this week yet." : "There isn't enough data this week yet. Connecting Apple Health adds steps, workouts and sleep." }
            return "This week, " + parts.joined(separator: ", and ") + "."
        }
    }

    static let connectFirst = "Apple Health isn't connected. You can connect it in Health & Nutrition."

    static func amount(_ v: Double, lower: Bool) -> String {
        let n = v < 10 ? v.formatted(.number.precision(.fractionLength(0...1))) : "\(Int(v.rounded()))"
        return lower ? "at least \(n)" : n
    }
}

/// The optional health line in the Daily Briefing (off unless the user turns it on, because a briefing may be
/// played aloud). Morning: yesterday's log and last night's sleep; nothing is said about missing data.
public enum HealthBriefing {
    public static func line(yesterday: NutritionDay?, sleep: TimeInterval?, healthConnected: Bool) -> String? {
        var parts: [String] = []
        if let y = yesterday, y.mealCount > 0, let e = y.totals.amounts[.energy] {
            parts.append("Yesterday you logged \(HealthAnswers.amount(e, lower: y.totals.isLowerBound(.energy))) kcal\(y.hasEstimates ? ", partly estimated" : "")")
        }
        if healthConnected, let s = sleep, s > 0 {
            parts.append("Apple Health shows \(Int(s) / 3600) h \((Int(s) % 3600) / 60) min of sleep last night")
        }
        guard !parts.isEmpty else { return nil }
        return parts.joined(separator: ". ") + "."
    }
}
