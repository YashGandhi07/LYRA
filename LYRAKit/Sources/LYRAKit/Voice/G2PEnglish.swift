import Accelerate
import Foundation

// g2p_en (Kyubyong/g2p, Apache 2.0, commit c6439c2): a GRU encoder–decoder trained on the CMU Pronouncing
// Dictionary that spells out English words as ARPAbet. Re-implemented here in plain Swift on the CPU (no Core ML,
// so no GPU path), following the reference g2p.py step for step. Used by Nicole only for words her dictionaries
// lack, and only after passing the held-out evaluation in docs/VOICE.md.
public struct G2PEnglish: Sendable {
    public static let graphemes = ["<pad>", "<unk>", "</s>"] + "abcdefghijklmnopqrstuvwxyz".map(String.init)
    public static let phonemes = ["<pad>", "<unk>", "<s>", "</s>"] + [
        "AA0", "AA1", "AA2", "AE0", "AE1", "AE2", "AH0", "AH1", "AH2", "AO0", "AO1", "AO2", "AW0", "AW1", "AW2",
        "AY0", "AY1", "AY2", "B", "CH", "D", "DH", "EH0", "EH1", "EH2", "ER0", "ER1", "ER2", "EY0", "EY1", "EY2",
        "F", "G", "HH", "IH0", "IH1", "IH2", "IY0", "IY1", "IY2", "JH", "K", "L", "M", "N", "NG", "OW0", "OW1",
        "OW2", "OY0", "OY1", "OY2", "P", "R", "S", "SH", "T", "TH", "UH0", "UH1", "UH2", "UW", "UW0", "UW1", "UW2",
        "V", "W", "Y", "Z", "ZH"]

    public struct Matrix: Sendable {
        public let rows: Int, cols: Int
        public let v: [Float]
        public init(rows: Int, cols: Int, _ v: [Float]) { precondition(v.count == rows * cols); self.rows = rows; self.cols = cols; self.v = v }
        /// y = M · x  (M is rows × cols, row-major).
        func times(_ x: [Float]) -> [Float] {
            var y = [Float](repeating: 0, count: rows)
            vDSP_mmul(v, 1, x, 1, &y, 1, vDSP_Length(rows), 1, vDSP_Length(cols))
            return y
        }
        func row(_ i: Int) -> [Float] { Array(v[(i * cols)..<((i + 1) * cols)]) }
    }

    public struct GRU: Sendable {
        public let wih: Matrix, whh: Matrix, bih: [Float], bhh: [Float]
        public init(wih: Matrix, whh: Matrix, bih: [Float], bhh: [Float]) { self.wih = wih; self.whh = whh; self.bih = bih; self.bhh = bhh }
        /// PyTorch GRU cell: r, z = σ(W_i x + b_i + W_h h + b_h) [first two thirds]; n = tanh(W_in x + b_in + r ⊙ (W_hn h + b_hn));
        /// h' = (1 − z) ⊙ n + z ⊙ h.
        public func step(_ x: [Float], _ h: [Float]) -> [Float] {
            let H = h.count
            var gi = wih.times(x), gh = whh.times(h)
            vDSP_vadd(gi, 1, bih, 1, &gi, 1, vDSP_Length(gi.count))
            vDSP_vadd(gh, 1, bhh, 1, &gh, 1, vDSP_Length(gh.count))
            var out = [Float](repeating: 0, count: H)
            for k in 0..<H {
                let r = 1 / (1 + exp(-(gi[k] + gh[k])))
                let z = 1 / (1 + exp(-(gi[H + k] + gh[H + k])))
                let n = tanh(gi[2 * H + k] + r * gh[2 * H + k])
                out[k] = (1 - z) * n + z * h[k]
            }
            return out
        }
    }

    let encEmb: Matrix, decEmb: Matrix, fc: Matrix, fcB: [Float]
    let enc: GRU, dec: GRU

    public init(encEmb: Matrix, decEmb: Matrix, enc: GRU, dec: GRU, fc: Matrix, fcB: [Float]) {
        self.encEmb = encEmb; self.decEmb = decEmb; self.enc = enc; self.dec = dec; self.fc = fc; self.fcB = fcB
    }

    /// Loads the twelve arrays unpacked from checkpoint20.npz.
    public init(directory: URL) throws {
        func m(_ n: String) throws -> Matrix {
            let (shape, v) = try Self.npy(Data(contentsOf: directory.appending(path: n + ".npy")))
            guard shape.count == 2 else { throw G2PError.badFile(n) }
            return Matrix(rows: shape[0], cols: shape[1], v)
        }
        func b(_ n: String) throws -> [Float] { try Self.npy(Data(contentsOf: directory.appending(path: n + ".npy"))).1 }
        self.init(encEmb: try m("enc_emb"), decEmb: try m("dec_emb"),
                  enc: GRU(wih: try m("enc_w_ih"), whh: try m("enc_w_hh"), bih: try b("enc_b_ih"), bhh: try b("enc_b_hh")),
                  dec: GRU(wih: try m("dec_w_ih"), whh: try m("dec_w_hh"), bih: try b("dec_b_ih"), bhh: try b("dec_b_hh")),
                  fc: try m("fc_w"), fcB: try b("fc_b"))
        guard encEmb.rows == Self.graphemes.count, decEmb.rows == Self.phonemes.count, fc.rows == Self.phonemes.count,
              enc.whh.cols == encEmb.cols, fcB.count == fc.rows else { throw G2PError.badFile("shapes") }
    }

