import LYRAKit
import PhotosUI
import SwiftUI
#if os(iOS)
import VisionKit
#endif

/// Logging a meal. Text or dictation is split into foods (LYRAKit MealText); each food then needs numbers from a
/// real source: one of your saved foods, a scanned or typed package label, or values you enter. Nothing is saved
/// until every food has values and an amount, and you confirm the totals.
struct LogMealView: View {
    struct Draft: Identifiable, Equatable {
        var id = UUID()
        var name: String
        var food: Food?
        var count: Double = 1          // servings of `food`'s first portion, or grams when it has none
        var estimated = true
        var item: LoggedFood? {
            guard let f = food else { return nil }
            let amount: ServingAmount = f.portions.first.map { .portions(count, name: $0.name) } ?? .mass(count, .gram)
            return try? LoggedFood(food: f, amount: amount, portionIsEstimated: estimated)
        }
    }

    let existing: Meal?
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var drafts: [Draft] = []
    @State private var type: MealType = MealType.suggested(for: Date())
    @State private var time = Date()
    @State private var title = ""
    @State private var water: Double = 0
    @State private var questions: [String] = []
    @State private var entering: Draft?
    @State private var confirming = false
    @State private var error: String?
    @State private var photo: PhotosPickerItem?
    @State private var photoNote: String?
    @State private var identifying = false

    init(existing: Meal?, text: String = "") {
        self.existing = existing
        _text = State(initialValue: text)
        if let m = existing {
            _drafts = State(initialValue: m.items.map { i in
                let count: Double = if case .portions(let c, _) = i.amount { c } else { i.grams }
                return Draft(name: i.food.name, food: i.food, count: count, estimated: i.portionIsEstimated)
            })
            _type = State(initialValue: m.type); _time = State(initialValue: m.eatenAt)
            _title = State(initialValue: m.title); _water = State(initialValue: m.waterMillilitres ?? 0)
        }
    }

