import Foundation

// Online nutrition sources. This file only builds requests and reads responses; the app performs the network call,
// and only after the owner has approved each source (FoodSourceConsent). Nothing is sent but the food name or the
// barcode being looked up. Field mappings follow each source's published documentation (December 2026) and must be
// re-checked against a live response on first approved use (docs/NUTRITION_SOURCES.md).

public enum FoodSourceID: String, Codable, Sendable, CaseIterable, Identifiable {
    case usdaFDC, canadianNutrientFile, openFoodFacts
    public var id: String { rawValue }
    public var name: String {
        switch self {
        case .usdaFDC: "USDA FoodData Central"
        case .canadianNutrientFile: "Canadian Nutrient File"
        case .openFoodFacts: "Open Food Facts"
        }
    }
    /// Shown wherever its data appears (licence attribution).
    public var attribution: String {
        switch self {
        case .usdaFDC: "U.S. Department of Agriculture, Agricultural Research Service. FoodData Central."
        case .canadianNutrientFile: "Contains information licensed under the Open Government Licence – Canada. Source: Canadian Nutrient File, Health Canada."
        case .openFoodFacts: "© Open Food Facts contributors, available under the Open Database License (ODbL)."
        }
    }
}

/// Which sources the owner approved. All off until approved; checked before any request is built.
public struct FoodSourceConsent: Codable, Sendable, Equatable {
    public var approved: Set<FoodSourceID> = []
    public init(approved: Set<FoodSourceID> = []) { self.approved = approved }
    public func allows(_ s: FoodSourceID) -> Bool { approved.contains(s) }
}

public enum FoodSourceError: Error, Equatable, Sendable {
    case notApproved, missingKey, badQuery, unreadable, notFound
}

public enum FoodSources {
    public static let timeout: TimeInterval = 10
    public static let maxResults = 15
    /// Open Food Facts asks every app to identify itself. The project page is used as the contact, never a person.
    public static let userAgent = "LYRA/0.1 (https://github.com/YashGandhi07/LYRA)"

    // MARK: Requests

    /// Food names only: letters, digits, spaces and a little punctuation, at most 60 characters.
    static func cleanQuery(_ q: String) -> String? {
        let allowed = q.filter { $0.isLetter || $0.isNumber || " -',".contains($0) }
            .split(separator: " ").joined(separator: " ")
        let t = String(allowed.prefix(60)).trimmingCharacters(in: .whitespaces)
        return t.count >= 2 ? t : nil
    }

    /// FoodData Central search. The key is the user's own (kept in the Keychain) and goes in a header, so it never
    /// appears in a URL that might be logged.
    public static func fdcSearch(_ query: String, apiKey: String?, consent: FoodSourceConsent) throws(FoodSourceError) -> URLRequest {
        guard consent.allows(.usdaFDC) else { throw .notApproved }
        guard let key = apiKey, !key.isEmpty else { throw .missingKey }
        guard let q = cleanQuery(query) else { throw .badQuery }
        var c = URLComponents(string: "https://api.nal.usda.gov/fdc/v1/foods/search")!
        c.queryItems = [URLQueryItem(name: "query", value: q), URLQueryItem(name: "pageSize", value: String(maxResults)),
                        URLQueryItem(name: "dataType", value: "Foundation,SR Legacy,Survey (FNDDS),Branded")]
        var r = URLRequest(url: c.url!, timeoutInterval: timeout)
        r.setValue(key, forHTTPHeaderField: "X-Api-Key")
        return r
    }

    /// Open Food Facts product by barcode (EAN-13, EAN-8, UPC-A/E): digits only, 8 to 14 of them.
    public static func offProduct(_ barcode: String, consent: FoodSourceConsent) throws(FoodSourceError) -> URLRequest {
        guard consent.allows(.openFoodFacts) else { throw .notApproved }
        guard (8...14).contains(barcode.count), barcode.allSatisfy(\.isASCII), barcode.allSatisfy(\.isNumber) else { throw .badQuery }
        var c = URLComponents(string: "https://world.openfoodfacts.org/api/v2/product/\(barcode).json")!
        c.queryItems = [URLQueryItem(name: "fields", value: "code,product_name,brands,nutriments,serving_quantity,serving_size")]
        var r = URLRequest(url: c.url!, timeoutInterval: timeout)
        r.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        return r
    }

    /// Canadian Nutrient File nutrient amounts for one food code (values per 100 g).
    public static func cnfNutrients(foodCode: Int, consent: FoodSourceConsent) throws(FoodSourceError) -> URLRequest {
        guard consent.allows(.canadianNutrientFile) else { throw .notApproved }
        guard foodCode > 0 else { throw .badQuery }
        var c = URLComponents(string: "https://food-nutrition.canada.ca/api/canadian-nutrient-file/nutrientamount/")!
        c.queryItems = [URLQueryItem(name: "id", value: String(foodCode)), URLQueryItem(name: "type", value: "json"),
                        URLQueryItem(name: "lang", value: "en")]
        return URLRequest(url: c.url!, timeoutInterval: timeout)
    }

