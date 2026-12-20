import LYRAKit
import SwiftUI
#if os(iOS)
import UIKit
import VisionKit
#endif

// The four food screens of the final design: Scan barcode → Review product, Scan meal → Review meal.
// Nothing is invented: a product comes from your saved foods or Open Food Facts (with its source shown), every
// value can be corrected against the package label, and a photo only suggests foods. Portions from a photo are
// marked as estimates until you enter a measured weight.

/// Thumbnails of meals photographed in LYRA, kept on this iPhone only (complete file protection).
enum MealPhotoStore {
    static func url(_ id: UUID) -> URL { URL.applicationSupportDirectory.appending(path: "LYRA/meal-photos/\(id.uuidString).jpg") }
    static func save(_ data: Data, for id: UUID) {
        #if os(iOS)
        guard let ui = UIImage(data: data), let jpg = ui.preparingThumbnail(of: CGSize(width: 480, height: 480 * ui.size.height / max(ui.size.width, 1)))?.jpegData(compressionQuality: 0.8) else { return }
        try? FileManager.default.createDirectory(at: url(id).deletingLastPathComponent(), withIntermediateDirectories: true)
        try? jpg.write(to: url(id), options: [.atomic, .completeFileProtection])
        #endif
    }
    static func image(for id: UUID) -> Image? {
        #if os(iOS)
        guard let d = try? Data(contentsOf: url(id)), let ui = UIImage(data: d) else { return nil }
        return Image(uiImage: ui)
        #else
        return nil
        #endif
    }
}

private struct ScanModeSwitch: View {
    var barcode: Bool
    var body: some View {
        HStack(spacing: 0) {
            mode("Barcode", "barcode", on: barcode) { if !barcode { swap(to: .barcode) } }
            mode("Meal photo", "photo", on: !barcode) { if barcode { swap(to: .meal) } }
        }
        .padding(3).background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.card))
    }
    @Environment(\.dismiss) private var dismiss
    @Environment(ScanSwitcher.self) private var switcher
    private func swap(to r: ScanRoute) { switcher.route = r }
    private func mode(_ t: String, _ s: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(t, systemImage: s).font(.system(size: 15)).foregroundStyle(on ? .white : Theme.ink)
                .frame(maxWidth: .infinity, minHeight: 38)
                .background { if on { RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.accent) } }
        }
        .buttonStyle(.plain)
    }
}

/// Lets the two scan screens switch to each other in place.
@MainActor @Observable final class ScanSwitcher { var route: ScanRoute = .barcode }

struct ScanBarcodeScreen: View {
    @State private var switcher = ScanSwitcher()
    var body: some View {
        Group {
            if switcher.route == .barcode { BarcodePart() } else { MealPart() }
        }
        .environment(switcher)
    }
}

struct ScanMealScreen: View {
    @State private var switcher = { let s = ScanSwitcher(); s.route = .meal; return s }()
    var body: some View {
        Group {
            if switcher.route == .barcode { BarcodePart() } else { MealPart() }
        }
        .environment(switcher)
    }
}

// MARK: - Barcode

