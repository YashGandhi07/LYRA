import Foundation
import Testing
@testable import LYRAKit

@Suite("Reliability and recovery")
struct ReliabilityTests {
    final class Box: @unchecked Sendable { var store: [String: Data] = [:] }

    @Test func backoffIsBoundedAndGrows() {
        #expect((0...8).map(ReconnectBackoff.delay(afterFailures:)) == [0, 30, 60, 120, 240, 480, 600, 600, 600])
        #expect(ReconnectBackoff.delay(afterFailures: Int.max) == 600)
    }

    @Test func damagedSettingsAreKeptNotLost() {
        let b = Box()
        b.store["s"] = Data("{not json".utf8)
        let r = SafeStore.load(ProactiveCallSettings.self, key: "s", read: { b.store[$0] }, write: { b.store[$1] = $0 })
        guard case .damaged = r else { Issue.record("expected damaged"); return }
        #expect(b.store["s.unreadable"] == Data("{not json".utf8) && b.store["s"] != nil)   // original untouched
        // A second failure doesn't overwrite the first kept copy.
        b.store["s"] = Data("[]".utf8)
        _ = SafeStore.load(ProactiveCallSettings.self, key: "s", read: { b.store[$0] }, write: { b.store[$1] = $0 })
        #expect(b.store["s.unreadable"] == Data("{not json".utf8))
    }

    @Test func missingAndValidDataLoad() throws {
        let b = Box()
        guard case .missing = SafeStore.load(CallLedger.self, key: "l", read: { b.store[$0] }, write: { b.store[$1] = $0 }) else { Issue.record("missing"); return }
        b.store["l"] = try JSONEncoder().encode(CallLedger())
        guard case .loaded = SafeStore.load(CallLedger.self, key: "l", read: { b.store[$0] }, write: { b.store[$1] = $0 }) else { Issue.record("loaded"); return }
        #expect(b.store["l.unreadable"] == nil)
    }

    /// A restart between two trigger checks must not ring twice for the same appointment: the ledger survives as
    /// JSON and the policy refuses the repeat.
    @Test func noDuplicateCallAfterRestart() throws {
        var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "America/Toronto")!
        let now = cal.date(from: DateComponents(year: 2027, month: 3, day: 2, hour: 14))!
        var opts = ProactiveTriggerOptions(); opts.appointments = true
        var settings = ProactiveCallSettings(); settings.enabled = true
        let events = [CalendarEvent(title: "Seminar", start: now + 600, end: now + 4_000)]
        let reason = try #require(ProactiveTriggerPlanner.reasons(events: events, reminders: [], dataIsSample: false, options: opts, now: now, calendar: cal).first)
        #expect(ProactiveCallPolicy.decide(reason, settings: settings, ledger: CallLedger(), endpointPaired: true, now: now, calendar: cal) == .call)
        var ledger = CallLedger(); ledger.record(.init(date: now, reason: reason, outcome: nil), now: now)
        let restored = try JSONDecoder().decode(CallLedger.self, from: JSONEncoder().encode(ledger))     // app restarts
        let again = try #require(ProactiveTriggerPlanner.reasons(events: events, reminders: [], dataIsSample: false, options: opts, now: now + 300, calendar: cal).first)
        guard case .suppress = ProactiveCallPolicy.decide(again, settings: settings, ledger: restored, endpointPaired: true, now: now + 300, calendar: cal) else {
            Issue.record("would ring twice"); return
        }
    }

    /// Daylight saving: the scheduled daily call follows local time on the day clocks change.
    @Test func scheduledCallAcrossDaylightSaving() {
        var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "America/Toronto")!
        var opts = ProactiveTriggerOptions(); opts.scheduledCall = true; opts.scheduledHour = 8
        for day in [8, 9] {                                                   // 8 Mar 2026 is the spring-forward day
            let at = cal.date(from: DateComponents(year: 2026, month: 3, day: day, hour: 8, minute: 1))!
            #expect(ProactiveTriggerPlanner.reasons(events: [], reminders: [], dataIsSample: true, options: opts, now: at, calendar: cal).count == 1)
            #expect(cal.component(.hour, from: at) == 8)
        }
    }
}

@Suite("Signing expiry")
struct SigningExpiryTests {
    // A profile-shaped blob: binary bytes around an XML plist, as in embedded.mobileprovision.
    static func profile(_ iso: String) -> Data {
        var d = Data([0x30, 0x82, 0x01, 0x00])
        d.append(Data("""
        <?xml version="1.0" encoding="UTF-8"?><!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0"><dict><key>ExpirationDate</key><date>\(iso)</date><key>Name</key><string>x</string></dict></plist>
        """.utf8))
        d.append(Data([0x00, 0xA0, 0xFF]))
        return d
    }

    @Test func readsTheExpiry() throws {
        let e = try #require(SigningExpiry.expirationDate(provisioningProfile: Self.profile("2026-12-20T17:25:23Z")))
        #expect(e == ISO8601DateFormatter().date(from: "2026-12-20T17:25:23Z"))
        #expect(SigningExpiry.expirationDate(provisioningProfile: Data("not a profile".utf8)) == nil)
    }

    @Test func statesAndReminder() {
        let e = ISO8601DateFormatter().date(from: "2026-12-20T17:25:23Z")!
        #expect(SigningExpiry.state(expires: nil, now: e) == .notApplicable)
        #expect(SigningExpiry.state(expires: e, now: e.addingTimeInterval(-4 * 86_400)) == .valid(days: 4))
        #expect(SigningExpiry.state(expires: e, now: e.addingTimeInterval(-10 * 3600)) == .expiringSoon(hours: 10))
        #expect(SigningExpiry.state(expires: e, now: e.addingTimeInterval(1)) == .expired)
        #expect(SigningExpiry.reminderDate(expires: e, now: e.addingTimeInterval(-3 * 86_400)) == e.addingTimeInterval(-86_400))
        #expect(SigningExpiry.reminderDate(expires: e, now: e.addingTimeInterval(-3600)) == nil)
    }
}
