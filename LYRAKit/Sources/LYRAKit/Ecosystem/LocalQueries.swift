import Foundation

/// Questions the app answers from its own in-memory state, without the model and without any action.
/// Deliberately narrow: a question about career updates. Anything that asks LYRA to *do* something (search,
/// open, send…) is never matched, so it still goes through the full request pipeline.
public enum LocalQueries {
    static let topic = ["job", "jobs", "career", "interview", "interviews", "recruiter", "recruiters", "offer", "offers",
                        "application", "applications", "sentinel"]
    static let asking = ["update", "updates", "news", "new", "any", "latest", "anything"]
    static let actions = ["search", "open", "find", "look", "google", "browse", "send", "reply", "email", "call", "text",
                          "delete", "remove", "apply", "add", "schedule", "book", "create", "set", "write"]

    public static func isCareerUpdatesQuestion(_ text: String) -> Bool {
        let words = text.lowercased().split { !$0.isLetter }.map(String.init)
        guard words.count <= 14 else { return false }
        let set = Set(words)
        return !set.isDisjoint(with: topic) && !set.isDisjoint(with: asking) && set.isDisjoint(with: actions)
    }
}

/// A live card the app attaches under LYRA's reply: today's schedule or the prioritised task list. A card only
/// shows data; it never performs anything, so it is offered for questions, not for requests to change things.
public enum ResponseCard: String, Sendable, Equatable {
    case schedule, tasks

    static let scheduleWords: Set<String> = ["schedule", "calendar", "agenda", "meeting", "meetings", "event", "events", "busy", "free"]
    static let taskWords: Set<String> = ["task", "tasks", "reminder", "reminders", "todo", "priorities", "priority", "overdue", "due", "first"]
    static let changes: Set<String> = ["add", "create", "book", "set", "delete", "remove", "cancel", "move", "send", "reply", "email",
                                       "call", "text", "open", "search", "write"]

    /// The card for a question, or nil. "What's on my schedule?" → schedule. "What should I focus on first?" → tasks.
    public static func `for`(_ text: String) -> ResponseCard? {
        let words = Set(text.lowercased().split { !$0.isLetter }.map(String.init))
        guard words.count <= 16, words.isDisjoint(with: changes) else { return nil }
        if !words.isDisjoint(with: scheduleWords) { return .schedule }
        if !words.isDisjoint(with: taskWords) { return .tasks }
        return nil
    }
}
