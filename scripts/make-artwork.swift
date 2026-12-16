// Renders LYRA's artwork procedurally: the iridescent orb (app icon, launch screen, in-app mark), the planet on Home,
// and the Daily Briefing landscapes for sunrise, day, sunset and night. Deterministic: same output every run.
//
// Build and run (compiled, because the noise is per pixel):
//   swiftc -O scripts/make-artwork.swift -o /tmp/make-artwork && /tmp/make-artwork LYRA/Assets.xcassets
import AppKit
import Foundation

// MARK: - Maths

struct V3 { var x, y, z: Double }
func dot(_ a: V3, _ b: V3) -> Double { a.x * b.x + a.y * b.y + a.z * b.z }
func norm(_ v: V3) -> V3 { let l = sqrt(dot(v, v)); return V3(x: v.x / l, y: v.y / l, z: v.z / l) }
func mix(_ a: Double, _ b: Double, _ t: Double) -> Double { a + (b - a) * t }
func clamp(_ v: Double, _ lo: Double = 0, _ hi: Double = 1) -> Double { min(max(v, lo), hi) }
func smooth(_ e0: Double, _ e1: Double, _ x: Double) -> Double { let t = clamp((x - e0) / (e1 - e0)); return t * t * (3 - 2 * t) }

struct RGB { var r, g, b: Double
    static func * (c: RGB, k: Double) -> RGB { RGB(r: c.r * k, g: c.g * k, b: c.b * k) }
    static func + (a: RGB, b: RGB) -> RGB { RGB(r: a.r + b.r, g: a.g + b.g, b: a.b + b.b) }
    func mixed(_ o: RGB, _ t: Double) -> RGB { RGB(r: mix(r, o.r, t), g: mix(g, o.g, t), b: mix(b, o.b, t)) }
}

/// Value noise with a fixed hash, so renders are reproducible.
func hash(_ x: Int, _ y: Int, _ seed: Int) -> Double {
    var h = UInt64(bitPattern: Int64(x &* 374_761_393 &+ y &* 668_265_263 &+ seed &* 2_147_483_647))
    h = (h ^ (h >> 13)) &* 1_274_126_177
    h ^= h >> 16
    return Double(h & 0xFFFF) / 65535.0
}
func noise(_ x: Double, _ y: Double, _ seed: Int) -> Double {
    let xi = Int(floor(x)), yi = Int(floor(y))
    let xf = x - floor(x), yf = y - floor(y)
    let u = xf * xf * (3 - 2 * xf), v = yf * yf * (3 - 2 * yf)
    let a = hash(xi, yi, seed), b = hash(xi + 1, yi, seed), c = hash(xi, yi + 1, seed), d = hash(xi + 1, yi + 1, seed)
    return mix(mix(a, b, u), mix(c, d, u), v)
}
func fbm(_ x: Double, _ y: Double, _ seed: Int, octaves: Int = 6) -> Double {
    var sum = 0.0, amp = 0.5, f = 1.0
    for o in 0..<octaves { sum += amp * noise(x * f, y * f, seed + o * 31); f *= 2.03; amp *= 0.5 }
    return sum
}

// MARK: - Image buffer

final class Canvas {
    let w: Int, h: Int
    var px: [Double]   // RGBA, 0…1, premultiplied on output
    init(_ w: Int, _ h: Int) { self.w = w; self.h = h; px = Array(repeating: 0, count: w * h * 4) }
    func set(_ x: Int, _ y: Int, _ c: RGB, _ a: Double = 1) {
        let i = (y * w + x) * 4
        px[i] = clamp(c.r); px[i + 1] = clamp(c.g); px[i + 2] = clamp(c.b); px[i + 3] = clamp(a)
    }
    func write(_ path: String, jpeg: Bool = false) {
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8, samplesPerPixel: 4,
                                   hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: w * 4, bitsPerPixel: 32)!
        let p = rep.bitmapData!
        for i in 0..<(w * h) {
            let a = px[i * 4 + 3]
            for k in 0..<3 { p[i * 4 + k] = UInt8(clamp(px[i * 4 + k] * a) * 255 + 0.5) }   // premultiplied
            p[i * 4 + 3] = UInt8(a * 255 + 0.5)
        }
        let data = jpeg ? rep.representation(using: .jpeg, properties: [.compressionFactor: 0.86])!
                        : rep.representation(using: .png, properties: [:])!
        try! data.write(to: URL(fileURLWithPath: path))
        print("wrote \(path)")
    }
}

