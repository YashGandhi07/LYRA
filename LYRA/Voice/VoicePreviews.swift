#if DEBUG
import Foundation
import LYRAKit

/// Debug only (-debugVoicePreviews YES): renders the same conversational passages in each stock voice through LYRA's
/// real pipeline (pronunciation, planning, Core ML rendering, the gaps between pieces) and writes 24 kHz WAV files to
/// Documents/voice-previews. Nothing is uploaded.
enum VoicePreviews {
    static let passages = [
        "Good morning. You've got a fairly light day. Your first meeting is at ten, and you're free after two, so this afternoon might be a good time to finish that report.",
        "I had a look at your week. Tuesday and Thursday are busy, but Wednesday is mostly open. If you want time for the gym, I'd block an hour that morning before anything else gets booked.",
        "Honestly, I think you're closer than you feel. You've already done the hard part. Take a short break, get some water, and then we can go through the last section together.",
        "That's a fair question. The short answer is yes, but it depends on timing. If you send it tonight, they'll see it first thing tomorrow, which usually works in your favour.",
    ]

    /// One short sample per delivery mode, with the kind of thing the user would have said first.
    static let styled: [(DeliveryStyle, String)] = [
        (.calm, "Okay. Let's not try to fix all of it tonight. Pick the one thing that matters most for tomorrow morning, and leave the rest for after lunch."),
        (.supportive, "I'm sorry, that's a frustrating result after the work you put in. It doesn't change how strong your application was. Do you want to look at the next deadline together?"),
        (.motivational, "You've written about two thirds of it already. Give the introduction twenty focused minutes, and then take a proper break."),
        (.celebratory, "Congratulations, that's a big one, and you earned it. When you're ready, I can put the start date and the paperwork deadlines in your calendar."),
    ]

    static func run() async {
        guard let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else { return }
        let out = docs.appending(path: "voice-previews")
        try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        do { try await NicoleEngine.shared.prepare() } catch { print("PREVIEWS: prepare failed \(error)"); return }
        var report: [String] = []
        for voice in NicoleEngine.availableVoices() {
            do { try await NicoleEngine.shared.useVoice(voice) } catch { report.append("\(voice): missing"); continue }
            var all: [Float] = []
            let items: [(DeliveryStyle, String)] = passages.map { (.professional, $0) } + styled
            for (i, item) in items.enumerated() {
                let (style, text) = item
                guard case .success(let pieces) = await NicoleEngine.shared.plan(text, use: .conversation),
                      let raw = await NicoleEngine.shared.renderAll(pieces, speed: 1, style: style) else {
                    report.append("\(voice) \(i + 1): could not render"); continue
                }
                let audio = raw.map { $0 * style.gain }   // playback loudness; the small pitch offset is applied live only
                all += audio + [Float](repeating: 0, count: 24_000)            // one second between passages
                report.append(String(format: "%@ %d (%@): %d pieces, %.1f s", voice, i + 1, style.rawValue, pieces.count, Double(audio.count) / 24_000))
            }
            try? wav(all).write(to: out.appending(path: "\(voice.replacingOccurrences(of: "af_", with: "")).wav"))
        }
        try? report.joined(separator: "\n").write(to: out.appending(path: "report.txt"), atomically: true, encoding: .utf8)
        print("PREVIEWS done:\n" + report.joined(separator: "\n"))
    }

    static func wav(_ samples: [Float], rate: Int = 24_000) -> Data {
        var d = Data()
        func u32(_ v: UInt32) { withUnsafeBytes(of: v.littleEndian) { d.append(contentsOf: $0) } }
        func u16(_ v: UInt16) { withUnsafeBytes(of: v.littleEndian) { d.append(contentsOf: $0) } }
        let bytes = UInt32(samples.count * 2)
        d.append(contentsOf: Array("RIFF".utf8)); u32(36 + bytes); d.append(contentsOf: Array("WAVEfmt ".utf8))
        u32(16); u16(1); u16(1); u32(UInt32(rate)); u32(UInt32(rate * 2)); u16(2); u16(16)
        d.append(contentsOf: Array("data".utf8)); u32(bytes)
        for s in samples { u16(UInt16(bitPattern: Int16(max(-1, min(1, s)) * 32_767))) }
        return d
    }
}
#endif
