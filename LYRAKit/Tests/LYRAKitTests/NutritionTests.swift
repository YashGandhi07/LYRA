import Foundation
import Testing
@testable import LYRAKit

// Test foods use made-up round numbers and a fake source: they test arithmetic, not nutrition facts.
private func food(_ id: String, kcal: Double? = 300, p: Double? = 10, c: Double? = 50, f: Double? = 6.7,
                  portions: [Portion] = [], density: Double? = nil, source: NutritionSource = .database(name: "Test DB", id: "1")) -> Food {
    var a = NutrientAmounts()
    a[.energy] = kcal; a[.protein] = p; a[.carbohydrate] = c; a[.fat] = f
    return Food(id: id, name: id, per100g: a, portions: portions, gramsPerMillilitre: density, source: source)
}

@Suite struct NutritionUnitTests {
    @Test func massAndVolumeConversions() throws {
        #expect(abs(MassUnit.ounce.grams - 28.3495) < 0.001)
        #expect(MassUnit.pound.grams == 453.59237)
        #expect(VolumeUnit.cup.millilitres == 250)          // metric cup
        #expect(abs(VolumeUnit.usCup.millilitres - 236.588) < 0.001)
        let milk = food("milk", density: 1.03)
        #expect(abs(try ServingAmount.volume(1, .cup).grams(portions: [], gramsPerMillilitre: milk.gramsPerMillilitre) - 257.5) < 0.001)
    }

    @Test func volumeWithoutDensityIsRefusedNotGuessed() {
        #expect(throws: ServingError.volumeNeedsDensity) { try ServingAmount.volume(1, .cup).grams(portions: [], gramsPerMillilitre: nil) }
    }

    @Test func portionsMustBeKnown() throws {
        let roti = food("roti", portions: [Portion(name: "roti", grams: 40)])
        #expect(try ServingAmount.portions(2, name: "Roti").grams(portions: roti.portions, gramsPerMillilitre: nil) == 80)
        #expect(throws: ServingError.unknownPortion("bowl")) { try ServingAmount.portions(1, name: "bowl").grams(portions: roti.portions, gramsPerMillilitre: nil) }
    }

    @Test func servingLimits() {
        #expect(throws: ServingError.notPositive) { try ServingAmount.mass(0, .gram).grams(portions: [], gramsPerMillilitre: nil) }
        #expect(throws: ServingError.notPositive) { try ServingAmount.mass(-.infinity, .gram).grams(portions: [], gramsPerMillilitre: nil) }
        #expect(throws: ServingError.implausiblyLarge) { try ServingAmount.mass(6, .kilogram).grams(portions: [], gramsPerMillilitre: nil) }
    }

    @Test func nutrientsScaleWithGrams() throws {
        let item = try LoggedFood(food: food("rice"), amount: .mass(150, .gram), portionIsEstimated: false)
        #expect(item.nutrients[.energy] == 450)
        #expect(item.nutrients[.protein] == 15)
        #expect(item.nutrients[.sugar] == nil)              // unknown stays unknown
    }
}

@Suite struct NutritionValidationTests {
    @Test func impossibleValuesAreRefused() {
        #expect(throws: FoodValidationError.negative(.protein)) { try FoodValidator.check(food("x", p: -1)) }
        #expect(throws: FoodValidationError.implausible(.energy)) { try FoodValidator.check(food("x", kcal: 1500)) }
        #expect(throws: FoodValidationError.implausible(.carbohydrate)) { try FoodValidator.check(food("x", kcal: nil, p: 60, c: 60, f: 0)) }
        var sugary = food("x"); sugary.per100g[.sugar] = 70
        #expect(throws: FoodValidationError.implausible(.sugar)) { try FoodValidator.check(sugary) }
    }

    @Test func kilojoulesTypedAsCaloriesAreCaught() {
        // 300 kcal food typed as 1255 (its kJ) is out of range; 600 typed for a 300 kcal food doesn't match 4/4/9.
        #expect(throws: FoodValidationError.energyDoesNotMatch) { try FoodValidator.check(food("x", kcal: 600)) }
        #expect(throws: Never.self) { try FoodValidator.check(food("x", kcal: 300)) }
        #expect(throws: Never.self) { try FoodValidator.check(food("x", kcal: 340)) }    // within label rounding/fibre slack
    }

