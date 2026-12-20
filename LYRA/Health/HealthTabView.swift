import Charts
import LYRAKit
import Observation
import SwiftUI

// Health tab: Training and Nutrition kept separate, as in the final design.

struct HealthTabView: View {
    enum Part: Hashable { case training, nutrition }
    @AppStorage("health.part") private var partRaw = "training"
    var body: some View {
        let part = Binding<Part>(get: { partRaw == "nutrition" ? .nutrition : .training }, set: { partRaw = $0 == .nutrition ? "nutrition" : "training" })
        StonePage {
            StoneTitle(text: "Health")
            StoneSegments(items: [(Part.training, "Training"), (.nutrition, "Nutrition")], selection: part)
            if part.wrappedValue == .training { TrainingPart() } else { NutritionPart() }
        }
    }
}

// MARK: - Training model

struct Exercise: Codable, Identifiable, Equatable, Hashable { var id = UUID(); var name: String; var sets = 3; var reps = 10; var weightKg: Double? }
struct Routine: Codable, Identifiable, Equatable { var id = UUID(); var name: String; var exercises: [Exercise]
    var estimatedMinutes: Int { max(10, exercises.reduce(0) { $0 + $1.sets * 3 }) }
}
struct LoggedSet: Codable, Equatable, Identifiable { var id = UUID(); var exercise: String; var reps: Int; var weightKg: Double? }
struct WorkoutSession: Codable, Identifiable, Equatable { var id = UUID(); var routine: String; var start: Date; var end: Date; var sets: [LoggedSet]
    var volumeKg: Double { sets.reduce(0) { $0 + Double($1.reps) * ($1.weightKg ?? 0) } }
}

/// Routines and logged workouts, on this device only (complete file protection).
@MainActor @Observable
final class TrainingStore {
    static let shared = TrainingStore()
    private(set) var routines: [Routine] = []
    private(set) var sessions: [WorkoutSession] = []
    private struct File: Codable { var routines: [Routine]; var sessions: [WorkoutSession] }
    private var url: URL { URL.applicationSupportDirectory.appending(path: "LYRA/training.json") }
    private init() {
        if let d = try? Data(contentsOf: url), let f = try? JSONDecoder().decode(File.self, from: d) { routines = f.routines; sessions = f.sessions }
    }
    func save(_ r: Routine) { if let i = routines.firstIndex(where: { $0.id == r.id }) { routines[i] = r } else { routines.append(r) }; persist() }
    func remove(_ r: Routine) { routines.removeAll { $0.id == r.id }; persist() }
    func log(_ s: WorkoutSession) { sessions.insert(s, at: 0); persist() }
    func removeSession(_ s: WorkoutSession) { sessions.removeAll { $0.id == s.id }; persist() }
    /// The best set (heaviest weight, then most reps) logged for an exercise, for progress.
    func best(_ exercise: String) -> LoggedSet? {
        sessions.flatMap(\.sets).filter { $0.exercise == exercise }.max { ($0.weightKg ?? 0, $0.reps) < ($1.weightKg ?? 0, $1.reps) }
    }
    private func persist() {
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard let d = try? JSONEncoder().encode(File(routines: routines, sessions: sessions)) else { return }
        #if os(iOS)
        try? d.write(to: url, options: [.atomic, .completeFileProtection])
        #else
        try? d.write(to: url, options: .atomic)
        #endif
    }
}

// MARK: - Training

private struct TrainingPart: View {
    @State private var store = TrainingStore.shared
    @Environment(HealthKitService.self) private var health
    @State private var editing: Routine?
    @State private var active: Routine?
    @State private var selected: UUID?

    private var routine: Routine? { store.routines.first { $0.id == selected } ?? store.routines.first }