// MARK: - Orb

/// Iridescent glass sphere: a dark core, swirling thin-film colours (teal, lavender, silver, a little rose) that
/// brighten towards the rim, a soft key light from the upper left and a crisp specular highlight.
func orbColour(nx: Double, ny: Double) -> (RGB, Double)? {
    let r2 = nx * nx + ny * ny
    guard r2 <= 1 else { return nil }
    let z = sqrt(1 - r2)
    let n = V3(x: nx, y: -ny, z: z)
    let fresnel = pow(1 - z, 2.2)
    // Domain-warped swirl field, wrapped on the sphere so it bends with the surface.
    let sx = nx / (0.6 + z * 0.4), sy = ny / (0.6 + z * 0.4)
    let wx = fbm(sx * 0.9 + 3.1, sy * 0.9 - 1.7, 11, octaves: 3)
    let wy = fbm(sx * 0.9 - 5.2, sy * 0.9 + 2.4, 17, octaves: 3)
    let field = fbm(sx * 0.8 + wx * 1.3, sy * 0.8 + wy * 1.3, 23, octaves: 3)
    let t = (field * 1.5 + nx * 0.45 - ny * 0.30 + 0.2).truncatingRemainder(dividingBy: 1)
    let palette = [RGB(r: 0.30, g: 0.78, b: 0.80), RGB(r: 0.62, g: 0.58, b: 0.95), RGB(r: 0.86, g: 0.88, b: 0.94),
                   RGB(r: 0.20, g: 0.22, b: 0.48), RGB(r: 0.78, g: 0.62, b: 0.82), RGB(r: 0.30, g: 0.78, b: 0.80)]
    let pos = (t < 0 ? t + 1 : t) * Double(palette.count - 1)
    let i = Int(pos), f = pos - Double(i)
    let film = palette[i].mixed(palette[min(i + 1, palette.count - 1)], smooth(0, 1, f))
    let core = RGB(r: 0.05, g: 0.05, b: 0.08)
    var c = core.mixed(film, 0.30 + 0.62 * clamp(fresnel * 1.3 + (field - 0.30) * 0.6))
    let light = norm(V3(x: -0.55, y: 0.62, z: 0.56))
    c = c * (0.55 + 0.55 * max(dot(n, light), 0))
    let refl = V3(x: 2 * dot(n, light) * n.x - light.x, y: 2 * dot(n, light) * n.y - light.y, z: 2 * dot(n, light) * n.z - light.z)
    let spec = pow(max(refl.z, 0), 60) * 0.95 + pow(max(refl.z, 0), 7) * 0.16
    c = c + RGB(r: 1, g: 1, b: 1) * spec
    c = c + RGB(r: 0.75, g: 0.80, b: 0.95) * pow(1 - z, 6) * 0.45          // thin silver rim
    let edge = smooth(1.0, 0.985, sqrt(r2))                                // anti-aliased edge
    return (c, edge)
}

func renderOrb(size: Int, path: String) {
    let cv = Canvas(size, size)
    let r = Double(size) * 0.47
    for y in 0..<size { for x in 0..<size {
        let nx = (Double(x) + 0.5 - Double(size) / 2) / r, ny = (Double(y) + 0.5 - Double(size) / 2) / r
        if let (c, a) = orbColour(nx: nx, ny: ny) { cv.set(x, y, c, a) }
    } }
    cv.write(path)
}

func renderIcon(size: Int, path: String) {
    let cv = Canvas(size, size)
    let r = Double(size) * 0.31
    let cx = Double(size) / 2, cy = Double(size) * 0.5
    for y in 0..<size { for x in 0..<size {
        let fx = Double(x) / Double(size), fy = Double(y) / Double(size)
        // Graphite with a faint lavender light behind the orb.
        var bg = RGB(r: 0.085, g: 0.088, b: 0.105).mixed(RGB(r: 0.030, g: 0.031, b: 0.040), fy)
        let d = hypot(Double(x) - cx, Double(y) - cy) / Double(size)
        bg = bg + RGB(r: 0.22, g: 0.20, b: 0.38) * (0.55 * exp(-pow(d / 0.30, 2)))
        bg = bg * (1 - 0.25 * pow(hypot(fx - 0.5, fy - 0.5) / 0.7, 2))       // vignette
        let nx = (Double(x) + 0.5 - cx) / r, ny = (Double(y) + 0.5 - cy) / r
        if let (c, a) = orbColour(nx: nx, ny: ny) { bg = bg.mixed(c, a) }
        cv.set(x, y, bg, 1)
    } }
    cv.write(path)
}