private struct BarcodePart: View {
    @Environment(\.dismiss) private var dismiss
    @State private var lookup = FoodLookup.shared
    @State private var found: Food?
    @State private var message: String?
    @State private var busy = false
    @State private var searching = false
    @State private var torch = false
    @State private var scanKey = UUID()

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            StoneHeader(back: { dismiss() })
            HStack(alignment: .top) {
                StoneTitle(text: "Scan barcode", subtitle: "Align barcode in the frame.")
                #if os(iOS)
                Button { torch.toggle(); Torch.set(torch) } label: {
                    Image(systemName: torch ? "bolt.fill" : "bolt").frame(width: 40, height: 40).background(Circle().fill(Theme.card))
                }
                .foregroundStyle(Theme.ink).accessibilityLabel(torch ? "Turn off light" : "Turn on light")
                #endif
            }
            ZStack {
                #if os(iOS)
                if Scanner.isAvailable {
                    Scanner(kind: .barcode) { r in if case .barcode(let code) = r { lookUp(code) } }.id(scanKey)
                } else { unavailable }
                #else
                unavailable
                #endif
                ScanCorners().frame(width: 200, height: 120)
                if busy { ProgressView().controlSize(.large).tint(.white) }
            }
            .frame(height: 360).clipShape(RoundedRectangle(cornerRadius: 4))
            if let msg = message {
                Text(msg).font(.callout).foregroundStyle(Theme.ink)
                if !lookup.consent.allows(.openFoodFacts) {
                    StoneSecondaryButton(title: "Allow Open Food Facts lookups", symbol: "network") {
                        lookup.set(.openFoodFacts, on: true); message = "Open Food Facts is on. Scan the barcode again."; scanKey = UUID()
                    }
                }
                StoneSecondaryButton(title: "Scan again", symbol: "arrow.clockwise") { message = nil; scanKey = UUID() }
            }
            ScanModeSwitch(barcode: true)
            StoneSecondaryButton(title: "Search manually", symbol: "magnifyingglass") { searching = true }
        }
        .padding(.horizontal, 20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Theme.background.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .navigationDestination(item: $found) { ReviewProductScreen(food: $0, done: { dismiss() }) }
        .sheet(isPresented: $searching) {
            NavigationStack { FoodSearchView { f in searching = false; found = f }
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { searching = false } } } }
        }
        .onDisappear { Torch.set(false) }
    }

    private var unavailable: some View {
        Text("The camera scanner isn't available here. Use Search manually.").font(.callout).foregroundStyle(.white)
            .frame(maxWidth: .infinity, maxHeight: .infinity).background(Theme.ink.opacity(0.85))
    }

    private func lookUp(_ code: String) {
        if let f = NutritionStore.shared.archive.savedFoods.first(where: { $0.barcode == code }) { found = f; return }
        guard lookup.consent.allows(.openFoodFacts) else {
            message = "Barcode \(code) isn't in your saved foods. Looking it up sends only the barcode number to Open Food Facts, a free public database."
            return
        }
        busy = true
        Task {
            defer { busy = false }
            do { var f = try await lookup.product(barcode: code); f.barcode = code; found = f }
            catch FoodSourceError.notFound { message = "Barcode \(code) isn't in Open Food Facts. Use Search manually, or log it from the package label." }
            catch { message = FoodLookup.message(error) }
        }
    }
}

struct ScanCorners: View {
    var body: some View {
        GeometryReader { g in
            Path { p in
                let w = g.size.width, h = g.size.height, l: CGFloat = 26
                for (x, y, dx, dy) in [(0.0, 0.0, 1.0, 1.0), (w, 0, -1, 1), (0, h, 1, -1), (w, h, -1, -1)] {
                    p.move(to: CGPoint(x: x, y: y + dy * l)); p.addLine(to: CGPoint(x: x, y: y)); p.addLine(to: CGPoint(x: x + dx * l, y: y))
                }
            }
            .stroke(.white, style: StrokeStyle(lineWidth: 4, lineCap: .round))
        }
        .accessibilityHidden(true)
    }
}

#if os(iOS)
import AVFoundation
enum Torch {
    static func set(_ on: Bool) {
        guard let d = AVCaptureDevice.default(for: .video), d.hasTorch, (try? d.lockForConfiguration()) != nil else { return }
        d.torchMode = on ? .on : .off; d.unlockForConfiguration()
    }
}
#else
enum Torch { static func set(_ on: Bool) {} }
#endif

extension Food: Hashable { public func hash(into h: inout Hasher) { h.combine(id) } }

/// Review product: the match and its source, serving size and quantity, and per-100 g values you can correct
/// against the package label before logging.
struct ReviewProductScreen: View {
    @State var food: Food
    var done: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var servingGrams: Double = 100
    @State private var quantity = 1
    @State private var error: String?

