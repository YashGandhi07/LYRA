// Renders LYRA's original cardholder artwork (the designs shipped with the app) as photographs of a studio-lit
// object: pebbled leather from a lit height field, raised stitching, painted edges, and a jacquard woven panel
// shaded thread by thread. Original artwork: the jacquard motif is LYRA's own concave four-point star; there is no
// lettering, monogram or third-party pattern. Proportions follow the approved reference (see docs/DESIGN.md).
//
//   swiftc -O scripts/make-cardholder.swift -o /tmp/make-cardholder && /tmp/make-cardholder LYRA/Assets.xcassets
//
// Output: CardholderWeave and CardholderLeather image sets, 2640 x 2400, no cards (the app draws live cards).

import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

// Geometry is laid out on a 1320 x 1200 frame; the image is rendered at K times that, evaluating the (continuous)
// materials at sub-frame positions, so grain, stitches and threads stay sharp on a 3x screen.
let K = 2.0
let W = Int(1320 * K), H = Int(1200 * K)
let s = 1320.0 / 900                                       // reference measured on a 900 x 818 crop
/// Slot lips of the Noir leather design (three separate slots, like a real slim holder).
let leatherLips = [258.0, 314.0, 371.0]

// Geometry, in pixels (reference fractions x size).
let holderL = 62 * s, holderR = 838 * s
let backTop = 113 * s, pocket = 253 * s, wovenTop = 370 * s, bottom = 733 * s
let bottomRadius = 44.0, topRadius = 30.0

// MARK: Noise

@inline(__always) func hash(_ i: Int, _ j: Int, _ seed: Int) -> UInt64 {
    var h = UInt64(bitPattern: Int64(i &* 73_856_093 ^ j &* 19_349_663 ^ seed &* 83_492_791))
    h ^= h >> 33; h &*= 0xff51_afd7_ed55_8ccd; h ^= h >> 33; h &*= 0xc4ce_b9fe_1a85_ec53; h ^= h >> 33
    return h
}
@inline(__always) func rnd(_ i: Int, _ j: Int, _ seed: Int) -> Double { Double(hash(i, j, seed) & 0xFFFFFF) / Double(0xFFFFFF) }

@inline(__always) func valueNoise(_ x: Double, _ y: Double, _ seed: Int) -> Double {
    let xi = Int(floor(x)), yi = Int(floor(y))
    let fx = x - floor(x), fy = y - floor(y)
    let u = fx * fx * (3 - 2 * fx), v = fy * fy * (3 - 2 * fy)
    let a = rnd(xi, yi, seed), b = rnd(xi + 1, yi, seed), c = rnd(xi, yi + 1, seed), d = rnd(xi + 1, yi + 1, seed)
    return (a + (b - a) * u) + ((c + (d - c) * u) - (a + (b - a) * u)) * v
}

@inline(__always) func fbm(_ x: Double, _ y: Double, _ seed: Int) -> Double {
    valueNoise(x, y, seed) * 0.5 + valueNoise(x * 2.03, y * 2.03, seed + 1) * 0.3 + valueNoise(x * 4.1, y * 4.1, seed + 2) * 0.2
}

/// Worley distances (nearest and second nearest feature point) on a jittered grid.
@inline(__always) func worley(_ x: Double, _ y: Double, cell: Double, seed: Int) -> (Double, Double) {
    let cx = Int(floor(x / cell)), cy = Int(floor(y / cell))
    var f1 = 1e9, f2 = 1e9
    for j in (cy - 1)...(cy + 1) {
        for i in (cx - 1)...(cx + 1) {
            let h = hash(i, j, seed)
            let px = (Double(i) + 0.1 + 0.8 * Double(h & 0xFFFF) / 65535) * cell
            let py = (Double(j) + 0.1 + 0.8 * Double((h >> 16) & 0xFFFF) / 65535) * cell
            let d = ((x - px) * (x - px) + (y - py) * (y - py)).squareRoot()
            if d < f1 { f2 = f1; f1 = d } else if d < f2 { f2 = d }
        }
    }
    return (f1, f2)
}

// MARK: Shapes

