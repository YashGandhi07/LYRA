import Foundation

// Productivity tracking. Only activity LYRA can honestly know about is counted:
//  - measured:  timed by LYRA itself (a focus or study session run in the app), or a completion date from Reminders
//  - recorded:  entered by the user after the fact ("I studied for 45 minutes")
//  - scheduled: taken from the calendar. A scheduled meeting is NOT proof it happened, so it is shown separately
//               and never counts towards the productivity score.
// LYRA has no access to Screen Time, other apps' usage, Messages, calls or Mail, and doesn't pretend to.

public enum ActivityKind: String, Codable, Sendable, CaseIterable, Identifiable {
    case focus, study, deepWork, meeting, task, automation
    public var id: String { rawValue }
    public var label: String {
        switch self {
        case .focus: "Focus"
        case .study: "Study"
        case .deepWork: "Deep work"
        case .meeting: "Meetings"
        case .task: "Tasks"
        case .automation: "Automations"
        }
    }
    /// Kinds that are time spent working (meetings are kept apart because they are only scheduled).
    public var isWorkTime: Bool { self == .focus || self == .study || self == .deepWork }
}

public enum Evidence: String, Codable, Sendable, CaseIterable {
    case measured, recorded, scheduled
    public var label: String {
        switch self {
        case .measured: "Measured by LYRA"
        case .recorded: "Recorded by you"
        case .scheduled: "Scheduled in Calendar"
        }
    }
}

public struct ActivityRecord: Codable, Sendable, Equatable, Identifiable {
    public var id: UUID
    public var kind: ActivityKind
    public var evidence: Evidence
    public var title: String
    public var start: Date
    public var end: Date

    public init(id: UUID = UUID(), kind: ActivityKind, evidence: Evidence, title: String, start: Date, end: Date) {
        self.id = id; self.kind = kind; self.evidence = evidence; self.title = title; self.start = start; self.end = end
    }

    public var duration: TimeInterval { max(end.timeIntervalSince(start), 0) }
    public var minutes: Double { duration / 60 }
}

public enum ActivityValidationError: Error, Equatable, Sendable {
    case endsBeforeStart, tooLong, inTheFuture, tooOld, scheduledNotAllowed
}

public enum ActivityValidator {
    /// One session can't be longer than this; anything longer is almost certainly a forgotten timer.
    public static let maxDuration: TimeInterval = 12 * 3600
    public static let maxAge: TimeInterval = 400 * 86_400
    public static let maxTitleLength = 80

    /// Checks a record before it is stored, and returns it with a cleaned title. Calendar meetings are never
    /// stored (they are read from the calendar when needed), so scheduled records are refused here.
    public static func validated(_ r: ActivityRecord, now: Date) throws -> ActivityRecord {
        guard r.evidence != .scheduled else { throw ActivityValidationError.scheduledNotAllowed }
        guard r.end > r.start else { throw ActivityValidationError.endsBeforeStart }
        guard r.duration <= maxDuration else { throw ActivityValidationError.tooLong }
        guard r.end <= now.addingTimeInterval(60) else { throw ActivityValidationError.inTheFuture }
        guard r.start >= now.addingTimeInterval(-maxAge) else { throw ActivityValidationError.tooOld }
        var clean = r
        let t = UserName.normalized(r.title, limit: maxTitleLength)   // name rules: no control characters, single spaces
        clean.title = String((t.isEmpty ? r.kind.label : t).prefix(maxTitleLength))
        return clean
    }
}

/// The stored history: a versioned list, pruned to the last 400 days and at most 20,000 records.
/// The app writes `encoded()` to a file; this type never touches storage.
public struct ActivityArchive: Codable, Sendable, Equatable {
    public static let currentVersion = 1
    public static let maxRecords = 20_000

    public var version: Int
    public private(set) var records: [ActivityRecord]

    public init(records: [ActivityRecord] = []) { version = Self.currentVersion; self.records = records }

    public mutating func add(_ record: ActivityRecord, now: Date) throws {
        let r = try ActivityValidator.validated(record, now: now)
        records.removeAll { $0.id == r.id }
        records.append(r)
        prune(now: now)
    }

    public mutating func remove(id: UUID) { records.removeAll { $0.id == id } }

    mutating func prune(now: Date) {
        let cutoff = now.addingTimeInterval(-ActivityValidator.maxAge)
        records = records.filter { $0.start >= cutoff }.sorted { $0.start < $1.start }
        if records.count > Self.maxRecords { records.removeFirst(records.count - Self.maxRecords) }
    }

    public func encoded() throws -> Data {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = [.sortedKeys]
        return try e.encode(self)
    }

    /// Reads a stored archive. A newer, unknown version is refused rather than misread.
    public static func decode(_ data: Data) throws -> ActivityArchive {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        let a = try d.decode(ActivityArchive.self, from: data)
        guard a.version <= currentVersion else { throw DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "Archive version \(a.version) is newer than this app")) }
        return a
    }
}
