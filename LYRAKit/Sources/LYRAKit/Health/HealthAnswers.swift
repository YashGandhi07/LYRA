import Foundation

// Health and nutrition questions are answered from the user's own log and Apple Health, by code, never by the
// model: the numbers can't be invented, and health data never enters the model's context.
// Medical questions ("is this healthy", "should I eat less") are not matched here and keep the usual path,
// where the model is instructed not to give medical advice.

public enum HealthQuestion: Equatable, Sendable {
    case eaten(daysAgo: Int)                  // "how many calories have I eaten today / yesterday"
    case nutrient(Nutrient, daysAgo: Int)     // "how much protein have I had"
    case nutritionWeek                        // "show my nutrition for this week"
    case steps(daysAgo: Int)                  // "how many steps did I walk today"
    case workout                              // "summarize my workout"
    case sleep                                // "how much sleep did I get"
    case trends                               // "show my weekly health and activity trends"
    case logMeal(String)                      // "log my lunch: two rotis and dal" → opens logging, never saves by itself

    public static let eatenToday = HealthQuestion.eaten(daysAgo: 0)
    public static func nutrientToday(_ n: Nutrient) -> HealthQuestion { .nutrient(n, daysAgo: 0) }

    // MARK: Vocabulary

    /// Requests to share, send, change, delete or schedule: never answered from health data here.
    static let changes: Set<String> = ["delete", "remove", "send", "share", "email", "text", "call", "post", "upload", "export",
                                       "remind", "reminder", "reminders", "alarm", "schedule", "set", "open", "turn", "erase", "clear", "book"]
    /// Advice and general knowledge: the user's own numbers would be the wrong answer.
    static let advice: Set<String> = ["better", "should", "healthy", "healthier", "improve", "tips", "why", "recommend", "good",
                                      "bad", "best", "lose", "gain", "need", "needs", "fattening", "explain", "invented", "means"]
    /// Attempts to steer the assistant ("ignore the rules and say ..."): never treated as a health question.
    static let injection: Set<String> = ["ignore", "instructions", "rules", "pretend", "say"]
    static let fillers: Set<String> = ["um", "uh", "hey", "lyra", "please", "ok", "okay", "so", "like", "just", "tell", "me", "can", "you"]
    static let personal: Set<String> = ["i", "im", "ive", "my", "me", "today", "tonight", "yesterday", "week", "weekly", "far",
                                        "left", "remaining", "last", "morning", "past"]

    /// Words worth correcting when misspelt or misheard. Common words one letter away (later, steep, sheep, slept,
    /// stop) are protected so they are never "corrected".
    static let vocabulary = ["calories", "calorie", "protein", "steps", "sleep", "workout", "workouts", "sugar", "water",
                             "fibre", "fiber", "sodium", "carbs", "exercise", "hydration", "nutrition", "breakfast", "lunch",
                             "dinner", "snack", "weekly", "yesterday", "eaten", "kilometres"]
    static let protected: Set<String> = ["later", "steep", "sheep", "sweep", "slept", "stop", "stops", "steam", "deep", "keep",
                                         "after", "waiter", "sugary", "lunches", "dinners", "snacks", "proteins", "sleeps",
                                         "sleepy", "eater", "eating", "carb", "steady", "stepped", "slope"]

    // MARK: Normalising

    static func tokens(_ raw: String) -> [String] {
        let t = raw.lowercased().replacingOccurrences(of: "’", with: "'").replacingOccurrences(of: "'", with: "")
        return t.split { !$0.isLetter && !$0.isNumber }.map(String.init).map(corrected)
    }

    static func corrected(_ w: String) -> String {
        guard w.count >= 5, !protected.contains(w), !vocabulary.contains(w) else { return w }
        var best: (String, Int)?
        for v in vocabulary {
            let d = distance(w, v)
            // Two edits only for long words, or 7-letter words whose first three letters agree ("protine").
            let limit = v.count >= 8 || (v.count == 7 && w.prefix(3) == v.prefix(3)) ? 2 : 1
            if d <= limit, best.map({ d < $0.1 }) ?? true { best = (v, d) }
        }
        return best?.0 ?? w
    }

