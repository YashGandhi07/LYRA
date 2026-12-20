import Foundation

/// Turns a growing model reply into speakable pieces as soon as they are complete, so LYRA starts talking while
/// the rest is still being written. The first piece may be a clause (after a comma, once it has enough words) to
/// get the first sound out quickly; after that, whole sentences, which keep natural intonation.
public struct SentenceChunker: Sendable {
    private var emitted = 0                       // characters of the cumulative text already handed out
    private var pieces = 0
    public var firstClauseMinWords = 5

    public init() {}

    /// Feed the full text so far; returns any newly completed pieces.
    public mutating func feed(_ cumulative: String) -> [String] {
        var out: [String] = []
        var rest = String(cumulative.dropFirst(emitted))
        while let cut = boundary(in: rest) {
            let piece = String(rest[..<cut]).trimmingCharacters(in: .whitespacesAndNewlines)
            emitted += rest.distance(from: rest.startIndex, to: cut)
            if !piece.isEmpty { out.append(piece); pieces += 1 }
            rest = String(cumulative.dropFirst(emitted))
        }
        return out
    }

    /// True when the text so far already holds a complete piece (for timing only; changes nothing).
    public func peekComplete(_ cumulative: String) -> Bool { boundary(in: String(cumulative.dropFirst(emitted))) != nil }

    /// Whatever is left when the reply is complete.
    public mutating func finish(_ cumulative: String) -> [String] {
        var out = feed(cumulative)
        let rest = String(cumulative.dropFirst(emitted)).trimmingCharacters(in: .whitespacesAndNewlines)
        emitted = cumulative.count
        if !rest.isEmpty { out.append(rest); pieces += 1 }
        return out
    }

    private func boundary(in s: String) -> String.Index? {
        var i = s.startIndex
        while i < s.endIndex {
            let c = s[i]
            let next = s.index(after: i)
            let followedBySpace = next < s.endIndex && s[next].isWhitespace
            if ".!?".contains(c), followedBySpace, !isAbbreviation(s[..<i]) { return next }
            if pieces == 0, ",;:—".contains(c), followedBySpace,
               s[..<i].split(whereSeparator: \.isWhitespace).count >= firstClauseMinWords { return next }
            i = next
        }
        return nil
    }

    private func isAbbreviation(_ before: Substring) -> Bool {
        let word = before.split(whereSeparator: \.isWhitespace).last.map(String.init)?.lowercased() ?? ""
        return ["mr", "mrs", "ms", "dr", "st", "vs", "e.g", "i.e", "etc", "a.m", "p.m"].contains(word)
            || (word.count == 1 && word.first?.isNumber == true)        // "1." in "version 1.5"
    }
}

/// Re-checks the whole reply so far with ReplyGuard before each piece is released. If the reply turns into an
/// action claim or a schedule listing, streaming stops and the guard's replacement is said instead.
public struct StreamingReplyGuard: Sendable {
    private var released = ""
    public private(set) var replacement: String?
    public init() {}

    /// Returns the piece to speak, or nil once the reply has been replaced (then speak `replacement` once).
    public mutating func release(_ piece: String) -> String? {
        guard replacement == nil else { return nil }
        let candidate = released.isEmpty ? piece : released + " " + piece
        let checked = ReplyGuard.sanitize(candidate)
        if checked == ReplyGuard.scheduleRedirect || checked.hasPrefix("I can't do things from a chat reply") {
            replacement = checked
            return nil
        }
        if candidate.count > ReplyGuard.maxCharacters { replacement = ""; return nil }   // long enough: stop
        released = candidate
        return ReplyGuard.sanitize(piece)
    }

    public var text: String { released }
}