    /// Minutes of exercise per day this week: Apple Health workouts when connected, plus workouts logged in LYRA.
    private var week: [(String, Double)] {
        let cal = Calendar.current
        let start = cal.dateInterval(of: .weekOfYear, for: Date())!.start
        return (0..<7).map { i in
            let d = cal.date(byAdding: .day, value: i, to: start)!
            let hk = health.workouts.filter { cal.isDate($0.start, inSameDayAs: d) && $0.sourceName != "LYRA" }.reduce(0) { $0 + $1.end.timeIntervalSince($1.start) / 60 }
            let own = store.sessions.filter { cal.isDate($0.start, inSameDayAs: d) }.reduce(0) { $0 + $1.end.timeIntervalSince($1.start) / 60 }
            return (d.formatted(.dateTime.weekday(.abbreviated)), hk + own)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack { Text("Activity (min)").font(.system(size: 16)); Spacer(); Text("This week").font(.system(size: 14)) }.foregroundStyle(Theme.ink)
            Chart(week, id: \.0) { d in
                BarMark(x: .value("Day", d.0), y: .value("Minutes", d.1)).foregroundStyle(Theme.accent.opacity(0.55)).cornerRadius(2)
            }
            .chartYAxis { AxisMarks(position: .leading) }
            .frame(height: 120)
            if health.state != .connected {
                Button { Task { await health.turnOn() } } label: { Label("Connect Apple Health for workouts from other apps", systemImage: "heart.text.square") }
                    .font(.footnote).foregroundStyle(Theme.accent)
            }
            if let r = routine {
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.ink)
                    Image(systemName: "dumbbell.fill").font(.system(size: 88, weight: .ultraLight)).foregroundStyle(.white.opacity(0.08))
                        .frame(maxWidth: .infinity, alignment: .trailing).padding(.trailing, 18)
                    VStack(alignment: .leading, spacing: 6) {
                        Text(r.name).font(.system(size: 26, design: .serif))
                        Text("\(r.exercises.count) exercises • ~\(r.estimatedMinutes) min").font(.system(size: 15))
                        Button { active = r } label: {
                            Label("Start workout", systemImage: "play.fill").font(.system(size: 16)).padding(.horizontal, 18).frame(height: 38)
                                .background(Capsule().fill(Theme.accent)).overlay(Capsule().strokeBorder(.white.opacity(0.5)))
                        }
                        .buttonStyle(.plain).padding(.top, 6)
                    }
                    .foregroundStyle(.white).padding(18)
                }
                .frame(height: 140)
                if store.routines.count > 1 {
                    Picker("Routine", selection: Binding(get: { routine?.id }, set: { selected = $0 })) {
                        ForEach(store.routines) { Text($0.name).tag(Optional($0.id)) }
                    }
                    .pickerStyle(.segmented)
                }
                StoneSection(text: "Exercise log", trailing: "Edit", action: { editing = r })
                StoneCard {
                    ForEach(Array(r.exercises.enumerated()), id: \.element.id) { i, e in
                        if i > 0 { StoneDivider() }
                        StoneRow(symbol: "dumbbell", title: e.name,
                                 subtitle: store.best(e.name).map { "Best: \($0.reps) × \($0.weightKg.map { "\(Self.kg($0)) kg" } ?? "bodyweight")" },
                                 value: "\(e.sets) × \(e.reps)\(e.weightKg.map { " · \(Self.kg($0)) kg" } ?? "")", chevron: false)
                    }
                }
            } else {
                Text("Create a routine with your exercises, sets, reps and weights, then log each workout as you go.")
                    .font(.callout).foregroundStyle(Theme.muted)
            }
            StoneSecondaryButton(title: "New routine", symbol: "plus") { editing = Routine(name: "", exercises: []) }
            StoneSection(text: "Workout history")
            if store.sessions.isEmpty && health.workouts.isEmpty {
                Text("Workouts you log here, and from Apple Health when connected, appear here.").font(.callout).foregroundStyle(Theme.muted)
            }
            StoneCard {
                ForEach(store.sessions.prefix(5)) { s in
                    StoneRow(symbol: "calendar", title: s.start.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()),
                             subtitle: "\(s.routine) · \(Int(s.end.timeIntervalSince(s.start) / 60)) min · \(s.sets.count) sets", chevron: false)
                    StoneDivider()
                }
                ForEach(health.workouts.filter { $0.sourceName != "LYRA" }.prefix(5)) { w in
                    StoneRow(symbol: "heart", title: w.start.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()),
                             subtitle: "\(w.activity) · \(Int(w.end.timeIntervalSince(w.start) / 60)) min · \(w.sourceName)", chevron: false)
                    StoneDivider()
                }
            }
        }
        .task { await health.refreshIfStale() }
        .sheet(item: $editing) { RoutineEditor(routine: $0) }
        .fullScreenCoverCompat(item: $active) { WorkoutSessionView(routine: $0) }
    }
    static func kg(_ v: Double) -> String { v.formatted(.number.precision(.fractionLength(0...1))) }
}

extension View {
    @ViewBuilder func fullScreenCoverCompat<Item: Identifiable, C: View>(item: Binding<Item?>, @ViewBuilder content: @escaping (Item) -> C) -> some View {
        #if os(iOS)
        fullScreenCover(item: item, content: content)
        #else
        sheet(item: item, content: content)
        #endif
    }
}