    private var sourceText: String {
        switch food.source {
        case .database(let name, _): "\(name) match"
        case .label: "From the package label"
        case .manual: "Entered by you"
        case .estimate: "Estimate"
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                StoneHeader(back: { dismiss() })
                StoneTitle(text: "Review product")
                HStack(spacing: 16) {
                    Image(systemName: "shippingbox").font(.system(size: 34, weight: .ultraLight)).frame(width: 110, height: 110)
                        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.control))
                    VStack(alignment: .leading, spacing: 6) {
                        Text(food.name).font(.system(size: 19, weight: .medium)).fixedSize(horizontal: false, vertical: true)
                        Text(sourceText).font(.system(size: 14)).foregroundStyle(Theme.accent)
                        Label("Compare with package label.", systemImage: "info.circle").font(.system(size: 13))
                    }
                }
                .foregroundStyle(Theme.ink).padding(10).background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.card))
                HStack {
                    Text("Serving size").font(.system(size: 16))
                    Spacer()
                    Menu {
                        Button("100 g") { servingGrams = 100 }
                        ForEach(food.portions, id: \.self) { p in Button("\(p.name) (\(Int(p.grams)) g)") { servingGrams = p.grams } }
                    } label: {
                        HStack { Text("\(servingGrams.formatted(.number.precision(.fractionLength(0...1)))) g"); Image(systemName: "chevron.down").font(.caption) }
                            .padding(.horizontal, 14).frame(height: 36).background(RoundedRectangle(cornerRadius: 10).strokeBorder(Theme.ink.opacity(0.15)))
                    }
                }
                HStack {
                    Text("Quantity").font(.system(size: 16))
                    Spacer()
                    Button { quantity = max(1, quantity - 1) } label: { Image(systemName: "minus").frame(width: 40, height: 36) }.accessibilityLabel("Less")
                    Text("\(quantity)").frame(width: 40)
                    Button { quantity += 1 } label: { Image(systemName: "plus").frame(width: 40, height: 36) }.accessibilityLabel("More")
                }
                .foregroundStyle(Theme.ink)
                Text("Nutrition ").font(.system(size: 21, design: .serif)) + Text("(per 100 g)").font(.system(size: 15))
                ForEach([Nutrient.energy, .protein, .carbohydrate, .fat, .sugar, .fibre, .sodium], id: \.self) { n in
                    HStack {
                        Text(n.label).font(.system(size: 16))
                        Spacer()
                        TextField("–", value: Binding(get: { food.per100g[n] }, set: { food.per100g[n] = $0; food.source = .label }), format: .number.precision(.fractionLength(0...1)))
                            .keyboardTypeDecimal().multilineTextAlignment(.center).frame(width: 90, height: 34)
                            .background(RoundedRectangle(cornerRadius: 8).fill(Theme.card))
                        Text(n == .energy ? "kcal" : n == .sodium ? "mg" : "g").font(.system(size: 14)).frame(width: 34, alignment: .leading)
                    }
                    .foregroundStyle(Theme.ink)
                }
                Text("Missing values stay blank; LYRA never fills them in. Editing a value marks it as read from the label.")
                    .font(.caption).foregroundStyle(Theme.muted)
                if let e = error { Text(e).font(.callout).foregroundStyle(Theme.urgent) }
                StonePrimaryButton(title: "Log food") { log() }.disabled(food.per100g[.energy] == nil)
            }
            .padding(.horizontal, 20).padding(.bottom, 24)
        }
        .background(Theme.background.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
    }

    private func log() {
        do {
            try NutritionStore.shared.save(food: food)
            let item = try LoggedFood(food: food, amount: .mass(servingGrams * Double(quantity), .gram), portionIsEstimated: false)
            try NutritionStore.shared.upsert(Meal(type: .suggested(for: Date()), eatenAt: Date(), title: food.name, items: [item]))
            done()
        } catch { self.error = "Couldn't log this food: \(error.localizedDescription)" }
    }
}

