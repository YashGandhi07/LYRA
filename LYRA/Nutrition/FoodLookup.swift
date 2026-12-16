import Foundation
import LYRAKit
import Observation
import Security
import SwiftUI

/// Online food databases, each off until the user turns it on in Health settings (docs/NUTRITION_SOURCES.md).
/// - Canadian Nutrient File: the food list is downloaded once and searched on this device; only the chosen food's
///   code is sent, to fetch its values.
/// - USDA FoodData Central: the search words are sent with the user's own API key (kept in the Keychain).
/// - Open Food Facts: a scanned barcode is sent to look up the product.
/// Every food keeps its source and ID, and nothing is invented: a food without energy is not offered.
@MainActor @Observable
final class FoodLookup {
    static let shared = FoodLookup()

    private(set) var consent: FoodSourceConsent
    private(set) var hasFDCKey: Bool
    private(set) var cnfList: [FoodSources.CNFEntry] = []
    var status: String?

    private let consentKey = "foodSources.consent"
    private var listURL: URL {
        URL.applicationSupportDirectory.appending(path: "LYRA/cnf-foods.json")
    }

    private init() {
        consent = (UserDefaults.standard.data(forKey: consentKey)).flatMap { try? JSONDecoder().decode(FoodSourceConsent.self, from: $0) } ?? FoodSourceConsent()
        hasFDCKey = FDCKeychain.load() != nil
        if let d = try? Data(contentsOf: listURL), let l = try? FoodSources.parseCNFFoodList(d) { cnfList = l }
    }

    var anyOn: Bool { !consent.approved.isEmpty }

    func set(_ source: FoodSourceID, on: Bool) {
        if on { consent.approved.insert(source) } else { consent.approved.remove(source) }
        UserDefaults.standard.set(try? JSONEncoder().encode(consent), forKey: consentKey)
        if source == .canadianNutrientFile && !on { cnfList = []; try? FileManager.default.removeItem(at: listURL) }
    }

    /// Delete all data: database choices, the downloaded food list and the USDA key.
    func deleteAll() {
        for s in FoodSourceID.allCases { set(s, on: false) }
        UserDefaults.standard.removeObject(forKey: consentKey)
        setFDCKey(nil)
        status = nil
    }

    func setFDCKey(_ key: String?) {
        let k = key?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if k.isEmpty { FDCKeychain.delete() } else { FDCKeychain.save(k) }
        hasFDCKey = FDCKeychain.load() != nil
    }

    /// Downloads the CNF food list if it's missing or older than 90 days.
    func prepareCNF() async {
        guard consent.allows(.canadianNutrientFile) else { return }
        let age = (try? listURL.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate).map { Date().timeIntervalSince($0) }
        if !cnfList.isEmpty, let age, age < 90 * 86_400 { return }
        do {
            let data = try await fetch(FoodSources.cnfFoodList(consent: consent))
            let list = try FoodSources.parseCNFFoodList(data)
            try FileManager.default.createDirectory(at: listURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: listURL, options: .atomic)
            cnfList = list
        } catch {
            if cnfList.isEmpty { status = "The Canadian Nutrient File couldn't be downloaded. Check the connection and try again." }
        }
    }

    func cnfFood(_ e: FoodSources.CNFEntry) async throws -> Food {
        try FoodSources.parseCNFNutrients(try await fetch(FoodSources.cnfNutrients(foodCode: e.code, consent: consent)),
                                          foodCode: e.code, name: e.name)
    }

    func fdcSearch(_ q: String) async throws -> [Food] {
        try FoodSources.parseFDCSearch(try await fetch(FoodSources.fdcSearch(q, apiKey: FDCKeychain.load(), consent: consent)))
    }

    func product(barcode: String) async throws -> Food {
        try FoodSources.parseOFFProduct(try await fetch(FoodSources.offProduct(barcode, consent: consent)))
    }

    private func fetch(_ r: URLRequest) async throws -> Data {
        let (d, resp) = try await URLSession.shared.data(for: r)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        if code == 404 { throw FoodSourceError.notFound }
        if code == 401 || code == 403 { throw FoodSourceError.missingKey }
        guard (200..<300).contains(code) else { throw FoodSourceError.unreadable }
        return d
    }

    static func message(_ e: Error) -> String {
        switch e as? FoodSourceError {
        case .notFound?: "Not found in this database."
        case .missingKey?: "The USDA API key is missing or wasn't accepted. Check it in Health settings."
        case .notApproved?: "This database is off. Turn it on in Health settings."
        case .badQuery?: "Try a shorter food name."
        case .unreadable?: "The database answered with something LYRA couldn't read safely, so nothing was used."
        case nil: "No connection to the food database. Nothing was changed."
        }
    }
}

