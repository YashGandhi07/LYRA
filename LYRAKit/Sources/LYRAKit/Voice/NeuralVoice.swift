import Foundation

// Preparation for the neural voice (Nicole, Kokoro-82M Core ML). Nothing here loads or needs the model: it splits text
// to the model's limits, decides when Apple's voice must be used instead, and converts the model's 24 kHz audio to the
// 16 kHz LYRA uses for speakers and calls. The model itself is added only after the owner approves the download.

/// Splits text into pieces the model accepts: at most `maxUnits` phonemes per call (128 for kokoro_5s) and about
/// 5 seconds of audio. Splits at sentence ends first, then at clause punctuation, then between words; never inside a
/// word. `units` counts phonemes; until the real phonemizer is installed the caller passes an estimate.
public enum SpeechChunker {
    public static func chunks(_ text: String, maxUnits: Int, units: (String) -> Int) -> [String] {
        let clean = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard !clean.isEmpty, maxUnits > 0 else { return [] }
        var out: [String] = []
        for sentence in split(clean, at: ".!?") {
            if units(sentence) <= maxUnits { out.append(sentence); continue }
            var current = ""
            for clause in split(sentence, at: ",;:—") {
                let pieces = units(clause) <= maxUnits ? [clause] : byWords(clause, maxUnits: maxUnits, units: units)
                for p in pieces {
                    let joined = current.isEmpty ? p : current + " " + p
                    if units(joined) <= maxUnits { current = joined } else { if !current.isEmpty { out.append(current) }; current = p }
                }
            }
            if !current.isEmpty { out.append(current) }
        }
        return out
    }

    /// A conservative estimate for English until the phonemizer counts exactly: letters and digits, plus a margin.
    public static func estimatedPhonemes(_ s: String) -> Int {
        let n = s.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }.count
        return Int((Double(n) * 1.15).rounded(.up))
    }

    private static func split(_ s: String, at marks: String) -> [String] {
        var parts: [String] = [], cur = ""
        for ch in s {
            cur.append(ch)
            if marks.contains(ch) { let t = cur.trimmingCharacters(in: .whitespaces); if !t.isEmpty { parts.append(t) }; cur = "" }
        }
        let t = cur.trimmingCharacters(in: .whitespaces); if !t.isEmpty { parts.append(t) }
        return parts
    }

    private static func byWords(_ s: String, maxUnits: Int, units: (String) -> Int) -> [String] {
        var out: [String] = [], cur = ""
        for w in s.split(separator: " ").map(String.init) {
            let joined = cur.isEmpty ? w : cur + " " + w
            if units(joined) <= maxUnits || cur.isEmpty { cur = joined } else { out.append(cur); cur = w }
        }
        if !cur.isEmpty { out.append(cur) }
        return out                                   // a single word longer than the limit is kept whole
    }
}

/// Which voice speaks right now. Apple's voice is always available and is used whenever the neural voice would be
/// unsafe for the device or too slow for the moment.
public enum NeuralVoicePolicy {
    public enum Use: Sendable { case conversation, briefing, telephone }
    public enum Choice: Sendable, Equatable { case neural, apple(String) }

    public struct Health: Sendable, Equatable {
        public var installed: Bool
        public var failures: [Date] = []
        /// Seconds of compute per second of speech, measured on this device; nil until measured.
        public var realTimeFactor: Double?
        public init(installed: Bool, failures: [Date] = [], realTimeFactor: Double? = nil) {
            self.installed = installed; self.failures = failures; self.realTimeFactor = realTimeFactor
        }
        public mutating func recordFailure(now: Date) { failures = failures.filter { now.timeIntervalSince($0) < 600 } + [now] }
    }

    public static func choose(_ use: Use, health: Health, energy: EnergyState, freeMemoryMB: Int, now: Date) -> Choice {
        guard health.installed else { return .apple("Nicole isn't installed.") }
        if energy.thermal == .serious || energy.thermal == .critical { return .apple("The device is hot.") }
        if energy.lowPowerMode { return .apple("Low Power Mode is on.") }
        if freeMemoryMB < 300 { return .apple("Not enough free memory.") }
        if health.failures.filter({ now.timeIntervalSince($0) < 600 }).count >= 2 { return .apple("Nicole failed twice in 10 minutes.") }
        guard let rtf = health.realTimeFactor else { return use == .telephone ? .apple("Nicole's speed hasn't been measured yet.") : .neural }
        // A call can't wait: the voice must render at least twice as fast as it speaks. Elsewhere, faster than real time.
        if rtf > (use == .telephone ? 0.5 : 1.0) { return .apple("Nicole is too slow on this device right now.") }
        return .neural
    }
}

/// 24 kHz → 16 kHz (ratio 2:3) with a windowed-sinc low-pass at 7 kHz, so nothing above the 8 kHz limit folds back
/// as noise. Mono Float samples; stateless per call (each speech chunk is rendered and converted whole).
public enum Resample24to16 {
    static let taps: [Float] = {
        let n = 48, cutoff = 7_000.0 / 48_000.0          // normalized to the 48 kHz intermediate rate
        return (0..<n).map { i -> Float in
            let m = Double(i) - Double(n - 1) / 2
            let sinc = m == 0 ? 2 * cutoff : sin(2 * .pi * cutoff * m) / (.pi * m)
            let w = 0.42 - 0.5 * cos(2 * .pi * Double(i) / Double(n - 1)) + 0.08 * cos(4 * .pi * Double(i) / Double(n - 1))   // Blackman
            return Float(sinc * w * 2)                    // ×2 restores the gain lost by zero-stuffing
        }
    }()

    public static func convert(_ input: [Float]) -> [Float] {
        guard !input.isEmpty else { return [] }
        // Upsample ×2 by zero-stuffing, filter, keep every 3rd sample: 24k → 48k → 16k. Only the kept outputs are
        // computed.
        let up = input.count * 2, count = up / 3, half = taps.count / 2
        var out = [Float](repeating: 0, count: count)
        for o in 0..<count {
            let center = o * 3
            var acc: Float = 0
            for (k, t) in taps.enumerated() {
                let j = center + k - half
                guard j >= 0, j < up, j % 2 == 0 else { continue }
                acc += t * input[j / 2]
            }
            out[o] = acc
        }
        return out
    }
}

/// Limits of the kokoro_5s export, measured on the Mac on 16 Dec 2026 (docs/VOICE.md): the model accepts 128 phonemes
/// but renders at most 5 s (120,000 samples at 24 kHz). 13 phonemes gave 1.8 s; 76 phonemes hit the 5 s cap and were
/// cut off. So LYRA sends at most 40 phonemes per call, and treats a full-length result as possibly truncated:
/// that piece is split in half and rendered again, so no words are silently dropped.
public enum KokoroLimits {
    public static let maxSamples = 120_000
    public static let maxPhonemesPerCall = 40

    public static func isPossiblyTruncated(samples: Int) -> Bool { samples >= maxSamples }

    /// Splits a piece at the word boundary nearest its middle, for re-rendering after truncation. Nil for one word.
    public static func halves(_ text: String) -> (String, String)? {
        let words = text.split(separator: " ")
        guard words.count > 1 else { return nil }
        let mid = words.count / 2
        return (words[..<mid].joined(separator: " "), words[mid...].joined(separator: " "))
    }
}