    var body: some View {
        Form {
            if existing == nil {
                Section {
                    TextField("e.g. two rotis, dal and rice", text: $text, axis: .vertical).lineLimit(1...4)
                    Button("Add these foods") { read() }.disabled(text.trimmingCharacters(in: .whitespaces).isEmpty)
                    PhotosPicker(selection: $photo, matching: .images) {
                        Label(identifying ? "Looking at the photo…" : "Suggest foods from a photo", systemImage: "camera.viewfinder")
                    }.disabled(identifying)
                    if let photoNote { Text(photoNote).font(.footnote).foregroundStyle(.secondary) }
                } header: { Text("What did you have?") } footer: {
                    Text("Type it, or use the microphone on the keyboard to say it. LYRA lists the foods; you add the amounts. A photo is looked at on this device only and not kept.")
                }
            }
            Section("Foods") {
                ForEach($drafts) { $d in
                    Button { entering = d } label: { draftRow(d) }.buttonStyle(.plain)
                    if d.food != nil {
                        Stepper(value: $d.count, in: stepRange(d), step: d.food?.portions.isEmpty == false ? 0.5 : 10) {
                            Text(amountText(d)).font(.subheadline)
                        }
                        Toggle("Amount is my estimate", isOn: $d.estimated).font(.subheadline)
                    }
                }
                .onDelete { drafts.remove(atOffsets: $0) }
                Button { entering = Draft(name: "") } label: { Label("Add a food", systemImage: "plus") }
                ForEach(questions, id: \.self) { q in Label(q, systemImage: "questionmark.bubble").font(.footnote).foregroundStyle(.secondary) }
            }
            Section("Water") {
                Stepper(water > 0 ? "\(Int(water)) ml" : "None", value: $water, in: 0...FoodValidator.maxWaterPerEntry, step: 250)
            }
            Section {
                Picker("Meal", selection: $type) { ForEach(MealType.allCases) { Text($0.label).tag($0) } }
                DatePicker("Time", selection: $time, in: ...Date())
                TextField("Name (optional)", text: $title)
            }
            if !drafts.isEmpty || water > 0 { Section("Total") { totalsView } }
            if let error { Text(error).foregroundStyle(Theme.urgent) }
            if let existing {
                Section {
                    Button("Delete meal", role: .destructive) {
                        NutritionStore.shared.delete(existing.id)
                        if existing.healthKitSyncVersion != nil { Task { await HealthKitService.shared.deleteWritten(existing.id) } }
                        dismiss()
                    }
                }
            }
        }
        .navigationTitle(existing == nil ? "Log a meal" : "Edit meal")
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) { Button("Save") { confirming = true }.disabled(!canSave) }
        }
        .sheet(item: $entering) { d in
            NavigationStack {
                FoodEntryView(name: d.name) { food, servings in
                    if let i = drafts.firstIndex(where: { $0.id == d.id }) {
                        drafts[i].food = food; drafts[i].name = food.name; drafts[i].count = servings
                    } else {
                        drafts.append(Draft(name: food.name, food: food, count: servings))
                    }
                    questions = drafts.filter { $0.food == nil }.map { "How much \($0.name) did you have?" }
                }
            }
        }
        .onAppear { if !text.isEmpty && drafts.isEmpty { read() } }
        .onChange(of: photo) { _, item in
            guard let item else { return }
            identifying = true
            Task {
                defer { identifying = false; photo = nil }
                guard let data = try? await item.loadTransferable(type: Data.self) else { photoNote = "The photo couldn't be opened."; return }
                let s = await MealPhoto.suggestions(from: data)
                if s.foods.isEmpty {
                    photoNote = s.genericFoodOnly ? "It looks like food, but I can't tell what. Please type it." : "I couldn't recognise food in that photo. Please type it."
                    return
                }
                for name in s.foods where !drafts.contains(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) {
                    let match = NutritionStore.shared.archive.savedFoods.first { $0.name.caseInsensitiveCompare(name) == .orderedSame }
                    drafts.append(Draft(name: name, food: match))
                }
                questions = drafts.filter { $0.food == nil }.map { "How much \($0.name) did you have, and what's in it?" }
                photoNote = "Suggested from the photo: \(s.foods.joined(separator: ", ")). Remove any that are wrong. A photo can't show amounts, so please add them."
            }
        }
        .confirmationDialog("Save this meal?", isPresented: $confirming, titleVisibility: .visible) {
            Button("Save") { save() }
        } message: { Text(summary) }
    }

    private var items: [LoggedFood] { drafts.compactMap(\.item) }
    private var canSave: Bool { (!drafts.isEmpty && drafts.allSatisfy { $0.item != nil }) || (drafts.isEmpty && water > 0) }

    private var summary: String {
        var t = NutrientTotals(); for i in items { t.add(i.nutrients) }
        let range = EnergyRange.of(items)
        let kcal: String = {
            guard let e = t.amounts[.energy] else { return "calories unknown" }
            if let r = range, !r.isExact { return "about \(Int(e.rounded())) kcal (estimate, \(Int(r.low.rounded()))–\(Int(r.high.rounded())))" }
            return "\(Int(e.rounded())) kcal"
        }()
        var text = "\(items.count) food\(items.count == 1 ? "" : "s"), \(kcal)\(water > 0 ? ", \(Int(water)) ml water" : "")."
        if let dup = duplicate {
            text = "A meal with the same foods and amounts was logged at \(dup.eatenAt.formatted(date: .omitted, time: .shortened)). Save it again only if you had it twice.\n\n" + text
        }
        return text
    }

    /// The same meal logged twice within 30 minutes (LYRAKit `possibleDuplicate`).
    private var duplicate: Meal? {
        var m = existing ?? Meal(type: type, eatenAt: time, items: [])
        m.eatenAt = time; m.items = items; m.waterMillilitres = water > 0 ? water : nil
        return NutritionStore.shared.archive.possibleDuplicate(of: m)
    }

    private var totalsView: some View {
        var t = NutrientTotals(); for i in items { t.add(i.nutrients) }
        return VStack(alignment: .leading, spacing: 4) {
            ForEach([Nutrient.energy, .protein, .carbohydrate, .fat]) { n in
                LabeledContent(n.label, value: t.amounts[n].map { "\(t.isLowerBound(n) ? "≥ " : "")\(NutritionView.format($0)) \(n.unit)" } ?? "—")
            }
            if let r = EnergyRange.of(items), !r.isExact {
                LabeledContent("Likely range", value: "\(Int(r.low.rounded()))–\(Int(r.high.rounded())) kcal")
                Text("Estimated amounts or values: the real number is probably in this range.").font(.caption).foregroundStyle(.secondary)
            }
            if items.contains(where: \.isEstimate) { Badge(text: "Estimate", tint: Theme.amber) }
        }
    }

    @ViewBuilder private func draftRow(_ d: Draft) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(d.name.isEmpty ? "New food" : d.name).foregroundStyle(Theme.ink)
                Text(d.food.map { $0.source.label } ?? "Needs values: tap to add").font(.caption)
                    .foregroundStyle(d.food == nil ? Theme.amber : .secondary)
            }
            Spacer()
            if let e = d.item?.nutrients[.energy] { Text("\(Int(e.rounded())) kcal").font(.subheadline) }
            Image(systemName: "chevron.right").font(.footnote).foregroundStyle(.tertiary)
        }
        .contentShape(Rectangle())
    }

    private func stepRange(_ d: Draft) -> ClosedRange<Double> {
        d.food?.portions.isEmpty == false ? 0.5...50 : 5...FoodValidator.maxGramsPerItem
    }
    private func amountText(_ d: Draft) -> String {
        guard let f = d.food else { return "" }
        if let p = f.portions.first { return "\(NutritionView.format(d.count)) × \(p.name) (\(Int((d.count * p.grams).rounded())) g)" }
        return "\(Int(d.count)) g"
    }

    private func read() {
        let p = MealText.parse(text)
        if let t = p.mealType { type = t }
        let saved = NutritionStore.shared.archive.savedFoods
        for item in p.items {
            // A saved food with the same name is offered automatically; the amount still has to be checked.
            let match = saved.first { $0.name.caseInsensitiveCompare(item.name) == .orderedSame }
            var d = Draft(name: item.name, food: match)
            if let q = item.quantity, let m = match { d.count = m.portions.isEmpty ? max(q, 5) : q }
            drafts.append(d)
        }
        questions = drafts.filter { $0.food == nil }.map { "How much \($0.name) did you have, and what's in it?" }
        text = ""
    }

    private func save() {
        var meal = existing ?? Meal(type: type, eatenAt: time, items: [])
        meal.type = type; meal.eatenAt = time; meal.title = title; meal.items = items
        meal.waterMillilitres = water > 0 ? water : nil
        do {
            try NutritionStore.shared.upsert(meal)
            let id = meal.id
            Task {
                if let saved = NutritionStore.shared.meals.first(where: { $0.id == id }), saved.healthKitSyncVersion == nil,
                   let v = await HealthKitService.shared.write(saved) {
                    NutritionStore.shared.markSynced(id, version: v)
                }
            }
            dismiss()
        } catch {
            self.error = Self.message(error)
        }
    }

    static func message(_ e: Error) -> String {
        switch e as? FoodValidationError {
        case .inTheFuture: "The time is in the future."
        case .tooOld: "That's more than 400 days ago."
        case .empty: "Add at least one food or some water."
        case .energyDoesNotMatch: "The calories don't match the protein, carbs and fat. Check for a typo (kJ instead of kcal?)."
        case .negative, .implausible: "One of the values isn't possible. Please check the numbers."
        case .tooMuchWater: "That's more water than one entry allows."
        case nil: "The meal couldn't be saved."
        }
    }
}

