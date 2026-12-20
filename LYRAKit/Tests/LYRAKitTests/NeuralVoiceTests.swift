import Foundation
import Testing
@testable import LYRAKit

@Suite("Neural voice preparation")
struct NeuralVoiceTests {
    let count = SpeechChunker.estimatedPhonemes

    @Test func chunksRespectTheLimitAndKeepEveryWord() {
        let text = "Good morning, Yash. You have three things today: a lecture at nine, a lab report due at noon, and a call with your co-op advisor at four. The weather is mild, about eight degrees, with light rain after three o'clock, so take an umbrella!"
        let parts = SpeechChunker.chunks(text, maxUnits: 128, units: count)
        #expect(parts.count >= 2)
        #expect(parts.allSatisfy { count($0) <= 128 })
        #expect(parts.joined(separator: " ").split(separator: " ") == text.split(separator: " "))   // nothing lost or reordered
        #expect(parts.allSatisfy { !$0.hasPrefix(" ") && !$0.hasSuffix(" ") })
    }

    @Test func shortTextStaysWholeAndEmptyGivesNothing() {
        #expect(SpeechChunker.chunks("Done.", maxUnits: 128, units: count) == ["Done."])
        #expect(SpeechChunker.chunks("   \n ", maxUnits: 128, units: count).isEmpty)
        #expect(SpeechChunker.chunks("x", maxUnits: 0, units: count).isEmpty)
    }

    @Test func longClauseWithoutPunctuationSplitsBetweenWords() {
        let text = Array(repeating: "practice", count: 40).joined(separator: " ")
        let parts = SpeechChunker.chunks(text, maxUnits: 50, units: count)
        #expect(parts.allSatisfy { count($0) <= 50 } && parts.count > 1)
        #expect(parts.joined(separator: " ") == text)
        #expect(SpeechChunker.chunks("Supercalifragilisticexpialidociously", maxUnits: 5, units: count).count == 1)   // never splits a word
    }

    @Test func fallbackRules() {
        let now = Date(), cool = EnergyState(thermal: .nominal, lowPowerMode: false)
        var h = NeuralVoicePolicy.Health(installed: true, realTimeFactor: 0.3)
        #expect(NeuralVoicePolicy.choose(.conversation, health: h, energy: cool, freeMemoryMB: 900, now: now) == .neural)
        #expect(NeuralVoicePolicy.choose(.telephone, health: h, energy: cool, freeMemoryMB: 900, now: now) == .neural)
        for (energy, mem) in [(EnergyState(thermal: .serious, lowPowerMode: false), 900), (EnergyState(thermal: .critical, lowPowerMode: false), 900),
                              (EnergyState(thermal: .nominal, lowPowerMode: true), 900), (cool, 200)] {
            guard case .apple = NeuralVoicePolicy.choose(.conversation, health: h, energy: energy, freeMemoryMB: mem, now: now) else { Issue.record("not apple: \(energy) \(mem)"); continue }
        }
        h.realTimeFactor = 0.7                                         // fine for talk, too slow for a call
        #expect(NeuralVoicePolicy.choose(.briefing, health: h, energy: cool, freeMemoryMB: 900, now: now) == .neural)
        guard case .apple = NeuralVoicePolicy.choose(.telephone, health: h, energy: cool, freeMemoryMB: 900, now: now) else { Issue.record("slow call"); return }
        h.realTimeFactor = nil                                         // unmeasured: never on a call
        guard case .apple = NeuralVoicePolicy.choose(.telephone, health: h, energy: cool, freeMemoryMB: 900, now: now) else { Issue.record("unmeasured call"); return }
        var broken = NeuralVoicePolicy.Health(installed: true, realTimeFactor: 0.3)
        broken.recordFailure(now: now - 30); broken.recordFailure(now: now)
        guard case .apple = NeuralVoicePolicy.choose(.conversation, health: broken, energy: cool, freeMemoryMB: 900, now: now) else { Issue.record("after failures"); return }
        #expect(NeuralVoicePolicy.choose(.conversation, health: broken, energy: cool, freeMemoryMB: 900, now: now + 601) == .neural)   // recovers
        guard case .apple = NeuralVoicePolicy.choose(.conversation, health: .init(installed: false), energy: cool, freeMemoryMB: 900, now: now) else { Issue.record("not installed"); return }
    }