/// The user's own FoodData Central key: this device only, never synced or exported.
enum FDCKeychain {
    private static let service = "app.lyra.fdc", account = "apiKey"
    private static var base: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: account]
    }
    static func load() -> String? {
        var q = base; q[kSecReturnData as String] = true
        var out: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return nil }
        return String(data: d, encoding: .utf8)
    }
    static func save(_ key: String) {
        delete()
        var q = base
        q[kSecValueData as String] = Data(key.utf8)
        q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(q as CFDictionary, nil)
    }
    static func delete() { SecItemDelete(base as CFDictionary) }
}

/// Health settings → Food databases.
struct FoodSourcesSettings: View {
    @State private var lookup = FoodLookup.shared
    @State private var key = ""

    var body: some View {
        Section {
            ForEach(FoodSourceID.allCases) { s in
                Toggle(s.name, isOn: Binding(get: { lookup.consent.allows(s) }, set: { lookup.set(s, on: $0) }))
            }
            if lookup.consent.allows(.usdaFDC) {
                if lookup.hasFDCKey {
                    Button("Remove USDA API key", role: .destructive) { lookup.setFDCKey(nil) }
                } else {
                    SecureField("USDA API key (free, from api.data.gov)", text: $key)
                    Button("Save key") { lookup.setFDCKey(key); key = "" }.disabled(key.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        } header: { Text("Food databases") } footer: {
            Text("Off until you turn one on. Canadian Nutrient File: the food list is downloaded once and searched on this device. USDA: your search words are sent with your own key, kept only on this device. Open Food Facts: a scanned barcode is sent to find the product. Nothing else about you is sent.")
        }
    }
}

/// Search the databases that are on; picking a result returns a food with its source attached.
struct FoodSearchView: View {
    let onPick: (Food) -> Void
    @State private var lookup = FoodLookup.shared
    @State private var query = ""
    @State private var fdc: [Food] = []
    @State private var busy = false
    @State private var error: String?

    private var cnfHits: [FoodSources.CNFEntry] { FoodSources.searchCNF(lookup.cnfList, query: query) }

    var body: some View {
        List {
            if !lookup.anyOn {
                Text("Turn on a food database in Health settings first.").foregroundStyle(.secondary)
            }
            if let error { Text(error).foregroundStyle(.orange).font(.footnote) }
            if let s = lookup.status { Text(s).foregroundStyle(.orange).font(.footnote) }
            if lookup.consent.allows(.canadianNutrientFile), !query.isEmpty {
                Section {
                    if cnfHits.isEmpty { Text(lookup.cnfList.isEmpty ? "Downloading the food list…" : "No match.").foregroundStyle(.secondary) }
                    if let alias = FoodSources.aliasQuery(query), alias != query.lowercased() {
                        Button("Also try \u{201C}\(alias)\u{201D}") { query = alias }.font(.footnote)
                    }
                    ForEach(cnfHits) { e in
                        Button(e.name) { Task { await pick { try await lookup.cnfFood(e) } } }
                    }
                } header: { Text(FoodSourceID.canadianNutrientFile.name) } footer: { Text(FoodSourceID.canadianNutrientFile.attribution) }
            }
            if lookup.consent.allows(.usdaFDC), !fdc.isEmpty {
                Section {
                    ForEach(fdc, id: \.id) { f in
                        Button { onPick(f) } label: {
                            VStack(alignment: .leading) {
                                Text(f.name)
                                if let kcal = f.per100g[.energy] { Text("\(Int(kcal.rounded())) kcal per 100 g").font(.caption).foregroundStyle(.secondary) }
                            }
                        }
                    }
                } header: { Text(FoodSourceID.usdaFDC.name) } footer: { Text(FoodSourceID.usdaFDC.attribution) }
            }
        }
        .overlay { if busy { ProgressView() } }
        .searchable(text: $query, prompt: "Food, e.g. apple raw")
        .onSubmit(of: .search) { Task { await searchFDC() } }
        .navigationTitle("Food databases")
        .task { await lookup.prepareCNF() }
    }

    private func searchFDC() async {
        guard lookup.consent.allows(.usdaFDC), lookup.hasFDCKey, !query.isEmpty else { return }
        busy = true; defer { busy = false }
        do { fdc = try await lookup.fdcSearch(query); error = fdc.isEmpty ? "USDA: no match." : nil }
        catch { self.error = FoodLookup.message(error) }
    }

    private func pick(_ load: () async throws -> Food) async {
        busy = true; defer { busy = false }
        do { onPick(try await load()) } catch { self.error = FoodLookup.message(error) }
    }
}