/// Values for one food: pick a saved food, scan a package (label or barcode), or type the numbers in.
struct FoodEntryView: View {
    let onDone: (Food, Double) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var servingGrams: Double?
    @State private var servingName = "serving"
    @State private var values: [Nutrient: Double] = [:]
    @State private var fromLabel = false
    @State private var state: FoodState?
    @State private var barcode: String?
    @State private var saveToMyFoods = true
    @State private var scanning: ScanKind?
    @State private var searching = false
    @State private var note: String?
    @State private var error: String?

    enum ScanKind: String, Identifiable { case label, barcode; var id: String { rawValue } }

    init(name: String, onDone: @escaping (Food, Double) -> Void) {
        self.onDone = onDone
        _name = State(initialValue: name)
    }

    private var saved: [Food] {
        let all = NutritionStore.shared.archive.savedFoods
        let fav = NutritionStore.shared.archive.favourites
        let q = name.trimmingCharacters(in: .whitespaces)
        let hits = q.isEmpty ? all : all.filter { $0.name.localizedCaseInsensitiveContains(q) }
        return hits.sorted { fav.contains($0.id) && !fav.contains($1.id) }
    }

    var body: some View {
        Form {
            Section { TextField("Food name", text: $name) }
            if !saved.isEmpty {
                Section("Your foods") {
                    ForEach(saved.prefix(8)) { f in
                        HStack {
                            Button { onDone(f, f.portions.isEmpty ? 100 : 1); dismiss() } label: {
                                VStack(alignment: .leading) {
                                    Text(f.name).foregroundStyle(Theme.ink)
                                    Text([f.source.label, f.state?.label].compactMap { $0 }.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary)
                                }
                            }.buttonStyle(.plain)
                            Spacer()
                            Button { NutritionStore.shared.toggleFavourite(f.id) } label: {
                                Image(systemName: NutritionStore.shared.archive.favourites.contains(f.id) ? "star.fill" : "star")
                            }.buttonStyle(.plain).foregroundStyle(Theme.amber).accessibilityLabel("Favourite")
                        }
                    }
                }
            }
            #if os(iOS)
            if Scanner.isAvailable {
                Section {
                    Button { scanning = .label } label: { Label("Scan a Nutrition Facts label", systemImage: "text.viewfinder") }
                    Button { scanning = .barcode } label: { Label("Scan a barcode", systemImage: "barcode.viewfinder") }
                } footer: { Text("Read on this device. No photo is kept or sent anywhere.") }
            }
            #endif
            if FoodLookup.shared.anyOn {
                Section { Button { searching = true } label: { Label("Search food databases", systemImage: "magnifyingglass") } }
            }
            if let note { Text(note).font(.footnote).foregroundStyle(.secondary) }
            Section {
                TextField("Serving name, e.g. roti, cup, slice", text: $servingName)
                numberField("Serving weight", unit: "g", value: $servingGrams)
            } header: { Text("One serving") } footer: { Text("From the package, or weighed. Needed to scale the values to what you ate.") }
            Section {
                ForEach([Nutrient.energy, .protein, .carbohydrate, .fat, .sugar, .fibre, .sodium]) { n in
                    numberField(n.label, unit: n.unit, value: Binding(get: { values[n] }, set: { values[n] = $0 }))
                }
                Toggle("These numbers are from the package label", isOn: $fromLabel)
                Picker("Values are for the food", selection: $state) {
                    Text("Not stated").tag(FoodState?.none)
                    ForEach(FoodState.allCases, id: \.self) { Text($0.label).tag(FoodState?.some($0)) }
                }
            } header: { Text("Per serving") } footer: { Text("Leave a field empty if you don't know it; LYRA shows it as unknown rather than zero.") }
            Section { Toggle("Save to your foods", isOn: $saveToMyFoods) }
            if let error { Text(error).foregroundStyle(Theme.urgent) }
        }
        .navigationTitle("Food")
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) { Button("Use") { finish() }.disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || servingGrams == nil || values[.energy] == nil) }
        }
        #if os(iOS)
        .sheet(isPresented: $searching) {
            NavigationStack {
                FoodSearchView { f in searching = false; use(f) }
                    .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { searching = false } } }
            }
        }
        .sheet(item: $scanning) { kind in
            Scanner(kind: kind) { result in
                scanning = nil
                switch result {
                case .text(let lines): apply(LabelReader.read(lines))
                case .barcode(let code): lookUp(code)
                }
            }
            .ignoresSafeArea()
        }
        #endif
    }

    private func numberField(_ title: String, unit: String, value: Binding<Double?>) -> some View {
        LabeledContent(title) {
            HStack {
                TextField("—", value: value, format: .number).multilineTextAlignment(.trailing)
                    #if os(iOS)
                    .keyboardType(.decimalPad)
                    #endif
                Text(unit).foregroundStyle(.secondary)
            }
        }
    }

    private func apply(_ r: LabelReading) {
        guard r.foundAnything else { note = "No Nutrition Facts were found. Try again with the table filling the frame, or type the values."; return }
        values = r.perServing.values
        if let g = r.servingGrams { servingGrams = g }
        if let d = r.servingDescription { servingName = d.replacingOccurrences(of: "per ", with: "").replacingOccurrences(of: "serving size ", with: "") }
        fromLabel = true
        state = .asSold
        note = r.servingGrams == nil && r.servingMillilitres != nil
            ? "Read from the label. The serving is in ml: enter its weight in grams (for most drinks, about the same number). Please check every value."
            : "Read from the label. Please check every value before using it."
    }

    private func lookUp(_ code: String) {
        barcode = code
        if let f = NutritionStore.shared.archive.savedFoods.first(where: { $0.barcode == code }) {
            onDone(f, f.portions.isEmpty ? 100 : 1); dismiss(); return
        }
        let offline = "This barcode isn't in your foods yet. Scan the label or type the values once and LYRA will remember it."
        guard FoodLookup.shared.consent.allows(.openFoodFacts) else { note = offline; return }
        note = "Looking up the barcode in Open Food Facts…"
        Task {
            do {
                var f = try await FoodLookup.shared.product(barcode: code)
                f.barcode = code
                note = nil
                use(f)
            } catch {
                note = FoodLookup.message(error) + " " + offline
            }
        }
    }

    /// A database food is used as published (values per 100 g, source attached) and remembered in your foods.
    private func use(_ f: Food) {
        try? NutritionStore.shared.save(food: f)
        onDone(f, f.portions.isEmpty ? 100 : 1)
        dismiss()
    }

    private func finish() {
        guard let g = servingGrams, g > 0 else { return }
        let per100 = NutrientAmounts(values.mapValues { $0 * 100 / g })
        let id = "user:\(UUID().uuidString.lowercased())"
        let food = Food(id: id, name: name.trimmingCharacters(in: .whitespaces), per100g: per100,
                        portions: [Portion(name: servingName.trimmingCharacters(in: .whitespaces).ifEmpty("serving"), grams: g)],
                        source: fromLabel ? .label : .manual, barcode: barcode, state: state)
        do {
            try FoodValidator.check(food)
            if saveToMyFoods { try NutritionStore.shared.save(food: food) }
            onDone(food, 1)
            dismiss()
        } catch { self.error = LogMealView.message(error) }
    }
}