private struct RoutineEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State var routine: Routine
    var body: some View {
        NavigationStack {
            Form {
                TextField("Routine name (e.g. Upper body)", text: $routine.name)
                Section("Exercises") {
                    ForEach($routine.exercises) { $e in
                        VStack(alignment: .leading) {
                            TextField("Exercise", text: $e.name).font(.headline)
                            HStack {
                                Stepper("\(e.sets) sets", value: $e.sets, in: 1...10)
                                Stepper("\(e.reps) reps", value: $e.reps, in: 1...50)
                            }
                            TextField("Weight (kg, optional)", value: $e.weightKg, format: .number).keyboardTypeDecimal()
                        }
                    }
                    .onDelete { routine.exercises.remove(atOffsets: $0) }
                    .onMove { routine.exercises.move(fromOffsets: $0, toOffset: $1) }
                    Button("Add exercise") { routine.exercises.append(Exercise(name: "")) }
                }
                if TrainingStore.shared.routines.contains(where: { $0.id == routine.id }) {
                    Button("Delete routine", role: .destructive) { TrainingStore.shared.remove(routine); dismiss() }
                }
            }
            .scrollContentBackground(.hidden).background(Theme.background)
            .navigationTitle("Routine")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        routine.exercises.removeAll { $0.name.trimmingCharacters(in: .whitespaces).isEmpty }
                        TrainingStore.shared.save(routine); dismiss()
                    }
                    .disabled(routine.name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }
}

/// The workout in progress: each exercise's sets, with reps and weight as actually done. Finishing saves the
/// workout in LYRA and, when Apple Health is connected, as a strength workout there.
private struct WorkoutSessionView: View {
    let routine: Routine
    @Environment(\.dismiss) private var dismiss
    @State private var start = Date()
    @State private var sets: [LoggedSet] = []
    @State private var saving = false
    var body: some View {
        NavigationStack {
            List {
                Section { TimelineView(.periodic(from: start, by: 1)) { c in
                    Text(Duration.seconds(c.date.timeIntervalSince(start)).formatted(.time(pattern: .minuteSecond)))
                        .font(.system(size: 40, design: .serif)).monospacedDigit().frame(maxWidth: .infinity)
                } }
                ForEach(routine.exercises) { e in
                    Section(e.name) {
                        ForEach($sets.filter { $0.wrappedValue.exercise == e.name }) { $s in
                            HStack {
                                Stepper("\(s.reps) reps", value: $s.reps, in: 0...100)
                                TextField("kg", value: $s.weightKg, format: .number).keyboardTypeDecimal().frame(width: 60).multilineTextAlignment(.trailing)
                                Text("kg").foregroundStyle(.secondary)
                            }
                        }
                        Button("Log set") { sets.append(LoggedSet(exercise: e.name, reps: e.reps, weightKg: e.weightKg)) }
                    }
                }
            }
            .scrollContentBackground(.hidden).background(Theme.background)
            .navigationTitle(routine.name)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Discard", role: .destructive) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Finish") {
                        saving = true
                        let s = WorkoutSession(routine: routine.name, start: start, end: Date(), sets: sets.filter { $0.reps > 0 })
                        TrainingStore.shared.log(s)
                        Task { _ = await HealthKitService.shared.saveStrengthWorkout(start: s.start, end: s.end); dismiss() }
                    }
                    .disabled(sets.isEmpty || saving)
                }
            }
        }
    }
}

extension View {
    @ViewBuilder func keyboardTypeDecimal() -> some View {
        #if os(iOS)
        keyboardType(.decimalPad)
        #else
        self
        #endif
    }
}

// MARK: - Nutrition

private struct NutritionPart: View {
    @Environment(NutritionStore.self) private var store
    @State private var day = Calendar.current.startOfDay(for: Date())
    @State private var logging: Meal?
    @State private var newMeal = false
    @State private var scan: ScanRoute?
    @State private var pickingDay = false

