import CoreGraphics
import Foundation
import ImageIO
import LYRAKit
import SwiftUI
import UniformTypeIdentifiers
import Vision
import CoreImage

/// Saves the owner's cardholder choices and private artwork in LYRA's own storage on this device
/// (Application Support/LYRA/Cardholder, protected until first unlock on iOS). Nothing here is uploaded or synced.
/// Imported pictures are re-encoded on the way in, which drops their metadata (location, camera, dates).
@MainActor @Observable
final class CardholderStore {
    static let shared = CardholderStore()

    private(set) var state: CardholderState
    private let dir: URL
    @ObservationIgnored private var cache: [String: CGImage] = [:]
    @ObservationIgnored private var working: Set<String> = []
    /// Bumped when a processed picture becomes ready, so views redraw with it.
    private(set) var revision = 0
    @ObservationIgnored private(set) var sealedButUnreadable = false

    init(directory: URL? = nil) {
        let base = directory ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("LYRA")
        dir = base.appendingPathComponent("Cardholder")
        let sealed = dir.appendingPathComponent("state.enc"), legacy = dir.appendingPathComponent("state.json")
        if let data = try? Data(contentsOf: sealed), let open = WalletVault.open(data),
           let s = try? JSONDecoder().decode(CardholderState.self, from: open) {
            state = s
        } else if let data = try? Data(contentsOf: legacy), let s = try? JSONDecoder().decode(CardholderState.self, from: data) {
            state = s                                            // older plaintext file: sealed by save(), then removed
            if save() { sealLegacyFiles() }
        } else {
            state = CardholderState()
            // A sealed file we can't open yet (Keychain unavailable before first unlock) must never be overwritten.
            sealedButUnreadable = FileManager.default.fileExists(atPath: sealed.path)
        }
    }