// MARK: - Meal photo

/// One ingredient of a photographed meal: its matched food and weight, and whether the weight was measured.
struct MealIngredient: Identifiable, Equatable {
    var id = UUID(); var name: String; var food: Food?; var grams: Double; var measured = false; var matchedAutomatically = false
}

private struct MealPart: View {
    @Environment(\.dismiss) private var dismiss
    @State private var photoData: Data?
    @State private var capturing = false
    @State private var picking = false
    @State private var analysing = false
    @State private var ingredients: [MealIngredient]?
    @State private var note: String?
    @State private var pending: Data?
    @State private var lookup = FoodLookup.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            StoneHeader(back: { dismiss() })
            StoneTitle(text: "Scan meal", subtitle: "Fit your whole plate in the frame.")
            ZStack {
                Rectangle().fill(Theme.ink.opacity(0.85))
                #if os(iOS)
                if let photoData, let ui = UIImage(data: photoData) { Image(uiImage: ui).resizable().scaledToFill() }
                else { Image(systemName: "camera").font(.system(size: 40, weight: .ultraLight)).foregroundStyle(.white.opacity(0.7)) }
                #endif
                ScanCorners().padding(30)
                if analysing { ProgressView().controlSize(.large).tint(.white) }
            }
            .frame(height: 360).clipped()
            if let n = note { Text(n).font(.callout).foregroundStyle(Theme.ink) }
            if !lookup.consent.allows(.canadianNutrientFile) {
                StoneSecondaryButton(title: "Fill in nutrition automatically", symbol: "leaf", outlined: true) { lookup.set(.canadianNutrientFile, on: true) }
                Text("Matches recognised foods to Health Canada's Canadian Nutrient File (free). Only food names are looked up; the photo stays on this iPhone.")
                    .font(.caption).foregroundStyle(Theme.muted)
            }
            HStack {
                Button { picking = true } label: {
                    Image(systemName: "photo").font(.system(size: 20)).frame(width: 52, height: 46).background(RoundedRectangle(cornerRadius: 10).fill(Theme.card))
                }
                .foregroundStyle(Theme.ink).accessibilityLabel("Choose from Photos")
                Spacer()
                Button { capturing = true } label: {
                    Circle().fill(Theme.accent).frame(width: 58, height: 58).overlay(Circle().strokeBorder(Theme.background, lineWidth: 3).padding(3))
                }
                .accessibilityLabel("Take photo")
                Spacer()
                Color.clear.frame(width: 52, height: 46)
            }
            ScanModeSwitch(barcode: false)
        }
        .padding(.horizontal, 20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Theme.background.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        #if os(iOS)
        // Analyse only after the camera has fully closed: pushing Review while the cover is still dismissing is dropped.
        .fullScreenCover(isPresented: $capturing, onDismiss: { if let d = pending { pending = nil; analyse(d) } }) {
            CameraCapture { d in pending = d; capturing = false }.ignoresSafeArea()
        }
        #endif
        .photosPickerCompat(isPresented: $picking) { d in analyse(d) }
        .navigationDestination(item: Binding(get: { ingredients.map { IngredientsBox(items: $0) } }, set: { ingredients = $0?.items })) { box in
            ReviewMealScreen(photo: photoData, ingredients: box.items, done: { dismiss() })
        }
    }

    private func analyse(_ data: Data) {
        photoData = data; analysing = true; note = nil
        Task {
            let s = await MealPhoto.suggestions(from: data)
            if s.isEmpty {
                analysing = false
                note = "The on-device model didn't recognise a meal. Try brighter light and the whole plate in frame, or choose a photo."
                return
            }
            let cnfOn = lookup.consent.allows(.canadianNutrientFile)
            if cnfOn { await lookup.prepareCNF() }
            var list: [MealIngredient] = []
            for name in s.foods.prefix(4) {
                if let saved = NutritionStore.shared.archive.savedFoods.first(where: { $0.name.localizedCaseInsensitiveContains(name) }) {
                    list.append(MealIngredient(name: name.capitalized, food: saved, grams: saved.portions.first?.grams ?? 100, matchedAutomatically: true))
                } else if cnfOn, let e = Self.cnfEntry(for: name, in: lookup.cnfList), let f = try? await lookup.cnfFood(e) {
                    list.append(MealIngredient(name: name.capitalized, food: f, grams: f.portions.first?.grams ?? 100, matchedAutomatically: true))
                } else {
                    list.append(MealIngredient(name: name.capitalized, food: nil, grams: 100))
                }
            }
            analysing = false
            if s.foods.isEmpty { note = "Food found, but nothing specific was recognised. Add the ingredients yourself." }
            ingredients = list
        }
    }

    /// Hand-checked links from the photo recogniser's labels to one Canadian Nutrient File food (code), checked
    /// against Health Canada's list on 2026-12-20. Labels without a fair single match (curry, salad, sandwich, steak,
    /// soup, naan, samosa, biryani, shawarma, fries…) are left out on purpose: they stay "Choose food" rather than
    /// borrow another food's nutrients.
    static let cnfCodes: [String: Int] = [
        "apple": 1696, "banana": 1704, "bagel": 3671, "broccoli": 2374, "burrito": 6254, "cake": 3759,
        "carrot": 2380, "cheese": 119, "cheesecake": 3800, "croissant": 3882, "donut": 3897,
        "fried egg": 129, "scrambled eggs": 133, "omelet": 133, "fried chicken": 603, "grilled chicken": 842,
        "hamburger": 4634, "hot dog": 4644, "hotdog": 4644, "ice cream": 4163, "muffin": 3916, "oatmeal": 1440,
        "orange": 1722, "oranges": 1722, "pancake": 3935, "pizza": 6425, "rice": 4523, "salmon": 3156,
        "spaghetti": 4464, "pasta": 4464, "strawberry": 1749, "sushi": 6764, "waffle": 4000, "yogurt": 6961,
        "grape": 1573, "lettuce": 2398, "coffee": 2873, "white bread": 4066, "bread": 4066, "falafel": 3339,
        "hummus": 3338, "dumpling": 6607, "tomato": 2460, "potato": 2478,
    ]

    static func cnfEntry(for label: String, in list: [FoodSources.CNFEntry]) -> FoodSources.CNFEntry? {
        let key = label.lowercased().replacingOccurrences(of: "_", with: " ").trimmingCharacters(in: .whitespaces)
        guard let code = cnfCodes[key] else { return nil }
        return list.first { $0.code == code }
    }
}

