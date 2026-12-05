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