    public enum G2PError: Error, Equatable { case badFile(String) }

    /// A little-endian float32, C-order .npy file → (shape, values).
    public static func npy(_ d: Data) throws -> ([Int], [Float]) {
        let b = [UInt8](d)
        guard b.count > 10, b[0] == 0x93, String(bytes: b[1...5], encoding: .ascii) == "NUMPY" else { throw G2PError.badFile("magic") }
        let major = b[6]
        let headerLen = major == 1 ? Int(b[8]) | Int(b[9]) << 8 : Int(b[8]) | Int(b[9]) << 8 | Int(b[10]) << 16 | Int(b[11]) << 24
        let start = major == 1 ? 10 : 12
        guard start + headerLen <= b.count, let header = String(bytes: b[start..<(start + headerLen)], encoding: .ascii),
              header.contains("'<f4'"), header.contains("'fortran_order': False"),
              let open = header.range(of: "'shape': ("), let close = header[open.upperBound...].firstIndex(of: ")") else { throw G2PError.badFile("header") }
        let shape = header[open.upperBound..<close].split(separator: ",").compactMap { Int($0.trimmingCharacters(in: .whitespaces)) }
        let count = shape.reduce(1, *)
        let body = start + headerLen
        guard b.count - body == count * 4 else { throw G2PError.badFile("size") }
        var v = [Float](repeating: 0, count: count)
        _ = v.withUnsafeMutableBytes { d.copyBytes(to: $0, from: body..<(body + count * 4)) }
        return (shape, v.map { Float(bitPattern: $0.bitPattern.littleEndian) })
    }

    /// ARPAbet for a lower-case a–z word (at most 20 phonemes, as in the reference). Nil for other characters.
    public func arpabet(_ word: String) -> [String]? {
        let w = word.lowercased()
        guard !w.isEmpty, w.count <= 32, w.allSatisfy({ $0.isASCII && $0.isLetter }) else { return nil }
        let ids = w.map { Self.graphemes.firstIndex(of: String($0)) ?? 1 } + [2]
        var h = [Float](repeating: 0, count: enc.whh.cols)
        for i in ids { h = enc.step(encEmb.row(i), h) }
        var x = decEmb.row(2)                                    // <s>
        var out: [String] = []
        for _ in 0..<20 {
            h = dec.step(x, h)
            var logits = fc.times(h)
            vDSP_vadd(logits, 1, fcB, 1, &logits, 1, vDSP_Length(logits.count))
            var best: Float = 0; var idx: vDSP_Length = 0
            vDSP_maxvi(logits, 1, &best, &idx, vDSP_Length(logits.count))
            if idx == 3 { break }                                // </s>
            out.append(Self.phonemes[Int(idx)])
            x = decEmb.row(Int(idx))
        }
        return out
    }

    /// Kokoro's American phoneme notation (misaki), stress marks before the vowel. A t between a vowel (or r) and an
    /// unstressed vowel becomes the American flap ɾ, as the dictionaries write it ("adversity" → …əɾi).
    public static func misaki(_ arpa: [String]) -> String {
        var out = ""
        for (i, p) in arpa.enumerated() {
            if p == "T", i > 0, i + 1 < arpa.count {
                let prev = arpa[i - 1], next = arpa[i + 1]
                let prevVowelish = prev.last?.isNumber == true || prev == "R"
                if prevVowelish, next.last == "0" { out += "ɾ"; continue }
            }
            let base = p.filter(\.isLetter), stress = p.last.flatMap { $0.isNumber ? $0 : nil }
            let mark = stress == "1" ? "ˈ" : stress == "2" ? "ˌ" : ""
            let v: String? = switch base {
            case "AA": "ɑ"; case "AE": "æ"; case "AH": stress == "0" ? "ə" : "ʌ"; case "AO": "ɔ"; case "AW": "W"
            case "AY": "I"; case "EH": "ɛ"; case "ER": stress == "0" ? "əɹ" : "ɜɹ"; case "EY": "A"; case "IH": "ɪ"
            case "IY": "i"; case "OW": "O"; case "OY": "Y"; case "UH": "ʊ"; case "UW": "u"
            default: nil
            }
            if let v { out += mark + v; continue }
            out += [ "B": "b", "CH": "ʧ", "D": "d", "DH": "ð", "F": "f", "G": "ɡ", "HH": "h", "JH": "ʤ", "K": "k",
                     "L": "l", "M": "m", "N": "n", "NG": "ŋ", "P": "p", "R": "ɹ", "S": "s", "SH": "ʃ", "T": "t",
                     "TH": "θ", "V": "v", "W": "w", "Y": "j", "Z": "z", "ZH": "ʒ"][base] ?? ""
        }
        return out
    }
}