#if os(iOS)
/// VisionKit's live scanner for text (labels) or barcodes. Runs on the device; frames are not stored.
struct Scanner: UIViewControllerRepresentable {
    enum Result { case text([String]), barcode(String) }
    let kind: FoodEntryView.ScanKind
    let onResult: (Result) -> Void

    static var isAvailable: Bool { DataScannerViewController.isSupported && DataScannerViewController.isAvailable }

    func makeUIViewController(context: Context) -> DataScannerViewController {
        let types: Set<DataScannerViewController.RecognizedDataType> = kind == .label ? [.text()] : [.barcode(symbologies: [.ean13, .ean8, .upce, .code128])]
        let vc = DataScannerViewController(recognizedDataTypes: types, qualityLevel: .accurate, isHighlightingEnabled: true)
        vc.delegate = context.coordinator
        context.coordinator.vc = vc
        if kind == .label {
            let button = UIButton(configuration: .filled(), primaryAction: UIAction(title: "Read label") { _ in context.coordinator.readLabel() })
            button.translatesAutoresizingMaskIntoConstraints = false
            vc.view.addSubview(button)
            NSLayoutConstraint.activate([button.centerXAnchor.constraint(equalTo: vc.view.centerXAnchor),
                                         button.bottomAnchor.constraint(equalTo: vc.view.safeAreaLayoutGuide.bottomAnchor, constant: -24)])
        }
        try? vc.startScanning()
        return vc
    }