    func tone(_ hz: Double, rate: Double, seconds: Double) -> [Float] {
        (0..<Int(rate * seconds)).map { Float(sin(2 * .pi * hz * Double($0) / rate)) }
    }
    func rms(_ x: [Float]) -> Double { let s = x.dropFirst(100).dropLast(100); return sqrt(s.reduce(0) { $0 + Double($1 * $1) } / Double(s.count)) }

    @Test func resamplerKeepsSpeechBandAndRemovesAliasing() {
        let speech = Resample24to16.convert(tone(1_000, rate: 24_000, seconds: 0.5))
        #expect(speech.count == 8_000)                                  // 0.5 s at 16 kHz
        #expect(abs(rms(speech) - 0.7071) < 0.03)                       // 1 kHz passes at unity gain
        let high = Resample24to16.convert(tone(10_000, rate: 24_000, seconds: 0.5))   // would alias to 6 kHz
        #expect(20 * log10(rms(high) / 0.7071) < -40)                  // at least 40 dB down
        #expect(Resample24to16.convert([]).isEmpty)
    }
}

@Suite("Kokoro limits")
struct KokoroLimitsTests {
    @Test func truncationIsDetectedAndSplitAtAWordBoundary() {
        #expect(KokoroLimits.isPossiblyTruncated(samples: 120_000))
        #expect(!KokoroLimits.isPossiblyTruncated(samples: 70_200))      // measured 2.9 s clause
        let (a, b) = KokoroLimits.halves("You have three meetings today, and it will be sunny")!
        #expect(a + " " + b == "You have three meetings today, and it will be sunny")   // nothing lost
        #expect(a == "You have three meetings today," && KokoroLimits.halves("Hello") == nil)   // 10 words → 5 + 5
    }

    @Test func chunksStayUnderTheMeasuredLimit() {
        let text = "Good morning. You have three meetings today, and it will be sunny this afternoon with a light wind from the west."
        let units: (String) -> Int = { $0.count }   // characters as a stand-in for phonemes
        let chunks = SpeechChunker.chunks(text, maxUnits: KokoroLimits.maxPhonemesPerCall, units: units)
        #expect(chunks.allSatisfy { units($0) <= KokoroLimits.maxPhonemesPerCall })
        #expect(chunks.joined(separator: " ").split(separator: " ").count == text.split(separator: " ").count)
    }
}

@Suite("Pronunciation")
struct PronunciationTests {
    // Hand-written pronunciations in the dictionaries' notation (not copied from them).
    let d = PronunciationDictionary(entries: [
        "walk": "wˈɔk", "plan": "plˈæn", "make": "mˈAk", "run": "ɹˈʌn", "bus": "bˈʌs", "meeting": "mˈiɾɪŋ",
        "you": "ju", "have": "hæv", "three": "θɹˈi", "today": "tədˈA", "good": "ɡˈʊd", "morning": "mˈɔɹnɪŋ",
        "U": "jˈu", "S": "ˈɛs", "D": "dˈi", "A": "ˈA", "want": "wˈɑnt", "quick": "kwˈɪk", "city": "sˈɪɾi"])

    @Test func spokenTextHandWorked() {
        #expect(NumberWords.words(8421) == "eight thousand four hundred twenty-one")
        #expect(NumberWords.words(1_000_005) == "one million five")
        #expect(NumberWords.ordinal(16) == "sixteenth" && NumberWords.ordinal(22) == "twenty-second" && NumberWords.ordinal(40) == "fortieth")
        #expect(SpokenText.normalize("8,421 steps") == "eight thousand four hundred twenty-one steps")
        #expect(SpokenText.normalize("It's -0.9°C") == "It's minus zero point nine degrees Celsius")
        #expect(SpokenText.normalize("At 7:05 and 15:00") == "At seven oh five and three o'clock")
        #expect(SpokenText.normalize("Wednesday, December 16") == "Wednesday, December sixteenth")
        #expect(SpokenText.normalize("40% of 1800 kcal") == "forty percent of one thousand eight hundred calories")
        #expect(SpokenText.normalize("version 2.5") == "version two point five")
    }

