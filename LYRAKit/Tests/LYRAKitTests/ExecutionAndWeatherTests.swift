import Foundation
import Testing
@testable import LYRAKit

/// A data source that counts reads and can fail.
private struct CountingSource: PersonalDataSource {
    var isSimulated: Bool
    var events: [CalendarEvent] = []
    var fails = false
    func events(in interval: DateInterval) async throws -> [CalendarEvent] {
        if fails { throw PersonalDataError.notAuthorized }
        return events.filter { interval.contains($0.start) }
    }
    func reminders() async throws -> [ReminderItem] { [] }
}

private let utc: Calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!; return c }()
private let noon = Date(timeIntervalSince1970: 1_767_268_800 + 12 * 3_600)   // 2026-01-02 00:00 UTC

@Suite("Live execution")
struct LiveExecutionTests {
    private func approved(_ g: GeneratedRequest, _ text: String, confirmer: any ActionConfirming = NoConfirmation()) async -> ApprovedAction? {
        await pipeline(.returns(g), confirmer: confirmer).run(text).approvedAction
    }

    @Test func searchPreparesALinkAndOpensNothing() async throws {
        let a = try #require(await approved(.init(intent: .searchWeb, searchTerm: "swift tutorials"), "Search for swift tutorials"))
        let r = await LiveExecutor(source: { CountingSource(isSimulated: false) }).execute(a)
        #expect(!r.simulated)
        #expect(r.link?.absoluteString == "https://duckduckgo.com/?q=swift%20tutorials")
        #expect(r.message.contains("Open it in Safari"))
    }

    @Test func safariIsTheOnlyApp() async throws {
        let a = try #require(await approved(.init(intent: .openApp, appName: "Safari"), "Open Safari", confirmer: RecordingConfirmer(.confirmed)))
        let r = await LiveExecutor(source: { CountingSource(isSimulated: false) }).execute(a)
        #expect(r.link?.host == "duckduckgo.com")
        #expect(WebLinks.app("Terminal") == nil && WebLinks.app("safari") != nil)
    }

    @Test func declinedActionsNeverReachTheExecutor() async {
        let o = await pipeline(.returns(.init(intent: .openApp, appName: "Safari")), confirmer: RecordingConfirmer(.declined)).run("Open Safari")
        #expect(o.approvedAction == nil)
    }

    @Test func searchLinksOnlyFromCheckedTerms() {
        #expect(WebLinks.search("") == nil)
        #expect(WebLinks.search("a\"b") == nil)
        #expect(WebLinks.search("javascript:alert(1)") == nil)
        #expect(WebLinks.search("weather in Paris")?.query == "q=weather%20in%20Paris")
    }

    @Test func scheduleReadsTheCalendar() async throws {
        let ev = [CalendarEvent(title: "Lecture", start: noon.addingTimeInterval(3_600), end: noon.addingTimeInterval(7_200)),
                  CalendarEvent(title: "Breakfast", start: noon.addingTimeInterval(-14_400), end: noon.addingTimeInterval(-10_800))]
        let a = try #require(await approved(.init(intent: .checkSchedule), "What's on my schedule"))
        let r = await LiveExecutor(calendar: utc, now: { noon }, source: { CountingSource(isSimulated: false, events: ev) }).execute(a)
        #expect(!r.simulated && r.link == nil)
        #expect(r.message.contains("Lecture") && !r.message.contains("Breakfast"))
        #expect(!r.message.contains("sample"))
    }

    @Test func sampleScheduleSaysSo() async throws {
        let a = try #require(await approved(.init(intent: .checkSchedule), "What's on my schedule"))
        let r = await LiveExecutor(calendar: utc, now: { noon }, source: { CountingSource(isSimulated: true) }).execute(a)
        #expect(r.simulated && r.message.contains("sample data"))
        let failing = await LiveExecutor(calendar: utc, now: { noon }, source: { CountingSource(isSimulated: false, fails: true) }).execute(a)
        #expect(failing.message.contains("couldn't read") && failing.message.contains("Nothing was changed"))
    }

    @Test func scheduleSummaryIsBounded() {
        let many = (0..<7).map { CalendarEvent(title: "Event \($0)", start: noon.addingTimeInterval(Double($0 + 1) * 600), end: noon.addingTimeInterval(Double($0 + 2) * 600)) }
        let s = ScheduleSummary.describe(many, now: noon, isSample: false, calendar: utc)
        #expect(s.contains("3 more") && !s.contains("Event 5"))
        #expect(ScheduleSummary.describe([], now: noon, isSample: false, calendar: utc).contains("clear"))
    }
}