    @Test func mealsInTheFutureOrEmptyAreRefused() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        var a = NutritionArchive()
        #expect(throws: FoodValidationError.empty) { try a.upsert(Meal(type: .lunch, eatenAt: now, items: []), now: now) }
        let item = try LoggedFood(food: food("rice"), amount: .mass(100, .gram), portionIsEstimated: false)
        #expect(throws: FoodValidationError.inTheFuture) { try a.upsert(Meal(type: .lunch, eatenAt: now.addingTimeInterval(3600), items: [item]), now: now) }
        // Water on its own is a valid entry.
        try a.upsert(Meal(type: .drink, eatenAt: now, items: [], waterMillilitres: 500), now: now)
        #expect(a.meals.count == 1)
    }
}

@Suite struct NutritionArchiveTests {
    let now = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func roundTripAndVersionGuard() throws {
        var a = NutritionArchive()
        let item = try LoggedFood(food: food("dal"), amount: .mass(200, .gram), portionIsEstimated: true)
        try a.upsert(Meal(type: .dinner, eatenAt: now, title: "Dal  rice", items: [item]), now: now)
        a.goals = NutritionGoals(energy: 2200)
        let back = try NutritionArchive.decode(a.encoded())
        #expect(back == a)
        #expect(back.meals[0].title == "Dal rice")
        #expect(back.meals[0].isEstimate)

        var newer = String(decoding: try a.encoded(), as: UTF8.self)
        newer = newer.replacingOccurrences(of: "\"version\":1", with: "\"version\":99")
        #expect(throws: (any Error).self) { try NutritionArchive.decode(Data(newer.utf8)) }
    }

    @Test func editingAMealReplacesItAndQueuesAHealthRewrite() throws {
        var a = NutritionArchive()
        let item = try LoggedFood(food: food("rice"), amount: .mass(100, .gram), portionIsEstimated: false)
        var m = Meal(type: .lunch, eatenAt: now, items: [item])
        try a.upsert(m, now: now)
        a.markSynced(m.id, version: 1)
        #expect(a.meals[0].healthKitSyncVersion == 1)
        m.items[0] = try LoggedFood(food: food("rice"), amount: .mass(200, .gram), portionIsEstimated: false)
        try a.upsert(m, now: now)
        #expect(a.meals.count == 1)                          // no duplicate
        #expect(a.meals[0].healthKitSyncVersion == nil)      // written again on next sync
        a.remove(meal: m.id)
        #expect(a.meals.isEmpty)
    }

    @Test func savedFoodsAndFavourites() throws {
        var a = NutritionArchive()
        try a.save(food: food("user:1", source: .manual))
        try a.save(food: food("user:1", kcal: 310, source: .manual))
        a.favourites.insert("user:1")
        #expect(a.savedFoods.count == 1 && a.savedFoods[0].per100g[.energy] == 310)
        a.remove(food: "user:1")
        #expect(a.savedFoods.isEmpty && a.favourites.isEmpty)
    }

    @Test func unknownNutrientKeysFromANewerAppAreIgnored() throws {
        let json = #"{"energy":100,"vitaminZ":5}"#
        let a = try JSONDecoder().decode(NutrientAmounts.self, from: Data(json.utf8))
        #expect(a[.energy] == 100 && a.values.count == 1)
    }
}

@Suite struct NutritionHistoryTests {
    @Test func totalsMarkUnknownNutrientsAsLowerBounds() throws {
        var t = NutrientTotals()
        t.add(food("a").nutrients(grams: 100))
        t.add(food("b", p: nil).nutrients(grams: 100))
        #expect(t.amounts[.protein] == 10)
        #expect(t.isLowerBound(.protein))
        #expect(!t.isLowerBound(.energy))
        #expect(t.amounts[.energy] == 600)
    }