/// Signed distance to a rounded rectangle with separate top and bottom radii (negative inside).
@inline(__always) func roundedRect(_ x: Double, _ y: Double, _ l: Double, _ t: Double, _ r: Double, _ b: Double, top rt: Double, bottom rb: Double) -> Double {
    let rad = y < (t + b) / 2 ? rt : rb
    let cx = (l + r) / 2, cy = (t + b) / 2
    let hx = (r - l) / 2 - rad, hy = (b - t) / 2 - rad
    let qx = abs(x - cx) - hx, qy = abs(y - cy) - hy
    let ox = max(qx, 0), oy = max(qy, 0)
    return (ox * ox + oy * oy).squareRoot() + min(max(qx, qy), 0) - rad
}

// MARK: Leather

/// Leather surface height (pixels) at a point, for a panel whose boundary distance is `inside` (positive inward).
@inline(__always) func leatherHeight(_ x: Double, _ y: Double, seed: Int, inside: Double, stitchInset: Double?, stitchAlongX: Bool) -> Double {
    // Pebbles: Worley cells with soft rounded shoulders and fine grooves; two interleaved sizes, lightly warped.
    let wx = x + 2.5 * (fbm(x / 30, y / 30, seed + 10) - 0.5), wy = y + 2.5 * (fbm(x / 30 + 9, y / 30, seed + 11) - 0.5)
    let (a1, a2) = worley(wx, wy, cell: 11.5, seed: seed)
    let e1 = min(1, (a2 - a1) / 4.2)
    var h = e1 * e1 * (3 - 2 * e1)
    let (b1, b2) = worley(wx + 3.7, wy + 1.9, cell: 7.5, seed: seed + 3)
    let e2 = min(1, (b2 - b1) / 2.6)
    h = 0.72 * h + 0.28 * e2 * e2 * (3 - 2 * e2)
    h += 0.10 * max(0, 1 - pow(a1 / 7.5, 2))               // a slight dome on each pebble
    h += 0.18 * (fbm(x / 120, y / 120, seed + 5) - 0.5)   // gentle hide undulation
    h += 0.05 * (rnd(Int(x * 4), Int(y * 4), seed + 7) - 0.5)
    var height = h * 1.05 * min(1, max(0, inside) / 5)
    // Rolled edge: the leather turns down towards the cut edge.
    let e = max(0, 1 - inside / 11)
    height -= 7 * e * e
    // Saddle-style stitching: raised thread segments sitting in a line of pressed holes.
    if let inset = stitchInset {
        let off = inside - inset
        if abs(off) < 4 {
            let along = stitchAlongX ? x : y
            let period = 12.0
            let phase = along.truncatingRemainder(dividingBy: period) / period
            let pressed = -0.9 * max(0, 1 - abs(off) / 4)
            height += pressed
            if phase > 0.12 && phase < 0.88 && abs(off) < 1.7 {
                let across = cos(Double.pi / 2 * off / 1.7)
                let lengthwise = sin(Double.pi * (phase - 0.12) / 0.76)
                height += 2.2 * across * pow(lengthwise, 0.35)
            } else if abs(off) < 1.3 && (phase < 0.06 || phase > 0.94) {
                height -= 1.6                              // the hole
            }
        }
    }
    return height
}

// MARK: Jacquard

/// LYRA's star motif on a brick repeat: 0 ground, 1 figure, 2 silver-blue outline.
@inline(__always) func motif(_ x: Double, _ y: Double) -> Int {
    let T = 236.0
    func star(_ dx: Double, _ dy: Double) -> Int {
        let R = 0.455 * T
        let f = pow(abs(dx) / R, 0.62) + pow(abs(dy) / R, 0.62)
        if f < 0.86 { return 1 }
        if f < 1.0 { return 2 }
        return 0
    }
    let gx = x - holderL, gy = y - wovenTop + 40
    var best = 0
    for (ox, oy) in [(0.0, 0.0), (T / 2, T / 2)] {
        let tx = (gx - ox).truncatingRemainder(dividingBy: T), ty = (gy - oy).truncatingRemainder(dividingBy: T)
        let dx = tx < 0 ? tx + T : tx, dy = ty < 0 ? ty + T : ty
        for (cx, cy) in [(0.0, 0.0), (T, 0.0), (0.0, T), (T, T)] {
            let m = star(dx - cx, dy - cy)
            if m == 1 { return 1 }
            if m == 2 { best = 2 }
            // small diamond between stars
            if abs(dx - cx - T / 2) + abs(dy - cy) < 0.07 * T, best == 0 { best = 1 }
        }
    }
    return best
}