struct IngredientsBox: Hashable { var items: [MealIngredient]; static func == (a: Self, b: Self) -> Bool { a.items.map(\.id) == b.items.map(\.id) }
    func hash(into h: inout Hasher) { h.combine(items.map(\.id)) } }

extension View {
    @ViewBuilder func photosPickerCompat(isPresented: Binding<Bool>, onPick: @escaping (Data) -> Void) -> some View {
        modifier(PhotoPickModifier(isPresented: isPresented, onPick: onPick))
    }
}

import PhotosUI
private struct PhotoPickModifier: ViewModifier {
    @Binding var isPresented: Bool
    var onPick: (Data) -> Void
    @State private var item: PhotosPickerItem?
    func body(content: Content) -> some View {
        content.photosPicker(isPresented: $isPresented, selection: $item, matching: .images)
            .onChange(of: item) { _, i in Task { if let d = try? await i?.loadTransferable(type: Data.self) { onPick(d) }; item = nil } }
    }
}

#if os(iOS)
/// The system camera, photo only. The photo stays in memory until the meal is logged.
struct CameraCapture: UIViewControllerRepresentable {
    var onDone: (Data?) -> Void
    func makeUIViewController(context: Context) -> UIImagePickerController {
        let p = UIImagePickerController()
        p.sourceType = UIImagePickerController.isSourceTypeAvailable(.camera) ? .camera : .photoLibrary
        p.delegate = context.coordinator
        return p
    }
    func updateUIViewController(_ vc: UIImagePickerController, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(onDone: onDone) }
    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let onDone: (Data?) -> Void
        init(onDone: @escaping (Data?) -> Void) { self.onDone = onDone }
        func imagePickerController(_ p: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            onDone((info[.originalImage] as? UIImage)?.jpegData(compressionQuality: 0.85))
        }
        func imagePickerControllerDidCancel(_ p: UIImagePickerController) { onDone(nil) }
    }
}
#endif