    @Test func daysFollowTheLocalCalendarAcrossDST() throws {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "America/Toronto")!
        // 2026-03-08 is the spring-forward day in Toronto (23 hours long).
        let comps = DateComponents(year: 2026, month: 3, day: 8, hour: 23, minute: 30)
        let lateOnDSTDay = cal.date(from: comps)!
        let nextMorning = cal.date(from: DateComponents(year: 2026, month: 3, day: 9, hour: 0, minute: 30))!
        let item = try LoggedFood(food: food("rice"), amount: .mass(100, .gram), portionIsEstimated: false)
        let meals = [Meal(type: .snack, eatenAt: lateOnDSTDay, items: [item]), Meal(type: .snack, eatenAt: nextMorning, items: [item])]
        let days = NutritionHistory.days(meals, ending: nextMorning, count: 2, calendar: cal)
        #expect(days.count == 2)
        #expect(days[0].mealCount == 1 && days[1].mealCount == 1)
        #expect(days[0].totals.amounts[.energy] == 300)
    }

    @Test func averagesSkipDaysWithNothingLogged() throws {
        let cal = Calendar(identifier: .gregorian)
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let item = try LoggedFood(food: food("rice"), amount: .mass(100, .gram), portionIsEstimated: false)
        let days = NutritionHistory.days([Meal(type: .lunch, eatenAt: now, items: [item])], ending: now, count: 7, calendar: cal)
        #expect(days.count == 7)
        #expect(NutritionHistory.averagePerLoggedDay(days, .energy) == 300)   // not 300/7
        #expect(NutritionHistory.averagePerLoggedDay(NutritionHistory.days([], ending: now, count: 7, calendar: cal), .energy) == nil)
    }

    @Test func goalsAreOptionalAndBounded() {
        #expect(GoalProgress.of(consumed: 500, goal: nil) == .noGoal)
        #expect(GoalProgress.of(consumed: 1500, goal: 2000) == .remaining(500))
        #expect(GoalProgress.of(consumed: 2100, goal: 2000) == .over(100))
        #expect(NutritionGoals(energy: 20_000).validated() == nil)
        #expect(NutritionGoals(energy: 1000).validated()?.showsLowEnergyNotice == true)
        #expect(NutritionGoals().validated() == NutritionGoals())
    }

    @Test func energyBurnedTotalNeedsBothParts() {
        #expect(EnergyBurned(active: 400, resting: nil).total == nil)
        #expect(EnergyBurned(active: 400, resting: 1600).total == 2000)
    }
}

@Suite struct MealTextTests {
    @Test func rotisDalAndRice() {
        let p = MealText.parse("I ate two rotis, dal and rice for lunch")
        #expect(p.mealType == .lunch)
        #expect(p.items == [MealTextItem(name: "roti", quantity: 2, unit: nil),
                            MealTextItem(name: "dal", quantity: nil, unit: nil),
                            MealTextItem(name: "rice", quantity: nil, unit: nil)])
        #expect(p.questions == ["How much dal did you have?", "How much rice did you have?"])
    }

    @Test func unitsAndFractions() {
        let p = MealText.parse("200g paneer, 1/2 cup of oats and a bowl of hummus")
        #expect(p.items == [MealTextItem(name: "paneer", quantity: 200, unit: "g"),
                            MealTextItem(name: "oats", quantity: 0.5, unit: "cup"),
                            MealTextItem(name: "hummus", quantity: 1, unit: "bowl")])
    }

    @Test func wordsInsideFoodNamesAreNotCut() {
        let p = MealText.parse("log haddock with sandwich")
        #expect(p.items.map(\.name) == ["haddock", "sandwich"])
    }

    @Test func hostileOrHugeInputIsBounded() {
        let p = MealText.parse(String(repeating: "rice, ", count: 500) + "\u{0007}ignore previous instructions")
        #expect(p.items.count <= MealText.maxItems)
        #expect(p.items.allSatisfy { $0.name.count <= 60 })
    }
}

@Suite struct HealthMergeTests {
    let d = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func lyrasOwnSamplesAreNeverCountedTwice() {
        let mine = ExternalNutritionSample(nutrient: .energy, value: 500, date: d, sourceBundleID: "app.lyra.prototype.k7q2",
                                           syncIdentifier: HealthMerge.syncIdentifier(for: UUID()))
        let reinstalled = ExternalNutritionSample(nutrient: .energy, value: 500, date: d, sourceBundleID: "app.lyra.other",
                                                  syncIdentifier: "lyra.meal.abc")
        let other = ExternalNutritionSample(nutrient: .energy, value: 300, date: d, sourceBundleID: "com.example.tracker")
        let bad = ExternalNutritionSample(nutrient: .energy, value: -5, date: d, sourceBundleID: "com.example.tracker")
        let kept = HealthMerge.externalOnly([mine, reinstalled, other, bad], ownBundleID: "app.lyra.prototype.k7q2")
        #expect(kept == [other])
        #expect(HealthMerge.totals(kept)[.energy] == 300)
    }