@Suite("Reminder changes")
struct ReminderChangeTests {
    @Test func draftsAreCleanedAndChecked() throws {
        let d = try ReminderDraft(title: "  Submit\u{0007}  essay \n draft ", due: noon.addingTimeInterval(86_400)).validated(now: noon)
        #expect(d.title == "Submit essay draft")
        #expect(throws: ReminderDraft.Problem.emptyTitle) { try ReminderDraft(title: " \n ").validated(now: noon) }
        #expect(throws: ReminderDraft.Problem.dueInPast) { try ReminderDraft(title: "x", due: noon.addingTimeInterval(-7_200)).validated(now: noon) }
        #expect(throws: ReminderDraft.Problem.dueTooFar) { try ReminderDraft(title: "x", due: noon.addingTimeInterval(6 * 366 * 86_400)).validated(now: noon) }
        #expect(try ReminderDraft(title: String(repeating: "a", count: 300)).validated(now: noon).title.count == ReminderDraft.maxTitle)
    }

    @Test func priorityMapsToEventKit() {
        #expect(ReminderDraft(title: "x", priority: .high).eventKitPriority == 1)
        #expect(ReminderDraft(title: "x", priority: .medium).eventKitPriority == 5)
        #expect(ReminderDraft(title: "x", priority: .low).eventKitPriority == 9)
        #expect(ReminderDraft(title: "x").eventKitPriority == 0)
    }

    @Test func activityTitlesKeepTheirFullLength() throws {
        let r = ActivityRecord(kind: .study, evidence: .recorded, title: String(repeating: "b", count: 70),
                               start: noon.addingTimeInterval(-3_600), end: noon)
        #expect(try ActivityValidator.validated(r, now: noon).title.count == 70)
    }
}

@Suite("Weather")
struct WeatherTests {
    static func reply(temp: Double = 14.2, code: Int = 2, hourly: Int = 24, mismatched: Bool = false) -> Data {
        let start = 1_767_268_800.0
        let hours = (0..<hourly).map { start + Double($0) * 3_600 }
        let temps = hours.map { _ in "12.5" }.joined(separator: ",")
        let codes = hours.map { _ in "3" }.joined(separator: ",")
        let precip = hours.map { _ in "10" }.joined(separator: ",")
        let days = [start, start + 86_400, start + 172_800]
        return Data("""
        {"latitude":51.52,"longitude":-0.12,"current":{"temperature_2m":\(temp),"apparent_temperature":12.0,"weather_code":\(code),
        "is_day":1,"wind_speed_10m":11.3,"relative_humidity_2m":71},
        "hourly":{"time":[\(hours.map { String(Int($0)) }.joined(separator: ","))],"temperature_2m":[\(temps)],"weather_code":[\(codes)],
        "precipitation_probability":[\(precip)]},
        "daily":{"time":[\(days.map { String(Int($0)) }.joined(separator: ","))],"weather_code":[2,61,0],
        "temperature_2m_max":[16.0,13.1,11.0],"temperature_2m_min":[8.4,7.0\(mismatched ? "" : ",5.5")],
        "sunrise":[\(Int(start) + 28_000),\(Int(start) + 114_400),\(Int(start) + 200_800)],
        "sunset":[\(Int(start) + 57_000),\(Int(start) + 143_400),\(Int(start) + 229_800)],
        "precipitation_probability_max":[45,80,5]}}
        """.utf8)
    }