    /// Encrypts pictures saved before the vault existed.
    private func sealLegacyFiles() {
        for f in (try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? [] where f.hasSuffix(".jpg") || f.hasSuffix(".png") {
            let url = dir.appendingPathComponent(f)
            if let raw = try? Data(contentsOf: url), !WalletVault.isSealed(raw), let sealed = try? WalletVault.seal(raw) {
                try? sealed.write(to: url, options: Self.writeOptions)
            }
        }
    }

    // MARK: Designs

    var design: HolderDesign { state.design }

    func select(_ id: String) { state.designID = id; save() }

    /// Imports a picture as a new private design. Returns a message on failure.
    func importDesign(_ data: Data) -> String? {
        guard let img = Self.decode(data, maxPixel: 1800) else { return "That picture couldn't be opened." }
        let id = UUID().uuidString, file = "design-\(id).jpg"
        guard write(img, file) else { return "The picture couldn't be saved on this device." }
        let n = state.importedDesigns.count + 1
        let design = HolderDesign(id: id, name: "My design \(n)", source: .imported(file: file),
                                  geometry: .reference(aspect: Double(img.width) / Double(img.height)), hidesPhotographedCards: true)
        state.addDesign(design)
        save()
        return nil
    }

    func update(_ design: HolderDesign) {
        guard let i = state.importedDesigns.firstIndex(where: { $0.id == design.id }) else { return }
        var d = design; d.geometry = d.geometry.clamped()
        d.name = String(d.name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(30))
        if d.name.isEmpty { d.name = state.importedDesigns[i].name }
        state.importedDesigns[i] = d
        pruneProcessed(keeping: d, id: d.id)
        save()
    }

    func removeDesign(_ id: String) {
        if let file = state.removeDesign(id: id) {
            try? FileManager.default.removeItem(at: dir.appendingPathComponent(file))
            cache[file] = nil
            pruneProcessed(keeping: nil, id: id)
        }
        save()
    }

    /// The design's picture as photographed.
    func image(_ design: HolderDesign) -> CGImage? {
        switch design.source {
        case .bundled(let asset):
            if let c = cache[asset] { return c }
            let img = Self.bundled(asset)
            cache[asset] = img
            return img
        case .imported(let file):
            return loadFile(file)
        }
    }

    /// The picture the cardholder is built from. For imported photographs this is the processed version: the photo's
    /// own cards painted over and, unless turned off, the holder lifted out of its background (Apple's on-device
    /// subject mask), saved once per fit. Until it is ready, the cleaned photo is shown.
    func holderImage(_ design: HolderDesign) -> CGImage? {
        #if DEBUG
        return PerfProbe.time("holderImage(main)") { holderImageUntimed(design) }
        #else
        return holderImageUntimed(design)
        #endif
    }
    private func holderImageUntimed(_ design: HolderDesign) -> CGImage? {
        _ = revision
        guard design.isImported else { return image(design) }
        let file = "cut2-\(design.processingKey).png"        // cut2: upscaled and sharpened once (see enhance)
        if let ready = loadFile(file) { return ready }
        guard let img = image(design) else { return nil }
        let cleaned = design.hidesPhotographedCards ? (cache["clean-\(design.processingKey)"] ?? {
            let c = Self.hideCards(in: img, geometry: design.geometry) ?? img
            cache["clean-\(design.processingKey)"] = c
            return c
        }()) : img
        if design.liftsSubject, !working.contains(file) {
            working.insert(file)
            Task.detached(priority: .utility) {
                // A failed lift (e.g. no Neural Engine in the Simulator) is not saved: the cleaned photo stays in
                // use and the lift is tried again next launch.
                guard let lifted = Self.liftSubject(cleaned) else { return }
                let sharp = Self.enhance(lifted)
                await MainActor.run { self.finish(sharp, file: file) }
            }
        }
        let key = "sharp-\(design.processingKey)"
        if let sharp = cache[key] { return sharp }
        let sharp = Self.enhance(cleaned)
        cache[key] = sharp
        return sharp
    }

    private func finish(_ img: CGImage, file: String) {
        working.remove(file)
        let data = NSMutableData()
        if let dest = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) {
            CGImageDestinationAddImage(dest, img, nil)
            if CGImageDestinationFinalize(dest) {
                try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                if let sealed = try? WalletVault.seal(data as Data) { try? sealed.write(to: dir.appendingPathComponent(file), options: Self.writeOptions) }
            }
        }
        cache[file] = img
        revision += 1
    }

