import Charts
import LYRAKit
import SwiftUI

/// Health & Nutrition: what you logged in LYRA, and (if turned on) activity read from Apple Health.
/// Eaten and burned energy are shown in separate cards and never combined into one number.
struct NutritionView: View {
    enum Range: String, CaseIterable, Identifiable {
        case today = "Today", week = "7D", month = "30D", quarter = "90D"
        var id: String { rawValue }
        var days: Int { switch self { case .today: 1; case .week: 7; case .month: 30; case .quarter: 90 } }
    }

    @State private var range: Range = .today
    @State private var logging = false
    @State private var editing: Meal?
    @State private var showGoals = false
    @State private var showHealth = false
    private var store: NutritionStore { .shared }
    private var health: HealthKitService { .shared }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.spacing) {
                PillPicker(options: Range.allCases, title: \.rawValue, selection: $range)
                if let e = store.lastError { Card { Label(e, systemImage: "exclamationmark.triangle").font(.footnote) } }
                intakeCard
                if range != .today { trendCard }
                activityCard
                mealsCard
                Text("LYRA isn't a medical device. Values come from the sources shown and from what you enter; estimates are marked. For health advice, talk to a doctor or registered dietitian.")
                    .font(.caption).foregroundStyle(.secondary).padding(.horizontal, 4)
            }
            .padding(.horizontal, 20).padding(.vertical, 12)
        }
        .refreshable { await health.refresh() }
        .task { await health.refresh() }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { logging = true } label: { Label("Log a meal", systemImage: "plus") }
            }
            ToolbarItem(placement: .secondaryAction) {
                Button { showHealth = true } label: { Label("Health settings", systemImage: "gearshape") }
            }
        }
        .sheet(isPresented: $logging) { NavigationStack { LogMealView(existing: nil) } }
        .sheet(item: $editing) { m in NavigationStack { LogMealView(existing: m) } }
        .sheet(isPresented: $showGoals) { NavigationStack { NutritionGoalsView() } }
        .sheet(isPresented: $showHealth) { NavigationStack { AppleHealthSettingsView() } }
    }

    private var days: [NutritionDay] { store.days(range.days) }

    // MARK: Intake

    private var intakeCard: some View {
        let d = days
        let energy: Double? = range == .today ? d.last?.totals.amounts[.energy] : NutritionHistory.averagePerLoggedDay(d, .energy)
        let lowerBound = d.contains { $0.totals.isLowerBound(.energy) }
        let estimates = d.contains(where: \.hasEstimates)
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(range == .today ? "Eaten today" : "Average per logged day").font(.headline).foregroundStyle(Theme.ink)
                Spacer()
                if estimates { Badge(text: "Includes estimates", tint: Theme.amber) }
                Button { showGoals = true } label: { Image(systemName: "target").frame(width: 44, height: 44) }
                    .buttonStyle(.plain).foregroundStyle(Theme.accentSoft).accessibilityLabel("Goals")
            }
            if let energy {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    if lowerBound { Text("at least").font(.subheadline).foregroundStyle(.secondary) }
                    Text(energy, format: .number.precision(.fractionLength(0))).font(.system(size: 40, weight: .semibold, design: .rounded))
                        .foregroundStyle(Theme.ink).contentTransition(.numericText())
                    Text("kcal").font(.headline).foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)
                if range == .today { goalLine(consumed: energy) }
            } else {
                Text(range == .today ? "Nothing logged yet today." : "Nothing logged in this period.")
                    .font(.title3.weight(.semibold)).foregroundStyle(Theme.ink)
                Text("Tap + to log a meal by typing it, scanning a label or a barcode, or entering it yourself.")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            macroGrid(d)
        }
        .padding(16).surface(raised: true)
    }

    @ViewBuilder private func goalLine(consumed: Double) -> some View {
        switch GoalProgress.of(consumed: consumed, goal: store.goals.energy) {
        case .noGoal: EmptyView()
        case .remaining(let r):
            ProgressView(value: min(consumed / max(store.goals.energy ?? 1, 1), 1)).tint(Theme.teal)
            Text("\(Int(r.rounded())) kcal left of your \(Int(store.goals.energy ?? 0)) kcal goal").font(.subheadline).foregroundStyle(.secondary)
        case .over(let o):
            ProgressView(value: 1).tint(Theme.amber)
            Text("\(Int(o.rounded())) kcal above your \(Int(store.goals.energy ?? 0)) kcal goal").font(.subheadline).foregroundStyle(.secondary)
        }
    }

    private func macroGrid(_ d: [NutritionDay]) -> some View {
        let shown: [Nutrient] = [.protein, .carbohydrate, .fat, .fibre, .sugar, .sodium]
        let water = range == .today ? (d.last?.water ?? 0) : (d.filter { $0.water > 0 }.map(\.water).reduce(0, +) / Double(max(d.filter { $0.water > 0 }.count, 1)))
        return LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
            ForEach(shown) { n in
                let v = range == .today ? d.last?.totals.amounts[n] : NutritionHistory.averagePerLoggedDay(d, n)
                stat(n.label, v.map { "\(Self.format($0))\(n.unit == "g" ? " g" : " " + n.unit)" } ?? "—",
                     lower: d.contains { $0.totals.isLowerBound(n) })
            }
            stat("Water", water > 0 ? "\(Int(water)) ml" : "—", lower: false)
        }
    }

    private func stat(_ title: String, _ value: String, lower: Bool) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text((lower ? "≥ " : "") + value).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink).lineLimit(1).minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10).background(Theme.iconWell.opacity(0.5), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityHint(lower ? "Some foods didn't report this, so the real amount may be higher" : "")
    }

    static func format(_ v: Double) -> String { v < 10 ? v.formatted(.number.precision(.fractionLength(0...1))) : "\(Int(v.rounded()))" }

    // MARK: Trend

    private var trendCard: some View {
        let d = days
        let logged = d.filter { $0.mealCount > 0 }
        return Card(title: "Calories by day", symbol: "chart.bar") {
            if logged.isEmpty {
                Text("No meals logged in this period.").font(.subheadline).foregroundStyle(.secondary)
            } else {
                Chart(d) { day in
                    if let e = day.totals.amounts[.energy] {
                        BarMark(x: .value("Day", day.day, unit: .day), y: .value("kcal", e))
                            .foregroundStyle(LinearGradient(colors: [Theme.accentSoft, Theme.teal], startPoint: .top, endPoint: .bottom))
                            .clipShape(RoundedRectangle(cornerRadius: 3))
                    }
                    if let g = store.goals.energy {
                        RuleMark(y: .value("Goal", g)).foregroundStyle(Theme.silver.opacity(0.6)).lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                    }
                }
                .chartYAxis { AxisMarks(position: .leading) { _ in AxisGridLine().foregroundStyle(Theme.cardBorder.opacity(0.4)); AxisValueLabel() } }
                .chartXAxis { AxisMarks(values: .automatic(desiredCount: range == .week ? 7 : 5)) { _ in AxisValueLabel(format: range == .week ? .dateTime.weekday(.narrow) : .dateTime.day().month(.abbreviated)) } }
                .frame(height: 140)
                .accessibilityLabel("Calories eaten per day")
                Text("\(logged.count) of \(d.count) days logged. Days with nothing logged are left out of averages.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    // MARK: Activity (Apple Health)

    private var activityCard: some View {
        Card(title: "Activity", symbol: "figure.walk", badge: health.state == .connected ? "Apple Health" : nil) {
            switch health.state {
            case .unavailable:
                Text("Apple Health isn't available on this device.").font(.subheadline).foregroundStyle(.secondary)
            case .off, .failed:
                Text(health.state == .off ? "Connect Apple Health to see steps, energy burned, workouts and sleep here. LYRA reads only what you allow."
                                         : "Apple Health couldn't be connected. See System Health for details.")
                    .font(.subheadline).foregroundStyle(.secondary)
                Button("Connect Apple Health") { showHealth = true }.buttonStyle(.borderedProminent).tint(Theme.accentDeep)
            case .connected:
                let t = health.today
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                    stat("Steps", t.steps.map { "\(Int($0))" } ?? "No data", lower: false)
                    stat("Distance", t.walkingDistanceMetres.map { String(format: "%.1f km", $0 / 1000) } ?? "No data", lower: false)
                    stat("Active energy (burned)", t.energy.active.map { "\(Int($0)) kcal" } ?? "No data", lower: false)
                    stat("Resting energy (burned)", t.energy.resting.map { "\(Int($0)) kcal" } ?? "No data", lower: false)
                    stat("Total burned", t.energy.total.map { "\(Int($0)) kcal" } ?? "Needs both", lower: false)
                    stat("Exercise", t.exerciseMinutes.map { "\(Int($0)) min" } ?? "No data", lower: false)
                    stat("Sleep last night", health.sleepLastNight.map { Duration.seconds($0).formatted(.units(allowed: [.hours, .minutes], width: .abbreviated)) } ?? "No data", lower: false)
                    stat("Resting heart rate", t.restingHeartRate.map { "\(Int($0)) bpm" } ?? "No data", lower: false)
                }
                if let w = health.workouts.first {
                    Divider()
                    Label("\(w.activity) · \(Int(w.minutes)) min\(w.activeEnergy.map { " · \(Int($0)) kcal" } ?? "") · \(w.start.formatted(.relative(presentation: .named)))",
                          systemImage: "figure.run").font(.subheadline)
                }
                if let other = health.externalNutrition[.energy], other > 0 {
                    Text("Other apps logged \(Int(other)) kcal eaten today in Apple Health. It's shown here separately and not added to LYRA's total.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Text("If something shows No data, check Health → Sharing → LYRA. Apps can't see whether read access was given.")
                    .font(.caption2).foregroundStyle(.tertiary)
            }
        }
    }

    // MARK: Meals

    private var mealsCard: some View {
        let cal = Calendar.current
        let from = cal.date(byAdding: .day, value: -(range.days - 1), to: cal.startOfDay(for: Date())) ?? Date()
        let list = store.meals.filter { $0.eatenAt >= from }.reversed()
        return Card(title: "Meals", symbol: "fork.knife") {
            if list.isEmpty {
                Text("No meals in this period.").font(.subheadline).foregroundStyle(.secondary)
            } else {
                ForEach(Array(list.prefix(60))) { m in
                    Button { editing = m } label: { MealRow(meal: m) }.buttonStyle(.plain)
                        .contextMenu {
                            Button("Edit") { editing = m }
                            Button("Delete", role: .destructive) { delete(m) }
                        }
                    if m.id != list.prefix(60).last?.id { Divider() }
                }
            }
        }
    }

    private func delete(_ m: Meal) {
        store.delete(m.id)
        if m.healthKitSyncVersion != nil { Task { await health.deleteWritten(m.id) } }
    }
}

struct MealRow: View {
    var meal: Meal
    var body: some View {
        HStack(spacing: 12) {
            IconWell(symbol: symbol, size: 38, tint: Theme.teal)
            VStack(alignment: .leading, spacing: 2) {
                Text(meal.title.isEmpty ? meal.items.map(\.food.name).joined(separator: ", ").ifEmpty("Water") : meal.title)
                    .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink).lineLimit(1)
                Text("\(meal.type.label) · \(meal.eatenAt.formatted(date: .abbreviated, time: .shortened))").font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                if let e = meal.totals.amounts[.energy] { Text("\(Int(e.rounded())) kcal").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink) }
                if meal.isEstimate { Text("Estimate").font(.caption2).foregroundStyle(Theme.amber) }
            }
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
    private var symbol: String {
        switch meal.type {
        case .breakfast: "sunrise"
        case .lunch: "sun.max"
        case .dinner: "moon.stars"
        case .snack: "carrot"
        case .drink: "cup.and.saucer"
        case .other: "fork.knife"
        }
    }
}

extension String { func ifEmpty(_ s: String) -> String { isEmpty ? s : self } }

/// Optional daily targets the user sets. Off by default; LYRA never proposes a number.
struct NutritionGoalsView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var energyOn = NutritionStore.shared.goals.energy != nil
    @State private var energy = NutritionStore.shared.goals.energy ?? 2000
    @State private var proteinOn = NutritionStore.shared.goals.protein != nil
    @State private var protein = NutritionStore.shared.goals.protein ?? 60
    @State private var waterOn = NutritionStore.shared.goals.water != nil
    @State private var water = NutritionStore.shared.goals.water ?? 2000
    @State private var error: String?

    var body: some View {
        Form {
            Section {
                Toggle("Calorie goal", isOn: $energyOn)
                if energyOn { Stepper("\(Int(energy)) kcal a day", value: $energy, in: NutritionGoals.energyRange, step: 50) }
                if energyOn && energy < NutritionGoals.lowEnergyNotice {
                    Text("This is a low target. Please check it with a doctor or registered dietitian.").font(.footnote).foregroundStyle(Theme.amber)
                }
            } footer: { Text("Your own number. LYRA doesn't suggest one.") }
            Section {
                Toggle("Protein goal", isOn: $proteinOn)
                if proteinOn { Stepper("\(Int(protein)) g a day", value: $protein, in: NutritionGoals.proteinRange, step: 5) }
                Toggle("Water goal", isOn: $waterOn)
                if waterOn { Stepper("\(Int(water)) ml a day", value: $water, in: NutritionGoals.waterRange, step: 250) }
            }
            if let error { Text(error).foregroundStyle(Theme.urgent) }
        }
        .navigationTitle("Goals")
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") {
                    let g = NutritionGoals(energy: energyOn ? energy : nil, protein: proteinOn ? protein : nil, water: waterOn ? water : nil)
                    if NutritionStore.shared.setGoals(g) { dismiss() } else { error = "That goal is outside the allowed range." }
                }
            }
        }
    }
}