/// Review meal: the photo, a clear "estimate" badge, each ingredient with its weight and what still needs checking,
/// the estimated total, and editing before anything is logged.
struct ReviewMealScreen: View {
    var photo: Data?
    @State var ingredients: [MealIngredient]
    var done: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var editing: MealIngredient?
    @State private var error: String?

    private var totals: NutrientAmounts {
        var t = NutrientAmounts(); for i in ingredients { if let f = i.food { t = t.plus(f.nutrients(grams: i.grams)) } }; return t
    }
    private var allMeasured: Bool { !ingredients.isEmpty && ingredients.allSatisfy { $0.measured && $0.food != nil } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                StoneHeader(back: { dismiss() })
                StoneTitle(text: "Review meal")
                HStack(alignment: .top, spacing: 14) {
                    #if os(iOS)
                    if let photo, let ui = UIImage(data: photo) {
                        Image(uiImage: ui).resizable().scaledToFill().frame(width: 104, height: 104).clipShape(RoundedRectangle(cornerRadius: 12))
                    }
                    #endif
                    VStack(alignment: .leading, spacing: 8) {
                        Text(allMeasured ? "Measured · ready to log" : "Photo estimate · needs review").font(.system(size: 14, weight: .medium))
                            .padding(.horizontal, 10).padding(.vertical, 5)
                            .background(RoundedRectangle(cornerRadius: 6).fill(allMeasured ? Theme.tealSoft : Color(red: 0.96, green: 0.86, blue: 0.70)))
                        Text("Add oils, sauces or ingredients not visible.").font(.system(size: 14))
                    }
                }
                .foregroundStyle(Theme.ink)
                StoneCard {
                    ForEach(Array(ingredients.enumerated()), id: \.element.id) { i, ing in
                        if i > 0 { StoneDivider() }
                        Button { editing = ing } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(ing.food?.name ?? ing.name).font(.system(size: 17))
                                    Text("\(Int(ing.grams.rounded())) g\(ing.measured ? " · measured" : "")").font(.system(size: 14))
                                }
                                Spacer()
                                Text(status(ing)).font(.system(size: 14))
                                Image(systemName: "chevron.right").font(.system(size: 13))
                            }
                            .foregroundStyle(Theme.ink).padding(.horizontal, 14).padding(.vertical, 10).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                    if ingredients.isEmpty { Text("No ingredients yet.").font(.callout).foregroundStyle(Theme.muted).padding(14) }
                }
                HStack {
                    Text("Nutrition ").font(.system(size: 21, design: .serif)) + Text(allMeasured ? "(total)" : "(estimated total)").font(.system(size: 15))
                    Spacer()
                    if !allMeasured { Text("Estimated").font(.system(size: 13)).padding(.horizontal, 10).padding(.vertical, 4).background(Capsule().fill(Theme.card)) }
                }
                .foregroundStyle(Theme.ink)
                HStack(spacing: 0) {
                    cell("\(Int((totals[.energy] ?? 0).rounded())) kcal", "Calories"); cell(g(totals[.protein]), "Protein")
                    cell(g(totals[.carbohydrate]), "Carbs"); cell(g(totals[.fat]), "Fat")
                }
                if ingredients.contains(where: { $0.food == nil }) {
                    Text("Ingredients without a chosen food aren't counted. Tap one to choose its food.").font(.caption).foregroundStyle(Theme.muted)
                }
                if let e = error { Text(e).font(.callout).foregroundStyle(Theme.urgent) }
                StoneSecondaryButton(title: "Add ingredient", symbol: "plus") { let n = MealIngredient(name: "Ingredient", grams: 100); ingredients.append(n); editing = n }
                StonePrimaryButton(title: "Confirm & log") { log() }.disabled(!ingredients.contains { $0.food != nil })
            }
            .padding(.horizontal, 20).padding(.bottom, 24)
        }
        .background(Theme.background.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .sheet(item: $editing) { ing in
            IngredientEditor(ingredient: ing) { updated in
                if let updated, let i = ingredients.firstIndex(where: { $0.id == updated.id }) { ingredients[i] = updated }
                else if updated == nil { ingredients.removeAll { $0.id == ing.id } }
                editing = nil
            }
        }
    }

    private func status(_ i: MealIngredient) -> String {
        if i.food == nil { return "Choose food" }
        if !i.measured { return "Check portion" }
        return i.matchedAutomatically ? "Likely match" : "Confirmed"
    }
    private func g(_ v: Double?) -> String { "\((v ?? 0).formatted(.number.precision(.fractionLength(1)))) g" }
    private func cell(_ v: String, _ t: String) -> some View {
        VStack(spacing: 3) { Text(v).font(.system(size: 17, weight: .medium)); Text(t).font(.system(size: 13)) }.foregroundStyle(Theme.ink).frame(maxWidth: .infinity)
    }
    private func log() {
        do {
            let items = try ingredients.compactMap { i -> LoggedFood? in
                guard let f = i.food else { return nil }
                return try LoggedFood(food: f, amount: .mass(i.grams, .gram), portionIsEstimated: !i.measured)
            }
            let meal = Meal(type: .suggested(for: Date()), eatenAt: Date(), title: items.map(\.food.name).joined(separator: ", "), items: items)
            try NutritionStore.shared.upsert(meal)
            if let photo { MealPhotoStore.save(photo, for: meal.id) }
            done()
        } catch { self.error = "Couldn't log this meal: \(error.localizedDescription)" }
    }
}