// MARK: - Planet

/// A dark planet seen almost from its night side: a thin lavender-blue crescent of sunlight on the left limb,
/// faint cloud bands inside the lit edge, and atmospheric haze spilling past the edge. Transparent background.
func renderPlanet(size: Int, path: String) {
    let cv = Canvas(size, size)
    let r = Double(size) * 0.40, cx = Double(size) * 0.5, cy = Double(size) * 0.5
    let light = norm(V3(x: -0.95, y: 0.28, z: -0.62))   // from behind and to the left
    for y in 0..<size { for x in 0..<size {
        let nx = (Double(x) + 0.5 - cx) / r, ny = (Double(y) + 0.5 - cy) / r
        let d = sqrt(nx * nx + ny * ny)
        let limbDir = max((-nx * 0.92 + -ny * 0.30) / max(d, 0.0001), 0)   // how much this edge faces the light
        if d > 1 {
            // Atmosphere outside the disc, strongest beside the lit limb.
            let haze = exp(-(d - 1) * 26) * (0.15 + 0.85 * pow(limbDir, 1.6))
            let c = RGB(r: 0.55, g: 0.52, b: 0.98).mixed(RGB(r: 0.72, g: 0.84, b: 1.0), 0.4)
            if haze > 0.004 { cv.set(x, y, c, haze * 0.9) }
            continue
        }
        let z = sqrt(1 - d * d)
        let n = V3(x: nx, y: -ny, z: z)
        let lambert = max(dot(n, light) + 0.04, 0)
        let clouds = fbm(nx * 3.2 + ny * 0.6, ny * 7.5, 41, octaves: 6)
        let bands = 0.5 + 0.5 * sin(ny * 9 + clouds * 4)
        var c = RGB(r: 0.035, g: 0.036, b: 0.055)                        // night side
        let surface = RGB(r: 0.20, g: 0.22, b: 0.40).mixed(RGB(r: 0.55, g: 0.55, b: 0.85), bands * clouds)
        c = c + surface * (pow(lambert, 1.4) * 1.3)
        let rim = pow(1 - z, 3.2) * pow(limbDir, 1.3)
        c = c + RGB(r: 0.62, g: 0.60, b: 1.0).mixed(RGB(r: 0.80, g: 0.90, b: 1.0), 0.35) * (rim * 1.6)
        let edge = smooth(1.0, 0.992, d)
        cv.set(x, y, c, edge + (1 - edge) * 0.0)
    } }
    cv.write(path)
}

// MARK: - Landscape

enum Phase: String, CaseIterable { case sunrise, day, sunset, night }

