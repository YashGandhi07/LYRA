import Foundation

// Module 3: deterministic planning and briefings. The facts and wording come from code, not from a model,
// so times and counts are always right. A model may only rephrase (see BriefingNarrator), and its text is
// checked against these facts.

public struct FreeBlock: Sendable, Equatable {
    public var start: Date
    public var end: Date
    public var minutes: Int { Int(end.timeIntervalSince(start) / 60) }
}

public struct RankedTask: Sendable, Equatable {
    public var item: ReminderItem
    public var score: Int
    public var reason: String
}

public enum Planner {
    /// Free time between timed events inside [dayStart, dayEnd] of `day`, at least `minimum` minutes long.
    public static func freeBlocks(_ events: [CalendarEvent], day: Date, from now: Date? = nil, calendar: Calendar,
                                  dayStartHour: Int = 8, dayEndHour: Int = 22, minimum: Int = 15) -> [FreeBlock] {
        let base = calendar.startOfDay(for: day)
        var cursor = calendar.date(bySettingHour: dayStartHour, minute: 0, second: 0, of: base)!
        let end = calendar.date(bySettingHour: dayEndHour, minute: 0, second: 0, of: base)!
        if let now, now > cursor { cursor = min(now, end) }
        var blocks: [FreeBlock] = []
        for e in events.filter({ !$0.isAllDay }).sorted(by: { $0.start < $1.start }) {
            if e.start > cursor { blocks.append(FreeBlock(start: cursor, end: min(e.start, end))) }
            cursor = max(cursor, e.end)
            if cursor >= end { break }
        }
        if cursor < end { blocks.append(FreeBlock(start: cursor, end: end)) }
        return blocks.filter { $0.minutes >= minimum }
    }

    /// Open tasks, most important first. Deterministic and explained.
    public static func prioritize(_ items: [ReminderItem], now: Date, calendar: Calendar) -> [RankedTask] {
        let endOfToday = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now))!
        return items.filter { !$0.isCompleted }.map { item -> RankedTask in
            var score = item.priority.rawValue * 10
            var reasons: [String] = []
            if let due = item.due {
                if due < now { score += 50; reasons.append("overdue") }
                else if due < endOfToday { score += 30; reasons.append("due today") }
                else if due < calendar.date(byAdding: .day, value: 3, to: endOfToday)! { score += 10; reasons.append("due soon") }
            }
            if item.priority == .high { reasons.append("high priority") }
            if item.estimatedMinutes <= 15 { score += 5; reasons.append("quick") }
            return RankedTask(item: item, score: score, reason: reasons.isEmpty ? "no deadline" : reasons.joined(separator: ", "))
        }
        .sorted { ($0.score, $1.item.title) > ($1.score, $0.item.title) }
    }

    /// Fits the top tasks into today's free time (first fit, in priority order). Suggestions only.
    public static func suggest(_ ranked: [RankedTask], into blocks: [FreeBlock], limit: Int = 4) -> [(RankedTask, Date)] {
        var free = blocks, out: [(RankedTask, Date)] = []
        for t in ranked where out.count < limit {
            guard let i = free.firstIndex(where: { $0.minutes >= t.item.estimatedMinutes }) else { continue }
            out.append((t, free[i].start))
            free[i].start = free[i].start.addingTimeInterval(TimeInterval(t.item.estimatedMinutes * 60))
        }
        return out
    }
}

public struct Briefing: Sendable, Equatable {
    public enum Kind: String, Sendable { case morning, evening, daily }
    public var kind: Kind
    public var lines: [String]
    public var isSimulated: Bool
    /// Every time and number that appears in the briefing (used to check any rephrasing).
    public var facts: Set<String>
    public var text: String { lines.joined(separator: " ") }
}

public enum BriefingBuilder {
    static func time(_ d: Date, _ calendar: Calendar) -> String {
        let f = DateFormatter()
        f.calendar = calendar; f.timeZone = calendar.timeZone; f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "h:mm a"
        return f.string(from: d)
    }

    static func dayName(_ d: Date, _ calendar: Calendar) -> String {
        let f = DateFormatter()
        f.calendar = calendar; f.timeZone = calendar.timeZone; f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "EEEE, MMMM d"
        return f.string(from: d)
    }

    /// Calendar/reminder text is data: control characters are removed and length is capped; it is quoted so it
    /// can never read as LYRA's own words.
    static func clean(_ s: String) -> String {
        let scalars = s.unicodeScalars.filter { $0.properties.generalCategory != .control && $0.properties.generalCategory != .format }
        let t = String(String.UnicodeScalarView(scalars)).replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
        return "“" + String(t.prefix(60)) + (t.count > 60 ? "…" : "") + "”"
    }

