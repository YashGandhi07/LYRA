import Foundation

// Turns what the user said or typed ("I had two rotis, dal and rice") into a list of foods with whatever
// quantity was given. It is deterministic and never attaches nutrition values: each item is then looked up in a
// named source, and LYRA asks for every portion it doesn't know before anything is saved.
// The model is not involved, so text inside a meal description can't trigger an action.

public struct MealTextItem: Sendable, Equatable {
    public var name: String
    public var quantity: Double?
    public var unit: String?          // "g", "ml", "cup", "roti" ... as said; nil when only a count was given
    public var needsPortion: Bool { quantity == nil }
}

public struct MealTextParse: Sendable, Equatable {
    public var items: [MealTextItem]
    public var mealType: MealType?
    /// Questions to ask before the meal can be saved, one per food without a portion, plus one about cooking fat
    /// for dishes that are usually cooked in it (oil or ghee can add 100+ kcal and is easy to forget).
    public var questions: [String] {
        var q = items.filter(\.needsPortion).map { "How much \($0.name) did you have?" }
        if items.contains(where: { MealText.usuallyCookedInFat($0.name) }) && !items.contains(where: { MealText.isFat($0.name) }) {
            q.append("Was it cooked with oil, ghee or butter? If so, add it as a food.")
        }
        return q
    }
}

public enum MealText {
    public static let maxLength = 400
    public static let maxItems = 20

    static let numberWords: [String: Double] = [
        "a": 1, "an": 1, "one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7, "eight": 8,
        "nine": 9, "ten": 10, "half": 0.5, "a half": 0.5, "couple": 2, "a couple of": 2, "dozen": 12,
    ]
    static let units: [String: String] = [
        "g": "g", "gram": "g", "grams": "g", "kg": "kg", "oz": "oz", "ounce": "oz", "ounces": "oz", "lb": "lb",
        "ml": "ml", "l": "l", "litre": "l", "liter": "l", "litres": "l", "liters": "l",
        "cup": "cup", "cups": "cup", "tbsp": "tbsp", "tablespoon": "tbsp", "tablespoons": "tbsp",
        "tsp": "tsp", "teaspoon": "tsp", "teaspoons": "tsp", "bowl": "bowl", "bowls": "bowl",
        "plate": "plate", "plates": "plate", "glass": "glass", "glasses": "glass", "slice": "slice", "slices": "slice",
        "piece": "piece", "pieces": "piece", "katori": "katori", "katoris": "katori",
    ]
    static let lead = ["i had", "i ate", "i've had", "i have had", "i drank", "log", "add", "for breakfast", "for lunch",
                       "for dinner", "for a snack", "as a snack", "just", "today", "some"]
    static let fillers: Set<String> = ["of", "some", "my", "the", "with", "and", "plus"]

    public static func parse(_ raw: String) -> MealTextParse {
        var text = String(raw.prefix(maxLength)).lowercased()
            .replacingOccurrences(of: "’", with: "'")
            .filter { !$0.isNewline && ($0.isLetter || $0.isNumber || " ,.'&+/-".contains($0)) }

        var meal: MealType?
        for t in MealType.allCases where t != .other {
            let key = t == .snack ? "snack" : t.rawValue
            if text.contains(key) { meal = t; break }
        }
        // Whole words only: "add" must not be cut out of "haddock".
        for l in lead.sorted(by: { $0.count > $1.count }) {
            text = text.replacingOccurrences(of: "\\b\(NSRegularExpression.escapedPattern(for: l))\\b", with: " ", options: .regularExpression)
        }
        text = text.replacingOccurrences(of: ".", with: ",")

        // Split on commas, "and", "with", "plus", "&" (not inside words such as "sandwich").
        let parts = text.components(separatedBy: ",")
            .flatMap { $0.components(separatedBy: " and ") }
            .flatMap { $0.components(separatedBy: " with ") }
            .flatMap { $0.components(separatedBy: " plus ") }
            .flatMap { $0.components(separatedBy: "&") }

        var items: [MealTextItem] = []
        for p in parts {
            var words = p.split(separator: " ").map(String.init).filter { !$0.isEmpty }
            guard !words.isEmpty else { continue }
            var qty: Double?
            var unit: String?
            // "a couple of", "a half", "1/2", "2", "200g"
            if words.count >= 3, let q = numberWords["\(words[0]) \(words[1]) \(words[2])"] { qty = q; words.removeFirst(3) }
            else if words.count >= 2, let q = numberWords["\(words[0]) \(words[1])"] { qty = q; words.removeFirst(2) }
            else if let first = words.first, let q = number(first) { qty = q.0; unit = q.1; words.removeFirst() }
            // "a" / "an" alone is a real quantity only when a unit or countable noun follows ("a bowl of dal");
            // "an apple" means one apple. Either way it is a count, not a weight.
            if let u = words.first.flatMap({ units[$0] }), unit == nil { unit = u; words.removeFirst() }
            words.removeAll { fillers.contains($0) }
            guard !words.isEmpty else { continue }
            var name = words.joined(separator: " ").trimmingCharacters(in: .whitespaces)
            if qty != nil, unit == nil { name = singular(name) }
            guard name.count >= 2, name.count <= 60 else { continue }
            items.append(MealTextItem(name: name, quantity: qty, unit: unit))
            if items.count == maxItems { break }
        }
        return MealTextParse(items: items, mealType: meal)
    }

    static let fatWords = ["oil", "ghee", "butter", "lard"]
    static let cookedInFat = ["dal", "daal", "curry", "sabzi", "sabji", "paratha", "stir fry", "fried", "tadka", "biryani",
                              "pulao", "masala", "omelette", "omelet", "fries", "samosa", "pakora", "bhaji", "poutine", "korma"]
    static func isFat(_ n: String) -> Bool { fatWords.contains { n.contains($0) } }
    static func usuallyCookedInFat(_ n: String) -> Bool { cookedInFat.contains { n.contains($0) } }

    /// "2", "1.5", "1/2", "200g", "250ml".
    static func number(_ s: String) -> (Double, String?)? {
        if let w = numberWords[s] { return (w, nil) }
        if s.contains("/") {
            let f = s.split(separator: "/")
            if f.count == 2, let a = Double(f[0]), let b = Double(f[1]), b > 0 { return (a / b, nil) }
            return nil
        }
        let digits = s.prefix { $0.isNumber || $0 == "." }
        guard !digits.isEmpty, let v = Double(digits), v > 0, v < 10_000 else { return nil }
        let rest = String(s.dropFirst(digits.count))
        if rest.isEmpty { return (v, nil) }
        guard let u = units[rest] else { return nil }
        return (v, u)
    }

    /// "rotis" -> "roti", "eggs" -> "egg"; leaves words such as "rice", "hummus", "dal" alone.
    static func singular(_ name: String) -> String {
        guard name.hasSuffix("s"), !name.hasSuffix("ss"), !name.hasSuffix("us"), name.count > 3 else { return name }
        if name.hasSuffix("ies") { return String(name.dropLast(3)) + "y" }
        if name.hasSuffix("oes") { return String(name.dropLast(2)) }
        return String(name.dropLast())
    }
}