    func updateUIViewController(_ vc: DataScannerViewController, context: Context) {}
    static func dismantleUIViewController(_ vc: DataScannerViewController, coordinator: Coordinator) { vc.stopScanning() }
    func makeCoordinator() -> Coordinator { Coordinator(onResult: onResult) }

    @MainActor final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        let onResult: (Result) -> Void
        weak var vc: DataScannerViewController?
        private var done = false
        private var current: [RecognizedItem] = []
        init(onResult: @escaping (Result) -> Void) { self.onResult = onResult }

        func readLabel() {
            guard !done else { return }
            let lines = current.compactMap { if case .text(let t) = $0 { t.transcript } else { nil } }
                .flatMap { $0.components(separatedBy: .newlines) }
            done = true
            onResult(.text(lines))
        }

        func dataScanner(_ s: DataScannerViewController, didUpdate updated: [RecognizedItem], allItems: [RecognizedItem]) { current = allItems }
        func dataScanner(_ s: DataScannerViewController, didRemove removed: [RecognizedItem], allItems: [RecognizedItem]) { current = allItems }

        func dataScanner(_ s: DataScannerViewController, didAdd added: [RecognizedItem], allItems: [RecognizedItem]) {
            current = allItems
            guard !done else { return }
            for i in added { if case .barcode(let b) = i, let v = b.payloadStringValue, v.allSatisfy(\.isNumber) { done = true; onResult(.barcode(v)); return } }
        }
    }
}
#endif