    /// The whole CNF food list (about 5,700 foods, about 470 KB), downloaded once and searched on the device, so what
    /// the user searches for is never sent anywhere.
    public static func cnfFoodList(consent: FoodSourceConsent) throws(FoodSourceError) -> URLRequest {
        guard consent.allows(.canadianNutrientFile) else { throw .notApproved }
        var c = URLComponents(string: "https://food-nutrition.canada.ca/api/canadian-nutrient-file/food/")!
        c.queryItems = [URLQueryItem(name: "lang", value: "en"), URLQueryItem(name: "type", value: "json")]
        var r = URLRequest(url: c.url!, timeoutInterval: 30)
        r.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        return r
    }

    public struct CNFEntry: Codable, Sendable, Equatable, Identifiable {
        public var code: Int
        public var name: String
        public var id: Int { code }
        public init(code: Int, name: String) { self.code = code; self.name = name }
    }

    public static func parseCNFFoodList(_ data: Data) throws(FoodSourceError) -> [CNFEntry] {
        struct A: Decodable { var food_code: Int?; var food_description: String? }
        guard let rows = try? JSONDecoder().decode([A].self, from: data) else { throw .unreadable }
        let list = rows.compactMap { r -> CNFEntry? in
            guard let c = r.food_code, let n = r.food_description?.trimmingCharacters(in: .whitespaces), !n.isEmpty else { return nil }
            return CNFEntry(code: c, name: n)
        }
        guard !list.isEmpty else { throw .notFound }
        return list
    }

    /// Local search: every query word must begin some word of the description, so partly typed words work ("chick"
    /// finds "Chicken"). Ranked by how early the first query word matches, then
    /// by whole-word matches, then by shorter descriptions (more generic foods first), then alphabetically, so results are stable.
    public static func searchCNF(_ list: [CNFEntry], query: String, limit: Int = 25) -> [CNFEntry] {
        let q = query.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
        guard !q.isEmpty else { return [] }
        var hits: [(CNFEntry, Int, Int)] = []
        for e in list {
            let words = e.name.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
            guard q.allSatisfy({ t in words.contains { $0.hasPrefix(t) } }) else { continue }
            let whole = q.filter { words.contains($0) }.count      // "egg" as a whole word beats "Eggplant"
            hits.append((e, words.firstIndex { $0.hasPrefix(q[0]) } ?? 99, whole))
        }
        return hits.sorted { a, b in
            if a.1 != b.1 { return a.1 < b.1 }
            if a.2 != b.2 { return a.2 > b.2 }
            if a.0.name.count != b.0.name.count { return a.0.name.count < b.0.name.count }
            return a.0.name < b.0.name
        }.prefix(limit).map(\.0)
    }

    /// Checked against the real CNF list on 16 Dec 2026 (Canadian spelling: "yogourt"). Poha and lassi have no CNF
    /// entry, so they have no alias rather than a wrong one.
    /// Common South Asian names → the words databases use, offered as a suggestion when a search finds nothing.
    /// Only search words: the user still picks the database entry, so no values are borrowed or invented. A dish
    /// like dal also contains oil or ghee, which LYRA asks about separately.
    public static let searchAliases: [String: String] = [
        "dal": "lentils", "daal": "lentils", "dhal": "lentils", "chana": "chickpeas", "chole": "chickpeas",
        "rajma": "kidney beans", "roti": "chapati", "phulka": "chapati", "dahi": "yogourt", "curd": "yogourt",
        "atta": "wheat flour whole", "besan": "chickpea flour", "ghee": "butter oil", "aloo": "potato",
        "palak": "spinach", "bhindi": "okra", "baingan": "eggplant", "gobi": "cauliflower", "methi": "fenugreek",
        "chawal": "rice", "sooji": "semolina", "rava": "semolina", "moong": "mung beans",
        "masoor": "lentils", "toor": "pigeon peas", "chai": "tea",
    ]

    /// The alias query for a search with no results ("dal" → "lentils"), or nil.
    public static func aliasQuery(_ query: String) -> String? {
        let words = query.lowercased().split { !$0.isLetter }.map(String.init)
        guard words.contains(where: { searchAliases[$0] != nil }) else { return nil }
        return words.map { searchAliases[$0] ?? $0 }.joined(separator: " ")
    }

    // MARK: Responses

    /// FDC nutrient numbers → LYRA nutrients. Energy may be reported as 1008 (kcal), or for Foundation foods as
    /// 2047/2048 (Atwater factors); the first one present, in that order, is used. Values are per 100 g.
    static let fdcNutrients: [(Nutrient, [Int])] = [
        (.energy, [1008, 2047, 2048]), (.protein, [1003]), (.carbohydrate, [1005]), (.fat, [1004]),
        (.sugar, [2000, 1063]), (.fibre, [1079]), (.sodium, [1093]),
    ]