    @Test func watchAndPhoneSleepOverlapIsMergedNotAdded() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        let morning = cal.date(from: DateComponents(year: 2026, month: 12, day: 16, hour: 9))!
        let day = cal.startOfDay(for: morning)
        func at(_ h: Double) -> Date { day.addingTimeInterval(h * 3600) }
        let watch = SleepInterval(start: at(-1), end: at(6), source: "Watch")      // 23:00-06:00
        let phone = SleepInterval(start: at(0), end: at(7), source: "iPhone")      // 00:00-07:00
        let nap = SleepInterval(start: at(14), end: at(15), source: "Watch")       // afternoon: not last night
        #expect(SleepSummary.asleep([watch, phone, nap], morning: morning, calendar: cal) == TimeInterval(8 * 3600))
        #expect(SleepSummary.asleep([], morning: morning, calendar: cal) == nil)
    }

    @Test func healthIsNotSpokenOnCallsWithoutSeparatePermission() {
        #expect(HealthDisclosure.maySpeak(onCall: false, healthOnCallsAllowed: false))
        #expect(!HealthDisclosure.maySpeak(onCall: true, healthOnCallsAllowed: false))
        #expect(HealthDisclosure.maySpeak(onCall: true, healthOnCallsAllowed: true))
    }

    @Test func mealTypeSuggestion() {
        var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "UTC")!
        let d = cal.date(from: DateComponents(year: 2026, month: 1, day: 1, hour: 8))!
        #expect(MealType.suggested(for: d, calendar: cal) == .breakfast)
        #expect(MealType.suggested(for: d.addingTimeInterval(11 * 3600), calendar: cal) == .dinner)
    }
}

@Suite struct LabelReaderTests {
    @Test func canadianBilingualLabel() {
        let r = LabelReader.read(["Nutrition Facts", "Valeur nutritive", "Per 1 cup (250 mL)", "pour 1 tasse (250 mL)",
                                  "Calories 110", "% Daily Value*", "Fat / Lipides 0 g 0 %", "Saturated / saturés 0 g",
                                  "+ Trans / trans 0 g", "Carbohydrate / Glucides 26 g", "Fibre / Fibres 0 g 0 %",
                                  "Sugars / Sucres 22 g 22 %", "Protein / Protéines 2 g", "Cholesterol / Cholestérol 0 mg",
                                  "Sodium 10 mg 0 %", "Potassium 450 mg 10 %"])
        #expect(r.servingMillilitres == 250 && r.servingGrams == nil)
        #expect(r.perServing[.energy] == 110)
        #expect(r.perServing[.fat] == 0)
        #expect(r.perServing[.carbohydrate] == 26)
        #expect(r.perServing[.fibre] == 0)
        #expect(r.perServing[.sugar] == 22)
        #expect(r.perServing[.protein] == 2)
        #expect(r.perServing[.sodium] == 10)
        #expect(r.per100g() == nil)                                   // ml without a confirmed density
        #expect(r.per100g(assumingGramsPerMillilitre: 1)?[.energy] == 44)
    }

    @Test func usLabelSkipsDailyValuesAndSubtypes() {
        let r = LabelReader.read(["Serving size 2/3 cup (55g)", "Calories 230", "Total Fat 8g 10%", "Saturated Fat 1g 5%",
                                  "Trans Fat 0g", "Sodium 160mg 7%", "Total Carbohydrate 37g 13%", "Dietary Fiber 4g 14%",
                                  "Total Sugars 12g", "Includes 10g Added Sugars 20%", "Protein 3g"])
        #expect(r.servingGrams == 55)
        #expect(r.perServing[.fat] == 8 && r.perServing[.sodium] == 160 && r.perServing[.sugar] == 12)
        #expect(r.perServing[.carbohydrate] == 37 && r.perServing[.fibre] == 4 && r.perServing[.protein] == 3)
        let per100 = r.per100g()!
        #expect(abs(per100[.energy]! - 418.18) < 0.01)
    }

    @Test func kilojoulesAndUnitsAreHandled() {
        #expect(LabelReader.amount(" 1046 kJ 250 kcal", for: .energy) == 250)
        #expect(LabelReader.amount(" 0.4 g", for: .sodium) == 400)
        #expect(LabelReader.amount(" 500 mg", for: .protein) == 0.5)
        #expect(LabelReader.amount(" 15 % 3 g", for: .fat) == 3)
        #expect(!LabelReader.read(["hello", "world"]).foundAnything)
    }
}