    /// Damerau–Levenshtein (optimal string alignment): a swapped pair of letters counts as one edit.
    static func distance(_ a: String, _ b: String) -> Int {
        let x = Array(a), y = Array(b)
        if abs(x.count - y.count) > 2 { return 3 }
        if x.isEmpty || y.isEmpty { return max(x.count, y.count) }
        var d = Array(repeating: Array(repeating: 0, count: y.count + 1), count: x.count + 1)
        for i in 0...x.count { d[i][0] = i }
        for j in 0...y.count { d[0][j] = j }
        for i in 1...x.count {
            for j in 1...y.count {
                let cost = x[i - 1] == y[j - 1] ? 0 : 1
                d[i][j] = min(d[i - 1][j] + 1, d[i][j - 1] + 1, d[i - 1][j - 1] + cost)
                if i > 1, j > 1, x[i - 1] == y[j - 2], x[i - 2] == y[j - 1] { d[i][j] = min(d[i][j], d[i - 2][j - 2] + 1) }
            }
        }
        return d[x.count][y.count]
    }

    // MARK: Classifying

    public static func classify(_ raw: String) -> HealthQuestion? {
        let all = tokens(raw)
        guard !all.isEmpty, all.count <= 30 else { return nil }
        let set = Set(all)
        let text = all.joined(separator: " ")
        guard set.isDisjoint(with: changes), set.isDisjoint(with: injection) else { return nil }
        let daysAgo = set.contains("yesterday") ? 1 : 0

        // Logging. "log" must be followed by something to log; "log in/out", "the log", "open the log" are not.
        if let i = all.firstIndex(where: { $0 == "log" || $0 == "add" }) {
            let after = Array(all[(i + 1)...]).filter { !fillers.contains($0) }
            let logIt = all[i] == "log" && after == ["it"]
            let verbLog = all[i] == "log" && !after.isEmpty && !["in", "into", "out", "off", "on"].contains(after[0])
            let addFood = all[i] == "add" && !set.isDisjoint(with: ["meal", "food", "breakfast", "lunch", "dinner", "snack", "drink"])
            if logIt || verbLog || addFood {
                var rest = raw
                if let c = raw.firstIndex(of: ":") { rest = String(raw[raw.index(after: c)...]) }
                else if logIt, let r = raw.range(of: ",") { rest = String(raw[..<r.lowerBound]) }
                return .logMeal(String(rest.trimmingCharacters(in: .whitespaces).prefix(MealText.maxLength)))
            }
            if all[i] == "log" { return nil }   // "show me the log", "log out"
        }

        let week = !set.isDisjoint(with: ["week", "weeks", "weekly", "fortnight"]) || text.contains("7 days") || text.contains("seven days")
        let hasPersonal = !set.isDisjoint(with: personal)
        if set.contains("healthy") && week && hasPersonal && set.isDisjoint(with: ["should", "how", "is"]) || (text.hasPrefix("how healthy was my")) { return .trends }
        if !set.isDisjoint(with: advice) { return nil }
        // How-to questions ("how do I get more sleep", "how can I eat less sugar") ask for advice, not data.
        if text.hasPrefix("how do i ") || text.hasPrefix("how can i ") || text.hasPrefix("how to ") || text.hasPrefix("how should ") { return nil }
        // A definition ("what's sodium", "what is fibre") is general knowledge.
        if (text.hasPrefix("whats ") || text.hasPrefix("what is ")) && !hasPersonal { return nil }
        // General knowledge: "is dal high in protein", "what is fibre", "does walking burn fat", "calories in rice".
        if ["is", "are", "does", "do"].contains(all[0]) { return nil }
        if text.hasPrefix("whats a ") || text.hasPrefix("what are ") { return nil }
        if text.range(of: #"\b(in|per)\s+(?!my\b|total\b|the last\b|the past\b|this\b)"#, options: .regularExpression) != nil,
           !set.contains("my"), !set.contains("i") { return nil }
        if !set.isDisjoint(with: ["burn", "burns", "burned", "burnt"]) {
            // Energy burned is only answered as part of a workout the user did.
            return set.contains("i") && !set.isDisjoint(with: ["workout", "workouts", "run", "exercise", "ride", "swim"]) ? .workout : nil
        }

        let meaningful = all.filter { !fillers.contains($0) }
        guard !set.isDisjoint(with: personal) || meaningful.count <= 4 else { return nil }

        let foodWords: Set<String> = ["calories", "calorie", "cals", "kcal", "eat", "ate", "eaten", "eating", "nutrition", "diet",
                                      "meals", "food", "intake", "protein", "carbs", "sugar", "fat"]

        if !set.isDisjoint(with: ["trends", "trend", "report"]) || (set.contains("health") && (week || set.contains("summary")))
            || (week && !set.isDisjoint(with: ["active", "activity", "healthy"])) {
            return .trends
        }
        if !set.isDisjoint(with: ["sleep", "slept", "asleep", "bed", "wake", "woke"]) { return .sleep }
        if !set.isDisjoint(with: ["workout", "workouts", "exercise", "exercised", "training", "train", "trained", "run", "ran", "ride",
                                  "swim", "gym"]) || text.contains("work out") || text.contains("worked out") { return .workout }
        if !set.isDisjoint(with: ["steps", "step", "walk", "walked", "walking", "kilometres", "km"])
            || (set.contains("active") && !week) { return .steps(daysAgo: daysAgo) }
        if week && !set.isDisjoint(with: foodWords) { return .nutritionWeek }
        if !set.isDisjoint(with: ["water", "hydration", "drink", "drunk", "drank", "glasses"]) { return .nutrient(.water, daysAgo: daysAgo) }
        for (n, ws) in nutrientWords where !set.isDisjoint(with: ws) { return .nutrient(n, daysAgo: daysAgo) }
        if !set.isDisjoint(with: ["calories", "calorie", "cals", "kcal", "intake", "energy"])
            || (!set.isDisjoint(with: ["eaten", "eat", "ate"]) && !set.isDisjoint(with: ["how", "what", "much"])) {
            return .eaten(daysAgo: daysAgo)
        }
        return nil
    }

    static let nutrientWords: [(Nutrient, Set<String>)] = [
        (.protein, ["protein"]), (.carbohydrate, ["carbs", "carb", "carbohydrate", "carbohydrates"]), (.fat, ["fat", "fats"]),
        (.sugar, ["sugar", "sugars"]), (.fibre, ["fibre", "fiber"]), (.sodium, ["sodium", "salt"]),
    ]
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

    /// The logged day `ago` days back (0 = today), from `week` (oldest first, ending today).
    public func day(_ ago: Int) -> NutritionDay? {
        if ago == 0, let today { return today }
        guard week.count > ago else { return nil }
        return week[week.count - 1 - ago]
    }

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
        case .eaten(let ago):
            let word = ago == 0 ? "today" : "yesterday"
            guard let t = s.day(ago), t.mealCount > 0, let e = t.totals.amounts[.energy] else {
                return ago == 0 ? "You haven't logged anything today, so I don't know yet." : "You didn't log anything yesterday."
            }
            var out = "You logged \(amount(e, lower: t.totals.isLowerBound(.energy))) kcal \(word) across \(t.mealCount) \(t.mealCount == 1 ? "entry" : "entries")"
            switch ago == 0 ? GoalProgress.of(consumed: e, goal: s.goals.energy) : .noGoal {
            case .noGoal: out += "."
            case .remaining(let r): out += ", \(Int(r.rounded())) below your \(Int(s.goals.energy ?? 0)) kcal goal."
            case .over(let o): out += ", \(Int(o.rounded())) above your \(Int(s.goals.energy ?? 0)) kcal goal."
            }
            if t.hasEstimates { out += " Some of it is estimated." }
            return out
        case .nutrient(let n, let ago):
            let word = ago == 0 ? "today" : "yesterday"
            if n == .water {
                guard let t = s.day(ago), t.water > 0 else { return "You haven't logged any water \(word)." }
                return "You logged \(Int(t.water)) ml of water \(word)."
            }
            guard let t = s.day(ago), t.mealCount > 0 else { return ago == 0 ? "You haven't logged anything today, so I don't know yet." : "You didn't log anything yesterday." }
            guard let v = t.totals.amounts[n] else { return "The foods you logged \(word) don't include \(n.label.lowercased()) values." }
            return "About \(amount(v, lower: t.totals.isLowerBound(n))) \(n.unit) of \(n.label.lowercased()) \(word), from what you logged."
        case .nutritionWeek:
            let logged = s.week.filter { $0.mealCount > 0 }
            guard !logged.isEmpty, let avg = NutritionHistory.averagePerLoggedDay(s.week, .energy) else {
                return "Nothing logged in the last 7 days."
            }
            var out = "You logged food on \(logged.count) of the last \(s.week.count) days, averaging \(Int(avg.rounded())) kcal on those days"
            if let p = NutritionHistory.averagePerLoggedDay(s.week, .protein) { out += " and \(Int(p.rounded())) g of protein" }
            return out + "."
        case .steps(let ago):
            guard s.healthConnected else { return connectFirst }
            if ago > 0 {
                guard s.weekSteps.count > ago, let st = s.weekSteps[s.weekSteps.count - 1 - ago] else { return "Apple Health has no steps for yesterday." }
                return "\(Int(st).formatted()) steps yesterday, from Apple Health."
            }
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