    /// Removes processed versions of a design that no longer match its fit.
    private func pruneProcessed(keeping design: HolderDesign?, id: String) {
        let keep = design.map { "cut-\($0.processingKey).png" }
        let files = (try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []
        for f in files where f.hasPrefix("cut-\(id)-") && f != keep {
            try? FileManager.default.removeItem(at: dir.appendingPathComponent(f)); cache[f] = nil
        }
    }

    /// Apple's on-device foreground mask (Vision); nil where unavailable.
    nonisolated static func liftSubject(_ img: CGImage) -> CGImage? {
        let request = VNGenerateForegroundInstanceMaskRequest()
        let handler = VNImageRequestHandler(cgImage: img, options: [:])
        do {
            try handler.perform([request])
            guard let obs = request.results?.first else { return nil }
            let buffer = try obs.generateMaskedImage(ofInstances: obs.allInstances, from: handler, croppedToInstancesExtent: false)
            let ci = CIImage(cvPixelBuffer: buffer)
            return CIContext().createCGImage(ci, from: ci.extent)
        } catch { return nil }
    }

    // MARK: Cards

    var cards: [DeckCard] { state.visibleCards }
    var allCards: [DeckCard] { state.cards }

    func add(_ card: DeckCard) -> String? { finish(state.add(card)) }
    func update(_ card: DeckCard) -> String? { finish(state.update(card)) }
    func move(from: IndexSet, to: Int) { state.move(from: from, to: to); save() }

    func delete(_ id: String) -> String? {
        let face = state.cards.first { $0.id == id }?.faceImage
        let problem = state.delete(id: id)
        if problem == nil, let face { try? FileManager.default.removeItem(at: dir.appendingPathComponent(face)); cache[face] = nil }
        return finish(problem)
    }

    /// Moves one card to the front (or back) of the holder.
    func bring(_ id: String, toFront: Bool) {
        guard let i = state.cards.firstIndex(where: { $0.id == id }) else { return }
        state.move(from: IndexSet(integer: i), to: toFront ? state.cards.count : 0)
        save()
    }

    /// How many areas were covered on the last imported card picture.
    private(set) var lastRedactions = 0

    /// Sets (or with nil data, removes) the picture on a card's face. Numbers, dates, codes and barcodes in the
    /// picture are covered on this device before it is saved.
    func setFace(_ data: Data?, for id: String) -> String? {
        guard var card = state.cards.first(where: { $0.id == id }), !card.isBuiltIn else { return nil }
        if let old = card.faceImage { try? FileManager.default.removeItem(at: dir.appendingPathComponent(old)); cache[old] = nil }
        card.faceImage = nil
        if let data {
            guard let raw = Self.decode(data, maxPixel: 1200) else { return "That picture couldn't be opened." }
            let (img, count) = CardPhotoRedactor.redact(raw)
            lastRedactions = count
            let file = "card-\(UUID().uuidString).jpg"
            guard write(img, file) else { return "The picture couldn't be saved on this device." }
            card.faceImage = file
        }
        return update(card)
    }

    func face(_ card: DeckCard) -> CGImage? { card.faceImage.flatMap(loadFile) }

    // MARK: Storage

    private func finish(_ p: CardholderProblem?) -> String? {
        if let p { return p.message }
        return save() ? nil : "This change couldn't be saved securely on this device, so it will be lost when LYRA closes."
    }

    @discardableResult private func save() -> Bool {
        guard !sealedButUnreadable else { return false }
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try WalletVault.seal(JSONEncoder().encode(state)).write(to: dir.appendingPathComponent("state.enc"), options: Self.writeOptions)
            try? FileManager.default.removeItem(at: dir.appendingPathComponent("state.json"))
            return true
        } catch { return false }
    }

    private static var writeOptions: Data.WritingOptions {
        #if os(iOS)
        [.atomic, .completeFileProtectionUntilFirstUserAuthentication]
        #else
        [.atomic]
        #endif
    }

    private func write(_ img: CGImage, _ file: String) -> Bool {
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else { return false }
        CGImageDestinationAddImage(dest, img, [kCGImageDestinationLossyCompressionQuality: 0.9] as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { return false }
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try WalletVault.seal(data as Data).write(to: dir.appendingPathComponent(file), options: Self.writeOptions)
            cache[file] = img
            return true
        } catch { return false }
    }

    private func loadFile(_ file: String) -> CGImage? {
        if let c = cache[file] { return c }
        let url = dir.appendingPathComponent(file)
        guard let raw = try? Data(contentsOf: url) else { return nil }
        let plain = WalletVault.open(raw) ?? raw
        guard let src = CGImageSourceCreateWithData(plain as CFData, nil), let img = CGImageSourceCreateImageAtIndex(src, 0, nil) else { return nil }
        if !WalletVault.isSealed(raw), let sealed = try? WalletVault.seal(raw) { try? sealed.write(to: url, options: Self.writeOptions) }   // migrate
        cache[file] = img
        return img
    }

