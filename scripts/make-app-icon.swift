// Draws LYRA's app icon: the pink-to-lavender wave on a deep plum background with a soft violet glow.
// The same flowing mark as LYRAWave in LYRA/Design/Theme.swift, drawn as a tapered ribbon so it reads at small sizes.
// Usage: swift scripts/make-app-icon.swift LYRA/Assets.xcassets/AppIcon.appiconset/icon-1024.png
// then the Mac sizes: for s in 16 32 64 128 256 512 1024; do sips -z $s $s icon-1024.png --out mac-$s.png; done
// (1024×1024, opaque, as iOS requires)
import AppKit
import CoreGraphics

let size = 1024.0
let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "icon-1024.png"
let space = CGColorSpace(name: CGColorSpace.sRGB)!
guard let ctx = CGContext(data: nil, width: Int(size), height: Int(size), bitsPerComponent: 8, bytesPerRow: 0,
                          space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { fatalError("no context") }

func rgb(_ r: Double, _ g: Double, _ b: Double, _ a: Double = 1) -> CGColor { CGColor(srgbRed: r, green: g, blue: b, alpha: a) }
func gradient(_ colors: [CGColor], _ locations: [CGFloat]) -> CGGradient {
    CGGradient(colorsSpace: space, colors: colors as CFArray, locations: locations)!
}

// Background: plum, lighter at the top (CoreGraphics' origin is bottom-left).
ctx.drawLinearGradient(gradient([rgb(0.30, 0.18, 0.38), rgb(0.17, 0.10, 0.21), rgb(0.09, 0.055, 0.115)], [0, 0.55, 1]),
                       start: CGPoint(x: 0, y: size), end: CGPoint(x: 0, y: 0), options: [])

// Violet glow behind the wave.
let centre = CGPoint(x: size / 2, y: size * 0.50)
ctx.drawRadialGradient(gradient([rgb(0.78, 0.45, 0.85, 0.55), rgb(0.55, 0.30, 0.70, 0.18), rgb(0.3, 0.2, 0.4, 0)], [0, 0.45, 1]),
                       startCenter: centre, startRadius: 0, endCenter: centre, endRadius: size * 0.48, options: [])

// The wave: a tapered ribbon along an S-curve, with two fainter strands echoing it, as in the LYRA mark.
func bezier(_ p0: CGPoint, _ p1: CGPoint, _ p2: CGPoint, _ p3: CGPoint, _ t: Double) -> CGPoint {
    let u = 1 - t
    return CGPoint(x: u*u*u*p0.x + 3*u*u*t*p1.x + 3*u*t*t*p2.x + t*t*t*p3.x,
                   y: u*u*u*p0.y + 3*u*u*t*p1.y + 3*u*t*t*p2.y + t*t*t*p3.y)
}
func ribbon(lift: Double, thickness: Double) -> CGPath {
    let p0 = CGPoint(x: size * 0.13, y: size * (0.44 + lift)), p1 = CGPoint(x: size * 0.40, y: size * (0.66 + lift))
    let p2 = CGPoint(x: size * 0.58, y: size * (0.30 + lift)), p3 = CGPoint(x: size * 0.87, y: size * (0.58 + lift))
    let n = 160
    var top: [CGPoint] = [], bottom: [CGPoint] = []
    for i in 0...n {
        let t = Double(i) / Double(n)
        let a = bezier(p0, p1, p2, p3, max(t - 0.001, 0)), b = bezier(p0, p1, p2, p3, min(t + 0.001, 1))
        let c = bezier(p0, p1, p2, p3, t)
        let dx = b.x - a.x, dy = b.y - a.y, len = max(hypot(dx, dy), 1e-6)
        let w = thickness * pow(sin(.pi * t), 0.8) * (0.75 + 0.25 * t)   // tapered ends, fuller on the right
        top.append(CGPoint(x: c.x - dy / len * w, y: c.y + dx / len * w))
        bottom.append(CGPoint(x: c.x + dy / len * w, y: c.y - dx / len * w))
    }
    let path = CGMutablePath()
    path.addLines(between: top + bottom.reversed())
    path.closeSubpath()
    return path
}

let waveColours = gradient([rgb(0.98, 0.58, 0.82), rgb(0.80, 0.60, 0.98), rgb(0.96, 0.90, 1.0)], [0, 0.55, 1])
func fill(_ path: CGPath, alpha: Double, bloom: Double) {
    ctx.saveGState()
    ctx.setAlpha(alpha)
    if bloom > 0 {
        ctx.setShadow(offset: .zero, blur: bloom, color: rgb(0.98, 0.60, 0.86, 0.8))
        ctx.addPath(path); ctx.setFillColor(rgb(0.95, 0.72, 0.93)); ctx.fillPath()
    }
    ctx.addPath(path); ctx.clip()
    ctx.drawLinearGradient(waveColours, start: CGPoint(x: size * 0.13, y: 0), end: CGPoint(x: size * 0.87, y: 0), options: [])
    ctx.restoreGState()
}
fill(ribbon(lift: 0.075, thickness: 7), alpha: 0.45, bloom: 0)
fill(ribbon(lift: -0.07, thickness: 6), alpha: 0.35, bloom: 0)
fill(ribbon(lift: 0, thickness: 34), alpha: 1, bloom: 70)

guard let image = ctx.makeImage(),
      let data = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else { fatalError("encode failed") }
try data.write(to: URL(fileURLWithPath: out))
print("wrote \(out)")
