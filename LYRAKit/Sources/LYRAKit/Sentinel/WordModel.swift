import Foundation
import NaturalLanguage

/// Multinomial Naive Bayes over word lemmas and lemma pairs, trained in memory from the development split.
/// Small, deterministic and explainable: each category keeps word counts; prediction adds log-probabilities.
public struct JobWordModel: Sendable {
    let categories: [JobCategory]
    let logPrior: [JobCategory: Double]
    let logLikelihood: [JobCategory: [String: Double]]
    let unseen: [JobCategory: Double]

    /// Lowercased lemmas (Apple's NLTagger) plus adjacent pairs. Numbers are collapsed to "#".
    public static func features(_ m: IncomingMessage) -> [String] {
        let text = String((m.subject + ". " + m.body).prefix(2_000)).lowercased().replacingOccurrences(of: "’", with: "'")
        let tagger = NLTagger(tagSchemes: [.lemma])
        tagger.string = text
        var words: [String] = []
        tagger.enumerateTags(in: text.startIndex..<text.endIndex, unit: .word, scheme: .lemma,
                             options: [.omitPunctuation, .omitWhitespace]) { tag, range in
            var w = tag?.rawValue.lowercased() ?? String(text[range])
            if w.allSatisfy({ $0.isNumber || $0 == ":" || $0 == "." }) { w = "#" }
            words.append(w)
            return true
        }
        let pairs = zip(words, words.dropFirst()).map { "\($0)_\($1)" }
        return words + pairs
    }

    public init(training: [LabeledMessage], alpha: Double = 0.5) {
        var counts: [JobCategory: [String: Int]] = [:], totals: [JobCategory: Int] = [:], docs: [JobCategory: Int] = [:]
        var vocabulary = Set<String>()
        for lm in training {
            let f = Self.features(lm.message)
            docs[lm.label, default: 0] += 1
            for w in f { counts[lm.label, default: [:]][w, default: 0] += 1; totals[lm.label, default: 0] += 1; vocabulary.insert(w) }
        }
        categories = JobCategory.allCases.filter { docs[$0, default: 0] > 0 }
        let n = Double(training.count), v = Double(vocabulary.count)
        var lp: [JobCategory: Double] = [:], ll: [JobCategory: [String: Double]] = [:], un: [JobCategory: Double] = [:]
        for c in categories {
            lp[c] = log(Double(docs[c]!) / n)
            let denom = Double(totals[c, default: 0]) + alpha * v
            ll[c] = counts[c, default: [:]].mapValues { log((Double($0) + alpha) / denom) }
            un[c] = log(alpha / denom)
        }
        logPrior = lp; logLikelihood = ll; unseen = un
    }

    /// Shared model trained on the shipped development split (once, on first use).
    public static let shared: JobWordModel? = (try? LabeledMessage.developmentSplit()).map { JobWordModel(training: $0) }

    /// Posterior probabilities per category (softmax of log scores).
    public func probabilities(_ m: IncomingMessage) -> [JobCategory: Double] {
        let f = Self.features(m)
        var score: [JobCategory: Double] = [:]
        for c in categories {
            let table = logLikelihood[c]!, miss = unseen[c]!
            score[c] = f.reduce(logPrior[c]!) { $0 + (table[$1] ?? miss) }
        }
        let top = score.values.max() ?? 0
        let exp = score.mapValues { Foundation.exp($0 - top) }
        let z = exp.values.reduce(0, +)
        return exp.mapValues { $0 / z }
    }

    public func predict(_ m: IncomingMessage) -> (category: JobCategory, probability: Double) {
        let p = probabilities(m)
        let best = p.max { ($0.value, $1.key.rawValue) < ($1.value, $0.key.rawValue) }!
        return (best.key, best.value)
    }
}
