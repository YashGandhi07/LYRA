// Renders LYRA's artwork from the owner's approved reference (Dec 2026): the champagne four-point star on warm
// obsidian for the app icon (iOS and macOS sizes), the launch mark, and the CallKit template icon. Deterministic.
//
// Build and run:
//   swiftc -O scripts/make-artwork.swift -o /tmp/make-artwork && /tmp/make-artwork LYRA/Assets.xcassets
//
// The Toronto photograph on Home is not drawn here: it is an image asset (see docs/DESIGN.md for its source).
import AppKit
import Foundation

let assets = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "LYRA/Assets.xcassets")

let obsidian = CGColor(srgbRed: 0.063, green: 0.071, blue: 0.063, alpha: 1)       // #101210
let champagneLight = CGColor(srgbRed: 0.86, green: 0.78, blue: 0.64, alpha: 1)
let champagne = CGColor(srgbRed: 0.675, green: 0.600, blue: 0.494, alpha: 1)      // #AC997E

/// The same shape as LYRAStar in Theme.swift: concave sides, long vertical arms.
func star(in r: CGRect, pinch: CGFloat = 0.78) -> CGPath {
    let c = CGPoint(x: r.midX, y: r.midY)
    let top = CGPoint(x: c.x, y: r.maxY), bottom = CGPoint(x: c.x, y: r.minY)      // CoreGraphics y is up
    let left = CGPoint(x: c.x - r.width * 0.36, y: c.y), right = CGPoint(x: c.x + r.width * 0.36, y: c.y)
    func ctrl(_ a: CGPoint, _ b: CGPoint) -> CGPoint {
        let m = CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
        return CGPoint(x: m.x + (c.x - m.x) * pinch, y: m.y + (c.y - m.y) * pinch)
    }
    let p = CGMutablePath()
    p.move(to: top)
    p.addQuadCurve(to: right, control: ctrl(top, right))
    p.addQuadCurve(to: bottom, control: ctrl(right, bottom))
    p.addQuadCurve(to: left, control: ctrl(bottom, left))
    p.addQuadCurve(to: top, control: ctrl(left, top))
    p.closeSubpath()
    return p
}

func render(_ size: Int, _ draw: (CGContext, CGFloat) -> Void) -> Data {
    let cs = CGColorSpace(name: CGColorSpace.sRGB)!
    let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0, space: cs,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    draw(ctx, CGFloat(size))
    let rep = NSBitmapImageRep(cgImage: ctx.makeImage()!)
    return rep.representation(using: .png, properties: [:])!
}

/// The icon: obsidian ground, the star in champagne with a soft metallic fall-off top to bottom (as the
/// reference's metal lettering), no glow.
func icon(_ size: Int, inset: CGFloat = 0) -> Data {
    render(size) { ctx, s in
        let ground = CGRect(x: s * inset, y: s * inset, width: s * (1 - 2 * inset), height: s * (1 - 2 * inset))
        if inset > 0 {
            ctx.addPath(CGPath(roundedRect: ground, cornerWidth: ground.width * 0.225, cornerHeight: ground.width * 0.225, transform: nil))
            ctx.clip()
        }
        ctx.setFillColor(obsidian); ctx.fill(ground)
        let g = ground.width
        let r = CGRect(x: ground.midX - g * 0.25, y: ground.midY - g * 0.30, width: g * 0.50, height: g * 0.60)
        ctx.addPath(star(in: r)); ctx.clip()
        let grad = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!, colors: [champagneLight, champagne] as CFArray, locations: [0, 1])!
        ctx.drawLinearGradient(grad, start: CGPoint(x: r.midX, y: r.maxY), end: CGPoint(x: r.midX, y: r.minY), options: [])
    }
}

func write(_ data: Data, _ rel: String) {
    let url = assets.appending(path: rel)
    try! FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try! data.write(to: url)
    print("wrote", rel)
}

func imageset(_ name: String, file: String, template: Bool = false) -> String {
    let dir = assets.appending(path: "\(name).imageset")
    try! FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let props = template ? #", "properties": { "template-rendering-intent": "template" }"# : ""
    let json = #"{ "images": [ { "filename": "\#(file)", "idiom": "universal" } ], "info": { "author": "xcode", "version": 1 }\#(props) }"#
    try! json.write(to: dir.appending(path: "Contents.json"), atomically: true, encoding: .utf8)
    return "\(name).imageset/\(file)"
}

// iOS icon: full bleed (the system rounds it). macOS icons: rounded square with the standard margin.
write(icon(1024), "AppIcon.appiconset/icon-1024.png")
for s in [16, 32, 64, 128, 256, 512, 1024] { write(icon(s, inset: 0.098), "AppIcon.appiconset/mac-\(s).png") }

// Launch mark: the star alone, champagne on transparent, shown centred on the obsidian launch colour.
write(render(360) { ctx, s in
    let r = CGRect(x: s * 0.36, y: s * 0.31, width: s * 0.28, height: s * 0.38)
    ctx.addPath(star(in: r)); ctx.setFillColor(champagne); ctx.fillPath()
}, imageset("LaunchMark", file: "launch-mark.png"))

// CallKit shows a template image in the system call screen: a white star on transparent.
write(render(120) { ctx, s in
    ctx.addPath(star(in: CGRect(x: s * 0.2, y: s * 0.1, width: s * 0.6, height: s * 0.8))); ctx.setFillColor(.white); ctx.fillPath()
}, imageset("CallIcon", file: "call-icon.png", template: true))