    public static func parseFDCSearch(_ data: Data) throws(FoodSourceError) -> [Food] {
        struct N: Decodable { var nutrientId: Int?; var unitName: String?; var value: Double? }
        struct F: Decodable {
            var fdcId: Int; var description: String; var dataType: String?; var brandOwner: String?; var gtinUpc: String?
            var servingSize: Double?; var servingSizeUnit: String?; var foodNutrients: [N]?
        }
        struct R: Decodable { var foods: [F]? }
        guard let r = try? JSONDecoder().decode(R.self, from: data) else { throw .unreadable }
        return (r.foods ?? []).prefix(maxResults).compactMap { f in
            var a = NutrientAmounts()
            let byID = Dictionary((f.foodNutrients ?? []).compactMap { n in n.nutrientId.map { ($0, n) } }, uniquingKeysWith: { a, _ in a })
            for (nutrient, ids) in fdcNutrients {
                guard let n = ids.lazy.compactMap({ byID[$0] }).first, let v = n.value, v.isFinite, v >= 0 else { continue }
                if nutrient == .energy, n.unitName?.uppercased() == "KJ" { continue }
                a[nutrient] = (nutrient == .sodium && n.unitName?.uppercased() == "G") ? v * 1000 : v
            }
            guard a[.energy] != nil else { return nil }
            var portions: [Portion] = []
            if let s = f.servingSize, s > 0, s <= FoodValidator.maxGramsPerItem, f.servingSizeUnit?.lowercased() == "g" {
                portions.append(Portion(name: "serving", grams: s))
            }
            let name = [f.brandOwner, f.description].compactMap { $0 }.joined(separator: " – ")
            let food = Food(id: "fdc:\(f.fdcId)", name: String(name.prefix(80)), per100g: a, portions: portions,
                            source: .database(name: FoodSourceID.usdaFDC.name, id: String(f.fdcId)), barcode: f.gtinUpc)
            return (try? FoodValidator.check(food)) != nil ? food : nil
        }
    }

    public static func parseOFFProduct(_ data: Data) throws(FoodSourceError) -> Food {
        struct P: Decodable {
            var code: String?; var product_name: String?; var brands: String?
            var nutriments: [String: Flexible]?; var serving_quantity: Flexible?
        }
        struct R: Decodable { var status: Int?; var product: P? }
        guard let r = try? JSONDecoder().decode(R.self, from: data) else { throw .unreadable }
        guard r.status == 1, let p = r.product, let n = p.nutriments else { throw .notFound }
        var a = NutrientAmounts()
        let map: [(Nutrient, String, Double)] = [(.energy, "energy-kcal_100g", 1), (.protein, "proteins_100g", 1),
                                                 (.carbohydrate, "carbohydrates_100g", 1), (.fat, "fat_100g", 1),
                                                 (.sugar, "sugars_100g", 1), (.fibre, "fiber_100g", 1),
                                                 (.sodium, "sodium_100g", 1000)]   // OFF reports sodium in g
        for (nutrient, key, factor) in map {
            if let v = n[key]?.value, v.isFinite, v >= 0 { a[nutrient] = v * factor }
        }
        guard a[.energy] != nil else { throw .notFound }   // no energy per 100 g: ask the user to scan the label
        var portions: [Portion] = []
        if let s = p.serving_quantity?.value, s > 0, s <= FoodValidator.maxGramsPerItem { portions.append(Portion(name: "serving", grams: s)) }
        let name = [p.brands?.split(separator: ",").first.map(String.init), p.product_name].compactMap { $0?.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }.joined(separator: " – ")
        let code = p.code ?? ""
        let food = Food(id: "off:\(code)", name: String((name.isEmpty ? "Product \(code)" : name).prefix(80)), per100g: a,
                        portions: portions, source: .database(name: FoodSourceID.openFoodFacts.name, id: code), barcode: code)
        do { try FoodValidator.check(food) } catch { throw .unreadable }
        return food
    }

    /// CNF nutrient name IDs (INFOODS-style numbers) → LYRA nutrients. Values are per 100 g.
    static let cnfNutrients: [Int: Nutrient] = [208: .energy, 203: .protein, 205: .carbohydrate, 204: .fat, 269: .sugar, 291: .fibre, 307: .sodium]

    public static func parseCNFNutrients(_ data: Data, foodCode: Int, name: String) throws(FoodSourceError) -> Food {
        struct A: Decodable { var nutrient_name_id: Int?; var nutrient_value: Double? }
        guard let rows = try? JSONDecoder().decode([A].self, from: data) else { throw .unreadable }
        var a = NutrientAmounts()
        for r in rows {
            guard let id = r.nutrient_name_id, let n = cnfNutrients[id], let v = r.nutrient_value, v.isFinite, v >= 0 else { continue }
            a[n] = v
        }
        guard a[.energy] != nil else { throw .notFound }
        let food = Food(id: "cnf:\(foodCode)", name: String(name.prefix(80)), per100g: a,
                        source: .database(name: FoodSourceID.canadianNutrientFile.name, id: String(foodCode)))
        do { try FoodValidator.check(food) } catch { throw .unreadable }
        return food
    }
}

/// Open Food Facts sends numbers either as numbers or as strings.
struct Flexible: Decodable {
    let value: Double?
    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if let d = try? c.decode(Double.self) { value = d }
        else if let s = try? c.decode(String.self) { value = Double(s.replacingOccurrences(of: ",", with: ".")) }
        else { value = nil }
    }
}