/// Linear-light colour of the woven panel at a point.
@inline(__always) func woven(_ x: Double, _ y: Double, inside: Double) -> (Double, Double, Double) {
    let warpPitch = 2.7, weftPitch = 3.3
    // The cloth is not perfectly flat or square to the cut: a low-frequency drape and a small skew.
    let dxw = 3.2 * (fbm(x / 160, y / 160, 61) - 0.5), dyw = 3.2 * (fbm(x / 160 + 4, y / 160, 62) - 0.5)
    let ang = -0.018
    let mx = (x + dxw) * cos(ang) - (y + dyw) * sin(ang), my = (x + dxw) * sin(ang) + (y + dyw) * cos(ang)
    let m = motif(mx, my)
    var c: (Double, Double, Double)
    if m == 0 {
        // Gold-beige warp floats: fine vertical ribs, each thread a lit cylinder.
        let id = Int(floor(x / warpPitch)), u = x / warpPitch - floor(x / warpPitch)
        let prof = sin(Double.pi * u)
        let tone = (0.84 + 0.30 * rnd(id, 0, 41)) * (0.9 + 0.2 * valueNoise(y / 37, Double(id) / 5, 43))
        let fibre = 0.9 + 0.2 * valueNoise(y / 2.2, Double(id) * 3.1, 42)
        let row = Int(floor(y / weftPitch))
        let tie = (row + id * 3) % 9 == 0 && rnd(id, row, 44) > 0.35
        let base = tie ? (0.30, 0.23, 0.15) : (0.55, 0.43, 0.27)
        let k = (0.28 + 0.85 * pow(prof, 0.7)) * tone * fibre
        let sheen = (tie ? 0.06 : 0.22) * pow(prof, 9)
        c = (base.0 * k + sheen, base.1 * k + sheen * 0.95, base.2 * k + sheen * 0.85)
    } else {
        // Weft floats: navy-black figure, silver-blue outline in short dashes, fuzzy like a cut pile.
        let id = Int(floor(y / weftPitch)), v = y / weftPitch - floor(y / weftPitch)
        let prof = sin(Double.pi * v)
        let col = Int(floor(x / warpPitch))
        let tie = (col + id * 4) % 7 == 0 && rnd(col, id, 45) > 0.4
        let fuzz = 0.75 + 0.5 * valueNoise(x / 1.6, Double(id) * 2.3, 51)
        var base = (0.010, 0.012, 0.018)
        var sheen = 0.03 * pow(prof, 6)
        if m == 2 {
            let dash = rnd(col / 2, id, 53) > 0.42
            if dash { base = (0.20, 0.25, 0.36); sheen = 0.22 * pow(prof, 8) }
        }
        if tie { base = (base.0 * 1.8 + 0.01, base.1 * 1.8 + 0.01, base.2 * 1.8 + 0.01) }
        let k = (0.35 + 0.8 * pow(prof, 0.6)) * fuzz
        c = (base.0 * k + sheen * 0.9, base.1 * k + sheen, base.2 * k + sheen * 1.1)
    }
    // Panel shading: soft key light from above, gentle pillowing, darker towards the bound edges.
    let t = (y - wovenTop) / (bottom - wovenTop)
    let light = 1.12 - 0.38 * t
    let edge = min(1, max(0, inside) / 26)
    let f = light * (0.38 + 0.62 * pow(edge, 0.6)) * (0.92 + 0.16 * fbm(x / 200, y / 140, 66))
    return (c.0 * f, c.1 * f, c.2 * f)
}

// MARK: Render

enum Lower { case weave, leather }