/// Turning Apple Health on and off, and whether meals are written to it.
struct AppleHealthSettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var writeMeals = HealthKitService.shared.writeMeals
    @State private var inBriefing = UserDefaults.standard.bool(forKey: "briefing.includeHealth")
    @State private var working = false
    private var health: HealthKitService { .shared }

    var body: some View {
        Form {
            Section {
                LabeledContent("Status", value: health.statusText)
                switch health.state {
                case .unavailable: EmptyView()
                case .connected: Button("Stop using Apple Health", role: .destructive) { health.turnOff() }
                case .off, .failed:
                    Button(working ? "Connecting…" : "Connect Apple Health") {
                        working = true
                        Task { await health.turnOn(); working = false }
                    }.disabled(working)
                }
            } footer: {
                Text("LYRA reads steps, distance, energy burned, exercise, workouts, sleep, resting heart rate, weight and food logs, only when you open these screens. Nothing is sent anywhere.")
            }
            Section {
                Toggle("Include in Daily Briefing", isOn: $inBriefing).onChange(of: inBriefing) { _, v in UserDefaults.standard.set(v, forKey: "briefing.includeHealth") }
            } footer: { Text("Adds yesterday's logged calories and last night's sleep to your briefing. Off by default, because briefings can be played aloud.") }
            if health.state == .connected {
                Section {
                    Toggle("Save meals to Apple Health", isOn: $writeMeals).onChange(of: writeMeals) { _, v in health.writeMeals = v }
                } footer: { Text("Each meal is saved once; editing it replaces the old entry, and deleting it in LYRA removes LYRA's copy.") }
            }
            FoodSourcesSettings()
        }
        .navigationTitle("Health settings")
        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
    }
}