/// Layered mountains under a sky with lit clouds. Ridges get lighter and hazier with distance.
func renderLandscape(_ phase: Phase, w: Int, h: Int, path: String) {
    let cv = Canvas(w, h)
    let sky: [RGB], sunX: Double, sunY: Double, sunColour: RGB, sunStrength: Double
    switch phase {
    case .sunrise:
        sky = [RGB(r: 0.10, g: 0.10, b: 0.20), RGB(r: 0.30, g: 0.26, b: 0.46), RGB(r: 0.78, g: 0.52, b: 0.44), RGB(r: 1.0, g: 0.74, b: 0.45)]
        sunX = 0.80; sunY = 0.60; sunColour = RGB(r: 1.0, g: 0.80, b: 0.52); sunStrength = 1
    case .day:
        sky = [RGB(r: 0.16, g: 0.22, b: 0.40), RGB(r: 0.30, g: 0.40, b: 0.62), RGB(r: 0.55, g: 0.62, b: 0.78), RGB(r: 0.78, g: 0.80, b: 0.86)]
        sunX = 0.72; sunY = 0.16; sunColour = RGB(r: 1.0, g: 0.98, b: 0.92); sunStrength = 0.55
    case .sunset:
        sky = [RGB(r: 0.12, g: 0.09, b: 0.22), RGB(r: 0.38, g: 0.22, b: 0.42), RGB(r: 0.86, g: 0.42, b: 0.36), RGB(r: 1.0, g: 0.62, b: 0.32)]
        sunX = 0.22; sunY = 0.62; sunColour = RGB(r: 1.0, g: 0.66, b: 0.38); sunStrength = 1
    case .night:
        sky = [RGB(r: 0.02, g: 0.03, b: 0.07), RGB(r: 0.05, g: 0.06, b: 0.13), RGB(r: 0.10, g: 0.11, b: 0.22), RGB(r: 0.16, g: 0.16, b: 0.30)]
        sunX = 0.78; sunY = 0.20; sunColour = RGB(r: 0.86, g: 0.90, b: 1.0); sunStrength = 0.35
    }
    let ridges: [(base: Double, amp: Double, freq: Double, seed: Int, depth: Double)] = [
        (0.56, 0.10, 2.2, 101, 0.85), (0.63, 0.12, 3.1, 202, 0.60), (0.72, 0.11, 4.3, 303, 0.35), (0.83, 0.09, 6.0, 404, 0.0)]
    var heights = Array(repeating: [Double](repeating: 0, count: w), count: ridges.count)
    for (i, r) in ridges.enumerated() { for x in 0..<w {
        let fx = Double(x) / Double(w)
        let ridge = 1 - abs(fbm(fx * r.freq, Double(i) * 7.3, r.seed, octaves: 6) * 2 - 1)
        heights[i][x] = r.base - r.amp * pow(ridge, 1.6)
    } }
    let aspect = Double(w) / Double(h)
    for y in 0..<h { for x in 0..<w {
        let fx = Double(x) / Double(w), fy = Double(y) / Double(h)
        // Sky: four-stop vertical gradient.
        let t = clamp(fy / 0.68) * 3
        let k = min(Int(t), 2)
        var c = sky[k].mixed(sky[k + 1], smooth(0, 1, t - Double(k)))
        let sd = hypot((fx - sunX) * aspect, fy - sunY)
        c = c + sunColour * (sunStrength * (0.55 * exp(-pow(sd / 0.30, 2)) + 0.9 * exp(-pow(sd / 0.035, 2))))
        if phase == .night, hash(x, y, 7) > 0.9985, fy < 0.5 { c = c + RGB(r: 0.9, g: 0.9, b: 1) * 0.8 }
        // Clouds: soft fbm sheets, lit on the side facing the sun.
        let cl = fbm(fx * 3.4 * aspect * 0.5, fy * 7.0, 77, octaves: 6)
        let density = smooth(0.50, 0.78, cl) * (1 - smooth(0.32, 0.58, fy)) * (phase == .night ? 0.35 : 0.85)
        let lit = clamp(1 - sd * 1.4) * sunStrength
        let cloud = RGB(r: 0.36, g: 0.34, b: 0.50).mixed(sunColour, 0.25 + 0.6 * lit)
        c = c.mixed(cloud, density)
        // Mountains, far to near.
        for (i, r) in ridges.enumerated() where fy >= heights[i][x] {
            let base = phase == .night ? RGB(r: 0.03, g: 0.035, b: 0.07) : RGB(r: 0.07, g: 0.07, b: 0.13)
            let haze = c.mixed(sky[2], 0.5)
            var m = base.mixed(haze, r.depth * (phase == .night ? 0.35 : 0.62))
            let crest = exp(-(fy - heights[i][x]) * Double(h) / 6)          // thin lit crest
            m = m + sunColour * (crest * 0.12 * sunStrength * (1 - r.depth * 0.5))
            c = m
        }
        // Low mist in the valleys.
        c = c.mixed(sky[2], smooth(0.62, 0.9, fy) * 0.18 * (1 - smooth(0.9, 1.0, fy)))
        cv.set(x, y, c, 1)
    } }
    cv.write(path, jpeg: true)
}

// MARK: - Asset catalog output

let root = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "LYRA/Assets.xcassets"
func imageset(_ name: String, file: String) -> String {
    let dir = "\(root)/\(name).imageset"
    try! FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
    let json = """
    {
      "images" : [ { "filename" : "\(file)", "idiom" : "universal" } ],
      "info" : { "author" : "xcode", "version" : 1 }
    }

    """
    try! json.write(toFile: "\(dir)/Contents.json", atomically: true, encoding: .utf8)
    return "\(dir)/\(file)"
}

renderIcon(size: 1024, path: "\(root)/AppIcon.appiconset/icon-1024.png")
renderOrb(size: 768, path: imageset("Orb", file: "orb.png"))
renderPlanet(size: 1100, path: imageset("Planet", file: "planet.png"))
for p in Phase.allCases {
    renderLandscape(p, w: 1290, h: 760, path: imageset("Landscape-\(p.rawValue)", file: "landscape-\(p.rawValue).jpg"))
}