    @Test func endingRules() {
        #expect(Pronouncer.word("walked", d) == "wˈɔkt")       // voiceless → t
        #expect(Pronouncer.word("wanted", d) == "wˈɑntᵻd")     // after t → ᵻd (dictionary notation); no flap after n
        #expect(Pronouncer.word("planned", d) == "plˈænd")     // doubled consonant
        #expect(Pronouncer.word("making", d) == "mˈAkɪŋ" && Pronouncer.word("running", d) == "ɹˈʌnɪŋ")
        #expect(Pronouncer.word("meetings", d) == "mˈiɾɪŋz" && Pronouncer.word("buses", d) == "bˈʌsᵻz")
        #expect(Pronouncer.word("walks", d) == "wˈɔks" && Pronouncer.word("cities", d) == "sˈɪɾiz")
        #expect(Pronouncer.word("quickly", d) == "kwˈɪkli")
        #expect(Pronouncer.word("meeting", d) == "mˈiɾɪŋ" && Pronouncer.word("waiting", PronunciationDictionary(entries: ["wait": "wˈAt"])) == "wˈAɾɪŋ")   // flap
        #expect(Pronouncer.word("USDA", d) == "jˈu ˈɛs dˈi ˈA")
        #expect(Pronouncer.word("Blorptastic", d) == nil)
    }

    @Test func oneVoicePerReply() {
        guard case .nicole(let p) = Pronouncer.plan("Good morning. You have three meetings today.", d) else { Issue.record("expected Nicole"); return }
        #expect(p.joined(separator: " ") == "ɡˈʊd mˈɔɹnɪŋ. ju hæv θɹˈi mˈiɾɪŋz tədˈA.")
        #expect(p.allSatisfy { $0.count <= KokoroLimits.maxPhonemesPerCall })
        // One unknown name sends the whole reply to Apple's voice, never half and half.
        #expect(Pronouncer.plan("Good morning, Yash. You have three meetings today.", d) == .apple(unknown: ["Yash"]))
        var custom = d
        custom.add(custom: "Yash", phonemes: "jˈæʃ")
        guard case .nicole = Pronouncer.plan("Good morning, Yash.", custom) else { Issue.record("custom name not used"); return }
    }
}

@Suite("English G2P port")
struct G2PEnglishTests {
    @Test func gruCellHandWorked() {
        typealias M = G2PEnglish.Matrix
        // Hidden size 1. Gates r, z = σ(0) = 0.5. n = tanh(1 + 0.5·2) = tanh 2 = 0.9640276; h' = 0.5·n + 0.5·1 = 0.9820138.
        let g = G2PEnglish.GRU(wih: M(rows: 3, cols: 1, [0, 0, 0]), whh: M(rows: 3, cols: 1, [0, 0, 2]), bih: [0, 0, 1], bhh: [0, 0, 0])
        #expect(abs(g.step([1], [1])[0] - 0.9820138) < 1e-6)
        // From h = 0: n = tanh 1 = 0.7615942; h' = 0.5·0.7615942 = 0.3807971.
        #expect(abs(g.step([1], [0])[0] - 0.3807971) < 1e-6)
    }

    @Test func readsNPY() throws {
        let header = "{'descr': '<f4', 'fortran_order': False, 'shape': (2,), }"
        var h = Array(header.utf8); while (10 + h.count + 1) % 64 != 0 { h.append(0x20) }; h.append(0x0A)
        var d = Data([0x93] + Array("NUMPY".utf8) + [1, 0, UInt8(h.count & 0xFF), UInt8(h.count >> 8)] + h)
        for f: Float in [1.5, -2] { var b = f.bitPattern.littleEndian; withUnsafeBytes(of: &b) { d.append(contentsOf: $0) } }
        let (shape, v) = try G2PEnglish.npy(d)
        #expect(shape == [2] && v == [1.5, -2])
        #expect(throws: G2PEnglish.G2PError.self) { try G2PEnglish.npy(d.dropLast()) }
    }

    @Test func arpabetToNicoleNotation() {
        #expect(G2PEnglish.misaki(["HH", "AH0", "L", "OW1"]) == "həlˈO")
        #expect(G2PEnglish.misaki(["AE0", "D", "V", "ER1", "S", "AH0", "T", "IY0"]) == "ædvˈɜɹsəɾi")    // flap t
        #expect(G2PEnglish.misaki(["T", "AA1", "P"]) == "tˈɑp")                                          // no flap at the start
    }
}