private struct IngredientEditor: View {
    @State var ingredient: MealIngredient
    var onDone: (MealIngredient?) -> Void
    @State private var searching = false
    var body: some View {
        NavigationStack {
            Form {
                Section("Food") {
                    Button { searching = true } label: {
                        HStack { Text(ingredient.food?.name ?? "Choose food for “\(ingredient.name)”"); Spacer(); Image(systemName: "magnifyingglass") }
                    }
                    if let f = ingredient.food { Text("Source: \(f.source.label)").font(.caption).foregroundStyle(.secondary) }
                }
                Section {
                    HStack {
                        TextField("Weight", value: $ingredient.grams, format: .number.precision(.fractionLength(0...1))).keyboardTypeDecimal()
                        Text("g").foregroundStyle(.secondary)
                    }
                    Toggle("Weighed on a scale", isOn: $ingredient.measured)
                } header: { Text("Portion") } footer: {
                    Text(ingredient.measured ? "Logged as a measured weight." : "Logged as an estimate until you weigh it.")
                }
                Section { Button("Remove ingredient", role: .destructive) { onDone(nil) } }
            }
            .navigationTitle(ingredient.name)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { onDone(ingredient) } }
                ToolbarItem(placement: .confirmationAction) { Button("Done") { onDone(ingredient) } }
            }
            .sheet(isPresented: $searching) {
                NavigationStack { FoodSearchView { f in searching = false; ingredient.food = f; ingredient.matchedAutomatically = false }
                    .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { searching = false } } } }
            }
        }
    }
}