    private var meals: [Meal] { store.archive.meals.filter { Calendar.current.isDate($0.eatenAt, inSameDayAs: day) }.sorted { $0.eatenAt < $1.eatenAt } }
    private var totals: NutrientAmounts { var t = NutrientAmounts(); for m in meals { for i in m.items { t = t.plus(i.nutrients) } }; return t }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Button { day = Calendar.current.date(byAdding: .day, value: -1, to: day)! } label: { Image(systemName: "chevron.left") }.accessibilityLabel("Previous day")
                Spacer()
                Text(Calendar.current.isDateInToday(day) ? "Today, \(day.formatted(.dateTime.month(.abbreviated).day()))" : day.formatted(.dateTime.weekday(.wide).month(.abbreviated).day()))
                    .font(.system(size: 17))
                Spacer()
                Button { day = Calendar.current.date(byAdding: .day, value: 1, to: day)! } label: { Image(systemName: "chevron.right") }
                    .disabled(Calendar.current.isDateInToday(day)).accessibilityLabel("Next day")
                Button { pickingDay = true } label: { Image(systemName: "calendar").font(.system(size: 20, weight: .light)) }
                    .padding(.leading, 14).accessibilityLabel("Choose a day")
            }
            .foregroundStyle(Theme.ink)
            HStack(spacing: 0) {
                total(totals[.energy].map { "\(Int($0.rounded())) kcal" } ?? "0 kcal", "Energy logged")
                divider; total(grams(totals[.protein]), "Protein")
                divider; total(grams(totals[.carbohydrate]), "Carbs")
                divider; total(grams(totals[.fat]), "Fat")
            }
            .padding(.vertical, 8)
            if meals.isEmpty { Text("Nothing logged for this day.").font(.callout).foregroundStyle(Theme.muted) }
            VStack(spacing: 10) {
                ForEach(meals) { m in
                    Button { logging = m } label: {
                        HStack(spacing: 14) {
                            MealThumb(meal: m)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(m.type.label).font(.system(size: 19, design: .serif))
                                Text(m.title.isEmpty ? m.items.map(\.food.name).joined(separator: ", ") : m.title)
                                    .font(.system(size: 14)).foregroundStyle(Theme.ink.opacity(0.75)).lineLimit(2).multilineTextAlignment(.leading)
                            }
                            Spacer()
                            Image(systemName: "chevron.right").font(.system(size: 14, weight: .medium))
                        }
                        .foregroundStyle(Theme.ink).padding(8).padding(.trailing, 6)
                        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.card))
                    }
                    .buttonStyle(.plain)
                }
            }
            StonePrimaryButton(title: "Log meal", symbol: "plus") { newMeal = true }
            HStack(spacing: 12) {
                StoneSecondaryButton(title: "Scan barcode", symbol: "barcode", outlined: true) { scan = .barcode }
                StoneSecondaryButton(title: "Scan meal", symbol: "camera", outlined: true) { scan = .meal }
            }
            NavigationLink { NutritionView().screenBackground().navigationTitle("Nutrition details") } label: {
                HStack(spacing: 6) { Text("Goals, saved foods and recipes"); Image(systemName: "chevron.right").font(.caption) }.font(.subheadline)
            }
            .foregroundStyle(Theme.ink)
        }
        .sheet(item: $logging) { m in NavigationStack { LogMealView(existing: m) } }
        .sheet(isPresented: $newMeal) { NavigationStack { LogMealView(existing: nil) } }
        .fullScreenCoverCompat(item: $scan) { r in NavigationStack { r == .barcode ? AnyView(ScanBarcodeScreen()) : AnyView(ScanMealScreen()) } }
        .sheet(isPresented: $pickingDay) {
            DatePicker("Day", selection: $day, in: ...Date(), displayedComponents: .date).datePickerStyle(.graphical).padding()
                .presentationDetents([.medium]).onChange(of: day) { _, d in day = Calendar.current.startOfDay(for: d); pickingDay = false }
        }
    }
    private var divider: some View { Rectangle().fill(Theme.ink.opacity(0.12)).frame(width: 1, height: 34) }
    private func grams(_ v: Double?) -> String { "\(Int((v ?? 0).rounded())) g" }
    private func total(_ v: String, _ t: String) -> some View {
        VStack(spacing: 3) { Text(v).font(.system(size: 17, weight: .medium)); Text(t).font(.system(size: 13)) }
            .foregroundStyle(Theme.ink).frame(maxWidth: .infinity)
    }
}

enum ScanRoute: String, Identifiable { case barcode, meal; var id: String { rawValue } }

/// The meal's photo when one was taken in LYRA (kept on this iPhone), otherwise a quiet tile.
struct MealThumb: View {
    var meal: Meal
    var body: some View {
        Group {
            if let img = MealPhotoStore.image(for: meal.id) { img.resizable().scaledToFill() }
            else { Image(systemName: "fork.knife").font(.system(size: 24, weight: .light)).foregroundStyle(Theme.ink.opacity(0.5))
                .frame(maxWidth: .infinity, maxHeight: .infinity).background(Theme.control) }
        }
        .frame(width: 104, height: 68).clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}

extension NutrientAmounts {
    /// Sum of two amounts; a nutrient missing from both stays missing (never filled in as zero).
    func plus(_ o: NutrientAmounts) -> NutrientAmounts {
        var r = self
        for n in Nutrient.allCases { if let x = o[n] { r[n] = (r[n] ?? 0) + x } }
        return r
    }
}
