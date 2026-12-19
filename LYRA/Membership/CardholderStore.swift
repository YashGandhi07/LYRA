import CoreGraphics
import Foundation
import ImageIO
import LYRAKit
import SwiftUI
import UniformTypeIdentifiers

/// Saves the owner's cardholder choices and private artwork in LYRA's own storage on this device
/// (Application Support/LYRA/Cardholder, protected until first unlock on iOS). Nothing here is uploaded or synced.
/// Imported pictures are re-encoded on the way in, which drops their metadata (location, camera, dates).
@MainActor @Observable
final class CardholderStore {
    static let shared = CardholderStore()

    private(set) var state: CardholderState
    private let dir: URL
    @ObservationIgnored private var cache: [String: CGImage] = [:]

    init(directory: URL? = nil) {
        let base = directory ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("LYRA")
        dir = base.appendingPathComponent("Cardholder")
        if let data = try? Data(contentsOf: dir.appendingPathComponent("state.json")),
           let s = try? JSONDecoder().decode(CardholderState.self, from: data) {
            state = s
        } else {
            state = CardholderState()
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
        cache["back-\(d.id)"] = nil
        save()
    }

    func removeDesign(_ id: String) {
        if let file = state.removeDesign(id: id) {
            try? FileManager.default.removeItem(at: dir.appendingPathComponent(file))
            cache[file] = nil; cache["back-\(id)"] = nil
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

    /// The picture behind the cards: for imported photographs, with the photo's own cards painted over.
    func backImage(_ design: HolderDesign) -> CGImage? {
        guard let img = image(design) else { return nil }
        guard design.hidesPhotographedCards else { return img }
        let key = "back-\(design.id)"
        if let c = cache[key] { return c }
        let cleaned = Self.hideCards(in: img, geometry: design.geometry) ?? img
        cache[key] = cleaned
        return cleaned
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

    /// Sets (or with nil data, removes) the picture on a personal card's face.
    func setFace(_ data: Data?, for id: String) -> String? {
        guard var card = state.cards.first(where: { $0.id == id }), !card.isBuiltIn else { return nil }
        if let old = card.faceImage { try? FileManager.default.removeItem(at: dir.appendingPathComponent(old)); cache[old] = nil }
        card.faceImage = nil
        if let data {
            guard let img = Self.decode(data, maxPixel: 1200) else { return "That picture couldn't be opened." }
            let file = "card-\(UUID().uuidString).jpg"
            guard write(img, file) else { return "The picture couldn't be saved on this device." }
            card.faceImage = file
        }
        return update(card)
    }

    func face(_ card: DeckCard) -> CGImage? { card.faceImage.flatMap(loadFile) }

    // MARK: Storage

    private func finish(_ p: CardholderProblem?) -> String? {
        if p == nil { save() }
        return p?.message
    }

    private func save() {
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try JSONEncoder().encode(state).write(to: dir.appendingPathComponent("state.json"), options: Self.writeOptions)
        } catch {}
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
            try (data as Data).write(to: dir.appendingPathComponent(file), options: Self.writeOptions)
            cache[file] = img
            return true
        } catch { return false }
    }

    private func loadFile(_ file: String) -> CGImage? {
        if let c = cache[file] { return c }
        guard let src = CGImageSourceCreateWithURL(dir.appendingPathComponent(file) as CFURL, nil),
              let img = CGImageSourceCreateImageAtIndex(src, 0, nil) else { return nil }
        cache[file] = img
        return img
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
