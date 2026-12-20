import Foundation

// Reads a Nutrition Facts table from text recognised on the device (VisionKit). Handles the Canadian bilingual
// table ("Fat / Lipides 8 g", "Per 1 cup (250 mL)") and the US table ("Total Fat 8g", "Serving size 1 cup (240mL)").
// The result is only a proposal: every number is shown to the user, who confirms or corrects it before saving.
// "% Daily Value" numbers are never taken as amounts.

public struct LabelReading: Sendable, Equatable {
    /// Amounts per serving as printed.
    public var perServing = NutrientAmounts()
    public var servingDescription: String?
    public var servingGrams: Double?
    public var servingMillilitres: Double?

    /// Values per 100 g, when the serving weight is known (needed to store the food). A serving given only in ml
    /// needs a density, which a label doesn't print, so it is converted only when the user confirms it is ~1 g/ml.
    public func per100g(assumingGramsPerMillilitre density: Double? = nil) -> NutrientAmounts? {
        let g = servingGrams ?? servingMillilitres.flatMap { ml in density.map { ml * $0 } }
        guard let grams = g, grams > 0 else { return nil }
        return perServing.scaled(by: 100 / grams)
    }
    public var foundAnything: Bool { !perServing.values.isEmpty }
}

public enum LabelReader {
    // Order matters: more specific names first ("saturated" / "trans" must not be read as total fat).
    static let patterns: [(Nutrient, [String])] = [
        (.energy, ["calories", "énergie", "energy"]),
        (.fat, ["total fat", "fat / lipides", "fat/lipides", "lipides", "fat"]),
        (.carbohydrate, ["total carbohydrate", "carbohydrate / glucides", "carbohydrate/glucides", "glucides", "carbohydrate"]),
        (.fibre, ["dietary fiber", "fibre / fibres", "fibre/fibres", "fibres", "fibre", "fiber"]),
        (.sugar, ["total sugars", "sugars / sucres", "sugars/sucres", "sucres", "sugars"]),
        (.protein, ["protein / protéines", "protein/protéines", "protéines", "protein"]),
        (.sodium, ["sodium"]),
    ]
    static let excluded = ["saturated", "saturés", "trans", "added sugars", "sucres ajoutés", "includes", "cholesterol",
                           "potassium", "calcium", "iron", "fer", "vitamin", "% daily", "% valeur", "polyunsaturated", "monounsaturated"]

    public static func read(_ lines: [String]) -> LabelReading {
        var r = LabelReading()
        for raw in lines.prefix(200) {
            let line = raw.lowercased().replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespaces)
            guard line.count < 120 else { continue }
            if r.servingDescription == nil, line.hasPrefix("per ") || line.hasPrefix("pour ") || line.contains("serving size") {
                readServing(line, into: &r)
                continue
            }
            if excluded.contains(where: { line.contains($0) }) { continue }
            for (n, names) in patterns where r.perServing[n] == nil {
                guard let name = names.first(where: { line.hasPrefix($0) || line.contains(" \($0)") }) else { continue }
                let after = line.components(separatedBy: name).dropFirst().joined(separator: name)
                if let v = amount(after, for: n) { r.perServing[n] = v }
                break
            }
        }
        return r
    }

    /// The first number in the text, in the nutrient's unit. "8 g 11 %" -> 8; "160mg" -> 160 (sodium);
    /// "0.16 g" of sodium -> 160 mg. A number directly followed by "%" is a daily value and is skipped.
    static func amount(_ text: String, for n: Nutrient) -> Double? {
        let s = text.lowercased().replacingOccurrences(of: "/", with: " ")
        let scanner = Array(s)
        var i = 0
        while i < scanner.count {
            guard scanner[i].isNumber else { i += 1; continue }
            var j = i
            while j < scanner.count, scanner[j].isNumber || scanner[j] == "." { j += 1 }
            guard let v = Double(String(scanner[i..<j])) else { i = j; continue }
            let rest = String(scanner[j...]).trimmingCharacters(in: .whitespaces)
            if rest.hasPrefix("%") { i = j; continue }
            switch n {
            case .energy:
                if rest.hasPrefix("kj") { i = j; continue }       // kilojoules: keep looking for kcal
                return v
            case .sodium:
                if rest.hasPrefix("mg") { return v }
                if rest.hasPrefix("g") { return v * 1000 }
                return v
            default:
                if rest.hasPrefix("mg") { return v / 1000 }
                return v
            }
        }
        return nil
    }

    /// "per 1 cup (250 ml)", "serving size 2/3 cup (55g)", "pour 3 biscuits (30 g)".
    static func readServing(_ line: String, into r: inout LabelReading) {
        r.servingDescription = String(line.prefix(60))
        guard let open = line.firstIndex(of: "(") else { return }
        let inside = line[line.index(after: open)...].prefix { $0 != ")" }
        let compact = inside.replacingOccurrences(of: " ", with: "")
        let digits = compact.prefix { $0.isNumber || $0 == "." }
        guard let v = Double(digits), v > 0, v < 5000 else { return }
        let unit = compact.dropFirst(digits.count)
        if unit.hasPrefix("ml") { r.servingMillilitres = v }
        else if unit.hasPrefix("g") { r.servingGrams = v }
    }
}