func render(_ lower: Lower) -> [UInt8] {
    var out = [UInt8](repeating: 255, count: W * H * 4)
    let L = (-0.28, -0.72, 0.64)
    let ln = (L.0 * L.0 + L.1 * L.1 + L.2 * L.2).squareRoot()
    let light = (L.0 / ln, L.1 / ln, L.2 / ln)
    let half = { () -> (Double, Double, Double) in
        let hx = light.0, hy = light.1, hz = light.2 + 1
        let n = (hx * hx + hy * hy + hz * hz).squareRoot(); return (hx / n, hy / n, hz / n)
    }()

    // Panels, back to front: (signed distance, seed, stitch inset, stitch runs along x).
    func panels(_ x: Double, _ y: Double) -> [(Double, Int, Double?, Bool, Bool)] {
        let back = roundedRect(x, y, holderL, backTop, holderR, bottom, top: topRadius, bottom: bottomRadius)
        let band = roundedRect(x, y, holderL, pocket, holderR, bottom, top: 5, bottom: bottomRadius)
        let sideStitch = min(x - holderL, holderR - x) < 30
        var list: [(Double, Int, Double?, Bool, Bool)] = [(back, 1, 13, !sideStitch && y < backTop + 30, false),
                                                         (band, 2, sideStitch ? 12 : nil, false, false)]
        switch lower {
        case .weave:
            let fabric = roundedRect(x, y, holderL + 10, wovenTop, holderR - 10, bottom - 10, top: 3, bottom: bottomRadius - 10)
            list.append((fabric, 0, nil, false, true))
        case .leather:
            // Separate slots: the first two lips sit above the main pocket's, each its own leather layer.
            list.removeLast()
            for (k, lip) in leatherLips.enumerated() {
                let slot = roundedRect(x, y, holderL, lip, holderR, bottom, top: 5, bottom: bottomRadius)
                list.append((slot, 4 + k, sideStitch ? 12 : nil, false, false))
            }
            let lowerBand = roundedRect(x, y, holderL, wovenTop, holderR, bottom, top: 5, bottom: bottomRadius)
            list.append((lowerBand, 3, 12, !sideStitch, false))
        }
        return list
    }

    for py in 0..<H {
        for px in 0..<W {
            let x = (Double(px) + 0.5) / K, y = (Double(py) + 0.5) / K
            // Studio backdrop: warm ivory sweep with a soft pool of light and the holder's contact shadow.
            let cx = (x - 660) / 1320, cy = (y - 504) / 1200
            var bg = 0.92 + 0.06 * (1 - min(1, (cx * cx + cy * cy) * 3))
            let sh = roundedRect(x, y - 16, holderL + 10, backTop + 30, holderR - 10, bottom, top: topRadius, bottom: bottomRadius)
            let shadow = 0.42 * exp(-max(0, sh) / 16) + 0.22 * exp(-max(0, sh) / 70)
            bg *= (1 - shadow)
            var col = (bg * 0.858, bg * 0.792, bg * 0.708)   // linear ivory #EFE5D8-ish
            // The holder's thickness: the camera sits slightly above, so the lower side wall shows as a dark band.
            let wall = roundedRect(x, y - 8, holderL + 1, backTop, holderR - 1, bottom, top: topRadius, bottom: bottomRadius)
            if wall < 0.8 && y > bottom - bottomRadius {
                let k = min(1, max(0, 0.8 - wall)), v = 0.006 + 0.010 * max(0, 1 - (y - bottom) / 8)
                col = (col.0 * (1 - k) + v * k, col.1 * (1 - k) + v * k, col.2 * (1 - k) + v * k)
            }

            let list = panels(x, y)
            if let top = list.lastIndex(where: { $0.0 < 0.8 }) {
                let p = list[top]
                let inside = -p.0
                let cover = min(1, max(0, 0.8 - p.0))           // anti-aliased edge
                var c: (Double, Double, Double)
                if p.1 == 0 {
                    c = woven(x, y, inside: inside)
                } else {
                    let seed = p.1 * 101
                    func hAt(_ ax: Double, _ ay: Double) -> Double {
                        let pl = panels(ax, ay)[top]
                        return leatherHeight(ax, ay, seed: seed, inside: -pl.0, stitchInset: pl.2, stitchAlongX: pl.3)
                    }
                    let h0 = hAt(x, y)
                    let e = 0.5
                    let dx = (hAt(x + e, y) - hAt(x - e, y)) / (2 * e), dy = (hAt(x, y + e) - hAt(x, y - e)) / (2 * e)
                    let nl = (dx * dx + dy * dy + 1).squareRoot()
                    let n = (-dx / nl, -dy / nl, 1 / nl)
                    let diff = max(0, n.0 * light.0 + n.1 * light.1 + n.2 * light.2)
                    let nh = max(0, n.0 * half.0 + n.1 * half.1 + n.2 * half.2)
                    let softbox = exp(-pow((y - backTop - 60) / 260, 2))     // broad reflection of the overhead softbox
                    let spec = 0.022 * pow(nh, 16) + 0.035 * pow(nh, 70) + 0.028 * softbox * pow(nh, 5)
                    let ao = 0.55 + 0.45 * min(1, max(0, (h0 + 1) / 3.2))
                    let key = 1.18 - 0.42 * (y - backTop) / (bottom - backTop)
                    let albedo = 0.0150 + 0.003 * fbm(x / 60, y / 60, seed)
                    var v = albedo * (0.45 + 1.25 * diff) * ao * key + spec * key
                    // Painted edge: glossy, slightly lighter where it faces the light.
                    if inside < 2.2 { v = 0.006 + 0.03 * max(0, -n.1) }
                    // A pocket lip catches the key light along its top.
                    if p.1 >= 2, inside < 3, y < bottom - bottomRadius { v += 0.035 * max(0, 1 - inside / 3) }
                    c = (v, v * 0.985, v * 0.97)
                }
                col = (col.0 * (1 - cover) + c.0 * cover, col.1 * (1 - cover) + c.1 * cover, col.2 * (1 - cover) + c.2 * cover)
                // Occlusion on the back panel just above the pocket lip, where the layers meet.
                let lipsAbove = lower == .leather ? leatherLips : [pocket]
                for lip in lipsAbove { let d = lip - y; if d > 0 && d < 12 && top < list.count - 1 { let k = 1 - 0.4 * (1 - d / 12); col = (col.0 * k, col.1 * k, col.2 * k) } }
                if top == 2 && lower == .weave {
                    // thin leather piping where the woven panel meets the band
                    if abs(y - wovenTop) < 1.4 { col = (0.004, 0.004, 0.004) }
                }
            }

            func srgb(_ v: Double) -> UInt8 {
                let c = max(0, min(1, v))
                let e = c <= 0.003_130_8 ? 12.92 * c : 1.055 * pow(c, 1 / 2.4) - 0.055
                return UInt8(max(0, min(255, (e * 255).rounded())))
            }
            let i = (py * W + px) * 4
            let grain = 0.0009 * (rnd(px, py, 77) - 0.5) * (1 + 6 * min(col.0, 0.05))
            col = (col.0 + grain, col.1 + grain, col.2 + grain)
            out[i] = srgb(col.0); out[i + 1] = srgb(col.1); out[i + 2] = srgb(col.2); out[i + 3] = 255
        }
    }
    // A touch of lens softness, as in a photograph (light 3 x 3 blur).
    var soft = out
    for py in 1..<(H - 1) {
        for px in 1..<(W - 1) {
            for ch in 0..<3 {
                var acc = 0.0
                for (dx, dy, w) in [(0, 0, 0.52), (1, 0, 0.09), (-1, 0, 0.09), (0, 1, 0.09), (0, -1, 0.09), (1, 1, 0.03), (-1, 1, 0.03), (1, -1, 0.03), (-1, -1, 0.03)] {
                    acc += w * Double(out[((py + dy) * W + px + dx) * 4 + ch])
                }
                soft[(py * W + px) * 4 + ch] = UInt8(min(255, max(0, acc.rounded())))
            }
        }
    }
    return soft
}

func write(_ px: [UInt8], to url: URL) {
    var data = px
    let ctx = CGContext(data: &data, width: W, height: H, bitsPerComponent: 8, bytesPerRow: W * 4,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    let img = ctx.makeImage()!
    let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.jpeg.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(dest, img, [kCGImageDestinationLossyCompressionQuality: 0.9] as CFDictionary)
    CGImageDestinationFinalize(dest)
}

let assets = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "LYRA/Assets.xcassets")
for (name, lower) in [("CardholderWeave", Lower.weave), ("CardholderLeather", Lower.leather)] {
    let dir = assets.appendingPathComponent("\(name).imageset")
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let file = name.lowercased() + ".jpg"
    write(render(lower), to: dir.appendingPathComponent(file))
    let json = """
    {
      "images" : [ { "filename" : "\(file)", "idiom" : "universal" } ],
      "info" : { "author" : "xcode", "version" : 1 }
    }
    """
    try? json.write(to: dir.appendingPathComponent("Contents.json"), atomically: true, encoding: .utf8)
    print("wrote", name)
}