    /// Photos are often smaller than the holder is drawn on a 3x screen. Rather than let the GPU stretch them with plain
    /// filtering on every frame, upscale once with Lanczos resampling and a light luminance-only unsharp mask, to the
    /// pixel width the holder is drawn at. This can't invent detail the photo doesn't have; it removes the extra softness.
    nonisolated static let drawnPixelWidth = 1500
    nonisolated static func enhance(_ img: CGImage) -> CGImage {
        let scale = Double(drawnPixelWidth) / Double(img.width)
        guard scale > 1.02 else { return img }
        let input = CIImage(cgImage: img)
        guard let lanczos = CIFilter(name: "CILanczosScaleTransform", parameters: [kCIInputImageKey: input, kCIInputScaleKey: scale, kCIInputAspectRatioKey: 1.0]),
              let up = lanczos.outputImage,
              let sharpen = CIFilter(name: "CISharpenLuminance", parameters: [kCIInputImageKey: up, kCIInputSharpnessKey: 0.45, kCIInputRadiusKey: 1.6]),
              let out = sharpen.outputImage else { return img }
        let rect = CGRect(x: 0, y: 0, width: (Double(img.width) * scale).rounded(), height: (Double(img.height) * scale).rounded())
        let ctx = CIContext(options: [.workingColorSpace: CGColorSpace(name: CGColorSpace.sRGB)!])
        return ctx.createCGImage(out.cropped(to: rect), from: rect, format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)) ?? img
    }

    /// Decodes, applies the orientation and scales down; the result carries no metadata.
    nonisolated static func decode(_ data: Data, maxPixel: Int) -> CGImage? {
        guard let src = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let opts: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                                     kCGImageSourceThumbnailMaxPixelSize: maxPixel, kCGImageSourceShouldCacheImmediately: true]
        return CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary)
    }

    nonisolated static func bundled(_ asset: String) -> CGImage? {
        #if os(iOS)
        UIImage(named: asset)?.cgImage
        #else
        NSImage(named: asset)?.cgImage(forProposedRect: nil, context: nil, hints: nil)
        #endif
    }

    /// Paints over the cards a photograph shows: background above the back panel (stretched from the photo's own
    /// backdrop beside the holder) and, between the back panel's top and the pocket lip, the photo's own leather from
    /// just below the lip, mirrored and shaded as the inside of a pocket.
    nonisolated static func hideCards(in img: CGImage, geometry g: HolderGeometry) -> CGImage? {
        let w = img.width, h = img.height
        let W = Double(w), H = Double(h)
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        // Work top-down.
        ctx.translateBy(x: 0, y: H); ctx.scaleBy(x: 1, y: -1)
        func drawUpright(_ part: CGImage, in r: CGRect) {
            ctx.saveGState(); ctx.translateBy(x: r.minX, y: r.maxY); ctx.scaleBy(x: 1, y: -1)
            ctx.draw(part, in: CGRect(x: 0, y: 0, width: r.width, height: r.height)); ctx.restoreGState()
        }
        drawUpright(img, in: CGRect(x: 0, y: 0, width: W, height: H))
        let x0 = max(0, (g.cardLeft - 0.012) * W), x1 = min(W, (g.cardRight + 0.012) * W)
        let yBack = g.backTop * H, yPocket = g.pocketLine * H
        // Background above the back panel.
        if yBack > 1, let strip = img.cropping(to: CGRect(x: 0.012 * W, y: 0, width: max(2, 0.02 * W), height: yBack)) {
            drawUpright(strip, in: CGRect(x: x0, y: 0, width: x1 - x0, height: yBack))
        }
        // Inside of the pocket, from the leather just below the lip, mirrored.
        let span = yPocket - yBack
        if span > 1, let leather = img.cropping(to: CGRect(x: x0, y: yPocket + 0.006 * H, width: x1 - x0, height: min(span, H - yPocket - 0.006 * H))) {
            ctx.draw(leather, in: CGRect(x: x0, y: yBack, width: x1 - x0, height: span))   // un-flipped: mirrored vertically
            ctx.setFillColor(CGColor(gray: 0, alpha: 0.28)); ctx.fill(CGRect(x: x0, y: yBack, width: x1 - x0, height: span))
            ctx.setFillColor(CGColor(gray: 0, alpha: 0.55)); ctx.fill(CGRect(x: x0, y: yBack, width: x1 - x0, height: 1.5))
        }
        return ctx.makeImage()
    }
}