    public static func build(_ kind: Briefing.Kind, source: any PersonalDataSource, now: Date, calendar: Calendar) async throws -> Briefing {
        let today = DateInterval(start: calendar.startOfDay(for: now), duration: 86_400)
        let tomorrow = DateInterval(start: today.end, duration: 86_400)
        let events = try await source.events(in: today)
        let tasks = try await source.reminders()
        let ranked = Planner.prioritize(tasks, now: now, calendar: calendar)
        var lines: [String] = [], facts: Set<String> = []
        func t(_ d: Date) -> String { let s = time(d, calendar); facts.insert(s); return s }
        func n(_ i: Int) -> String { facts.insert(String(i)); return String(i) }

        switch kind {
        case .morning, .daily:
            if kind == .morning { lines.append("Good morning. It's \(dayName(now, calendar)).") }
            let upcoming = events.filter { $0.end > now }
            if upcoming.isEmpty { lines.append("You have nothing on your calendar for the rest of today.") }
            else {
                lines.append("You have \(n(upcoming.count)) event\(upcoming.count == 1 ? "" : "s") today.")
                let first = upcoming[0]
                lines.append("First up: \(clean(first.title)) at \(t(first.start))\(first.location.map { " (\(clean($0)))" } ?? "").")
                for e in upcoming.dropFirst().prefix(3) { lines.append("Then \(clean(e.title)) at \(t(e.start)).") }
                if upcoming.count > 4 { lines.append("And \(n(upcoming.count - 4)) more.") }
            }
            let overdue = ranked.filter { $0.reason.contains("overdue") }
            if !overdue.isEmpty { lines.append("\(n(overdue.count)) task\(overdue.count == 1 ? " is" : "s are") overdue, starting with \(clean(overdue[0].item.title)).") }
            if let top = ranked.first(where: { !$0.reason.contains("overdue") }) {
                lines.append("Top priority: \(clean(top.item.title)) (\(top.reason)).")
            }
            let blocks = Planner.freeBlocks(events, day: now, from: now, calendar: calendar, minimum: 30)
            if let b = blocks.max(by: { $0.minutes < $1.minutes }) {
                lines.append("Your longest free stretch is \(t(b.start)) to \(t(b.end)).")
            }
        case .evening:
            lines.append("Here's your evening summary.")
            let done = tasks.filter { $0.isCompleted && ($0.completedAt.map { today.contains($0) } ?? false) }
            lines.append(done.isEmpty ? "No tasks were marked done today." : "You finished \(n(done.count)) task\(done.count == 1 ? "" : "s"): \(done.prefix(3).map { clean($0.title) }.joined(separator: ", ")).")
            let open = ranked.filter { $0.item.due.map { $0 < today.end } ?? false }
            if !open.isEmpty { lines.append("Still open from today: \(n(open.count)), including \(clean(open[0].item.title)).") }
            let next = try await source.events(in: tomorrow)
            if let first = next.first { lines.append("Tomorrow starts with \(clean(first.title)) at \(t(first.start)).") }
            else { lines.append("Nothing is scheduled tomorrow yet.") }
        }
        if source.isSimulated { lines.append("(Sample data: calendar and reminders access hasn't been granted.)") }
        return Briefing(kind: kind, lines: lines, isSimulated: source.isSimulated, facts: facts)
    }
}

// MARK: - Optional rephrasing by the on-device model

public protocol BriefingRephrasing: Sendable {
    func rephrase(_ briefing: Briefing) async throws -> String
}

public enum BriefingNarrator {
    /// Uses the model's wording only if it is safe and faithful: every time and number it mentions must be one of
    /// the briefing's facts, it must keep every time, and it must pass ReplyGuard. Otherwise the deterministic text.
    public static func narrate(_ b: Briefing, with rephraser: (any BriefingRephrasing)?) async -> (text: String, usedModel: Bool) {
        guard let rephraser, let raw = try? await rephraser.rephrase(b) else { return (b.text, false) }
        let text = ReplyGuard.sanitize(raw, maxCharacters: 800).trimmingCharacters(in: CharacterSet(charactersIn: "\"“” "))
        guard text != ReplyGuard.fallback, !text.hasPrefix("I can't do things"), isFaithful(text, to: b),
              text != b.text else { return (b.text, false) }              // a verbatim copy adds nothing
        return (b.isSimulated && !text.contains("Sample data") ? text + " (Sample data.)" : text, true)
    }

    static let numberWords = ["zero", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten",
                              "eleven", "twelve", "thirteen", "fourteen", "fifteen", "sixteen", "seventeen", "eighteen",
                              "nineteen", "twenty"]

    /// "three tasks" is checked like "3 tasks" (a spelled-out number can't slip past the check).
    static func digitsForNumberWords(_ s: String) -> String {
        var out = s
        for (i, w) in numberWords.enumerated() {
            out = out.replacingOccurrences(of: "\\b\(w)\\b", with: String(i), options: [.regularExpression, .caseInsensitive])
        }
        return out
    }

    static func isFaithful(_ raw: String, to b: Briefing) -> Bool {
        let text = digitsForNumberWords(raw)
        let times = matches(#"\b\d{1,2}:\d{2}\s?[AP]M\b"#, in: text)
        let required = b.facts.filter { $0.contains(":") }
        guard Set(times).isSubset(of: b.facts), required.isSubset(of: Set(times)) else { return false }
        let numbers = matches(#"(?<![:\d])\b\d+\b(?!:)"#, in: text.replacingOccurrences(of: #"\b\d{1,2}:\d{2}\s?[AP]M\b"#, with: "", options: .regularExpression))
        let allowed = b.facts.union(b.lines.flatMap { matches(#"\b\d+\b"#, in: $0) })
        return Set(numbers).isSubset(of: allowed)
    }

    static func matches(_ pattern: String, in s: String) -> [String] {
        guard let re = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return [] }
        return re.matches(in: s, range: NSRange(s.startIndex..., in: s)).compactMap { Range($0.range, in: s).map { String(s[$0]).uppercased() } }
    }
}
