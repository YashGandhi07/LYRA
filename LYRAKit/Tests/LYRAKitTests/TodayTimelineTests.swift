import Foundation
import Testing
@testable import LYRAKit

struct TodayTimelineTests {
    let cal: Calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "America/Toronto")!; return c }()
    func at(_ h: Int, _ m: Int = 0) -> Date { cal.date(from: DateComponents(year: 2026, month: 12, day: 19, hour: h, minute: m))! }

    @Test func placeComesOnlyFromLocationText() {
        #expect(TimelineEntry.place(for: "Zoom") == .video)
        #expect(TimelineEntry.place(for: "https://example.com/j/1") == .video)
        #expect(TimelineEntry.place(for: "Terroni") == .location)
        #expect(TimelineEntry.place(for: "  ") == TimelineEntry.Place.none)
        #expect(TimelineEntry.place(for: nil) == TimelineEntry.Place.none)
    }

    @Test func buildsEventsThenDueTasksAndSkipsEndedAllDayAndUndated() {
        let events = [
            CalendarEvent(title: "Ended", start: at(8), end: at(9)),
            CalendarEvent(title: "Holiday", start: at(0), end: at(23, 59), isAllDay: true),
            CalendarEvent(title: "Lunch", start: at(13), end: at(14), location: "Terroni"),
            CalendarEvent(title: "Sync", start: at(10), end: at(10, 30), location: "Zoom"),
        ]
        let reminders = [
            ReminderItem(title: "Undated"),
            ReminderItem(title: "Tomorrow", due: at(23, 59).addingTimeInterval(3600)),
            ReminderItem(title: "Done", due: at(12), isCompleted: true),
            ReminderItem(title: "Dry cleaning", due: at(17)),
            ReminderItem(title: "Overdue", due: at(7)),
        ]
        let t = TimelineEntry.build(events: events, reminders: reminders, now: at(9, 30), calendar: cal)
        #expect(t.map(\.title) == ["Sync", "Lunch", "Overdue", "Dry cleaning"])
        #expect(t[0].detail == "Zoom · 30 min" && t[0].place == .video)
        #expect(t[1].detail == "Terroni · 1 h")
        #expect(t[3].kind == .task && t[3].reminderIndex == 3 && t[3].detail == nil)
    }

    @Test func limitIsRespected() {
        let events = (0..<10).map { CalendarEvent(title: "E\($0)", start: at(10 + $0 % 8), end: at(11 + $0 % 8)) }
        #expect(TimelineEntry.build(events: events, reminders: [], now: at(9), calendar: cal, limit: 6).count == 6)
    }

    @Test func durationText() {
        #expect(TimelineEntry.duration(45) == "45 min")
        #expect(TimelineEntry.duration(60) == "1 h")
        #expect(TimelineEntry.duration(90) == "1 h 30 min")
    }

    @Test func spokenLengthIsAnEstimateFromWords() {
        let text = Array(repeating: "word", count: 300).joined(separator: " ")
        #expect(SpokenLength.seconds(text) == 120)
        #expect(SpokenLength.seconds(text, speed: 1.2) == 100)
        #expect(SpokenLength.seconds("") == 0)
        #expect(SpokenLength.label(seconds: 120) == "about 2 min")
        #expect(SpokenLength.label(seconds: 148) == "about 2 min")
        #expect(SpokenLength.label(seconds: 22) == "about 20 s")   // nearest 5 s
        #expect(SpokenLength.label(seconds: 23) == "about 25 s")
        #expect(SpokenLength.label(seconds: 1) == "about 5 s")
    }
}

struct MacroShareTests {
    func day(protein: Double?, carbs: Double?, fat: Double?, meals: Int = 1) -> NutritionDay {
        var t = NutrientTotals(); var a = NutrientAmounts()
        a[.protein] = protein; a[.carbohydrate] = carbs; a[.fat] = fat; t.add(a)
        return NutritionDay(day: Date(timeIntervalSince1970: 0), totals: t, water: 0, mealCount: meals, hasEstimates: false)
    }

    @Test func sharesUseAtwaterFactorsAndSumToOne() throws {
        // 100 g protein (400 kcal), 200 g carbs (800 kcal), 40 g fat (360 kcal) → 1560 kcal
        let s = try #require(NutritionHistory.macroEnergyShare([day(protein: 100, carbs: 200, fat: 40)]))
        #expect(abs(s.protein - 400.0 / 1560) < 1e-9)
        #expect(abs(s.carbohydrate - 800.0 / 1560) < 1e-9)
        #expect(abs(s.fat - 360.0 / 1560) < 1e-9)
        #expect(abs(s.protein + s.carbohydrate + s.fat - 1) < 1e-9)
    }

    @Test func emptyDaysAreLeftOutAndMissingMacrosGiveNil() {
        let a = NutritionHistory.macroEnergyShare([day(protein: 50, carbs: 100, fat: 20), day(protein: nil, carbs: nil, fat: nil, meals: 0)])
        let b = NutritionHistory.macroEnergyShare([day(protein: 50, carbs: 100, fat: 20)])
        #expect(a?.protein == b?.protein)
        #expect(NutritionHistory.macroEnergyShare([day(protein: 50, carbs: nil, fat: 20)]) == nil)
        #expect(NutritionHistory.macroEnergyShare([]) == nil)
        #expect(NutritionHistory.macroEnergyShare([day(protein: 0, carbs: 0, fat: 0)]) == nil)
    }
}