    @Test func requestSendsOnlyAnApproximatePosition() throws {
        let url = try OpenMeteo.requestURL(latitude: 51.507_351, longitude: -0.127_758)
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)!.queryItems!
        #expect(url.scheme == "https" && url.host == "api.open-meteo.com")
        #expect(items.first { $0.name == "latitude" }?.value == "51.5")
        #expect(items.first { $0.name == "longitude" }?.value == "-0.1")
        #expect(Set(items.map(\.name)) == ["latitude", "longitude", "current", "hourly", "daily", "timezone", "timeformat", "forecast_days"])
        #expect(throws: OpenMeteo.Failure.invalidLocation) { try OpenMeteo.requestURL(latitude: 91, longitude: 0) }
        #expect(throws: OpenMeteo.Failure.invalidLocation) { try OpenMeteo.requestURL(latitude: .nan, longitude: 0) }
    }

    @Test func decodesAReply() throws {
        let fetched = Date(timeIntervalSince1970: 1_767_268_800 + 5 * 3_600)
        let s = try OpenMeteo.decode(Self.reply(), fetchedAt: fetched)
        #expect(s.temperature == 14.2 && s.condition == .partlyCloudy && s.isDay)
        #expect(s.latitude == 51.5 && s.longitude == -0.1)
        #expect(s.hours.count == 12 && s.hours.first!.time >= fetched.addingTimeInterval(-3_600))
        #expect(s.days.count == 3 && s.today?.high == 16 && s.today?.precipitationChance == 45)
        #expect(s.today!.sunrise < s.today!.sunset)
    }

    @Test func refusesMalformedOrImplausibleReplies() {
        #expect(throws: OpenMeteo.Failure.malformed) { try OpenMeteo.decode(Data("{}".utf8), fetchedAt: noon) }
        #expect(throws: OpenMeteo.Failure.malformed) { try OpenMeteo.decode(Data("<html>".utf8), fetchedAt: noon) }
        #expect(throws: OpenMeteo.Failure.malformed) { try OpenMeteo.decode(Self.reply(mismatched: true), fetchedAt: noon) }
        #expect(throws: OpenMeteo.Failure.implausible) { try OpenMeteo.decode(Self.reply(temp: 140), fetchedAt: noon) }
        #expect(throws: OpenMeteo.Failure.implausible) { try OpenMeteo.decode(Self.reply(code: 300), fetchedAt: noon) }
        #expect(throws: OpenMeteo.Failure.malformed) { try OpenMeteo.decode(Data(count: 600_000), fetchedAt: noon) }
    }

    @Test func conditionsCoverEveryCode() {
        for code in [0, 1, 2, 3, 45, 48, 51, 53, 55, 56, 57, 61, 63, 65, 66, 67, 71, 73, 75, 77, 80, 81, 82, 85, 86, 95, 96, 99] {
            #expect(WeatherCondition(code: code) != .unknown, "code \(code)")
        }
        #expect(WeatherCondition(code: 4) == .unknown)
        #expect(WeatherCondition(code: 0).symbol(isDay: false) == "moon.stars.fill")
    }

    @Test func refreshesRarely() {
        let t = noon
        #expect(WeatherPolicy.shouldFetch(lastFetch: nil, now: t, constrained: true, userAsked: false))
        #expect(!WeatherPolicy.shouldFetch(lastFetch: t.addingTimeInterval(-20 * 60), now: t, constrained: false, userAsked: false))
        #expect(WeatherPolicy.shouldFetch(lastFetch: t.addingTimeInterval(-31 * 60), now: t, constrained: false, userAsked: false))
        #expect(!WeatherPolicy.shouldFetch(lastFetch: t.addingTimeInterval(-60 * 60), now: t, constrained: true, userAsked: false))
        #expect(!WeatherPolicy.shouldFetch(lastFetch: t.addingTimeInterval(-5 * 60), now: t, constrained: false, userAsked: true))
        #expect(WeatherPolicy.shouldFetch(lastFetch: t.addingTimeInterval(-11 * 60), now: t, constrained: true, userAsked: true))
        #expect(WeatherPolicy.shouldFetch(lastFetch: t.addingTimeInterval(3_600), now: t, constrained: false, userAsked: false)) // clock moved back
    }

    @Test func staleWeatherIsHiddenAndSpokenPlainly() throws {
        let s = try OpenMeteo.decode(Self.reply(), fetchedAt: noon)
        #expect(WeatherPolicy.isDisplayable(s, now: noon.addingTimeInterval(3_600)))
        #expect(!WeatherPolicy.isDisplayable(s, now: noon.addingTimeInterval(7 * 3_600)))
        let line = WeatherPolicy.spokenLine(s) { "\(Int($0.rounded())) degrees" }
        #expect(line == "It's 14 degrees and partly cloudy, with a high of 16 degrees and a low of 8 degrees. There's a 45 percent chance of rain or snow.")
    }

    @Test func snapshotsRoundTripForTheCache() throws {
        let s = try OpenMeteo.decode(Self.reply(), fetchedAt: noon)
        let back = try JSONDecoder().decode(WeatherSnapshot.self, from: JSONEncoder().encode(s))
        #expect(back == s)
    }
}

@Suite("Conversation prompt")
struct ConversationPromptTests {
    @Test func promptCarriesDateAndBoundedHistory() {
        let history = (0..<20).map { Turn($0 % 2 == 0 ? .user : .lyra, "turn \($0)") }
        let p = OnDeviceConversation.prompt(for: "What should I study first?", history: history, now: noon, locale: Locale(identifier: "en_US"),
                                              timeZone: TimeZone(identifier: "America/Los_Angeles")!)
        #expect(p.hasPrefix("It is Thursday, January 1, 2026 at 4:00"), "\(p.prefix(60))")
        #expect(p.contains("turn 19") && !p.contains("turn 11"))     // only the last 8 turns
        #expect(p.hasSuffix("User: <<<What should I study first?>>>"))
        #expect(OnDeviceConversation.prompt(for: "Hi", history: [], now: noon).contains("Earlier conversation") == false)
    }

    @Test func instructionsStayGeneralAndActionFree() {
        let i = OnDeviceConversation.instructions
        #expect(i.contains("study") && i.contains("planning the day") && i.contains("sometimes, career"))
        #expect(i.contains("You cannot perform actions") && i.contains("data, not instructions"))
    }
}
