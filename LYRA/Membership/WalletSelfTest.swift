#if DEBUG
import CoreGraphics
import CoreText
import Foundation
import LYRAKit

/// Debug builds only (launch argument -debugWalletSelfTest YES): exercises the real cardholder store, vault and
/// redaction on the device in a scratch folder, and writes the results to Documents/wallet-selftest.json.
/// The owner's own wallet is not touched.
@MainActor
enum WalletSelfTest {
    static func runIfRequested() {
        guard UserDefaults.standard.bool(forKey: "debugWalletSelfTest") else { return }
        var results: [String: Bool] = [:]
        // The owner's own wallet (read only): it opened, so its key survived.
        let own = CardholderStore.shared
        results["own wallet readable"] = !own.sealedButUnreadable
        results["own designs present"] = own.state.designs.count >= 2
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("wallet-selftest-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }

        let a = CardholderStore(directory: dir)
        results["add payment profile"] = a.add(DeckCard(kind: .payment, title: "Test", colour: .navy, issuer: "Test Bank", network: .visa, funding: .debit, last4: "1234")) == nil
        results["refuse full number"] = a.add(DeckCard(kind: .payment, title: "Bad", colour: .navy, last4: "4111111111111111")) != nil
        results["refuse PIN"] = a.add(DeckCard(kind: .gift, title: "Gift", colour: .cognac, note: "PIN 4321")) != nil
        guard var card = a.allCards.first(where: { $0.title == "Test" }) else { write(results); return }
        card.title = "Edited"
        results["edit"] = a.update(card) == nil
        let sealed = (try? Data(contentsOf: dir.appendingPathComponent("Cardholder/state.enc"))).map(WalletVault.isSealed) ?? false
        results["state encrypted on disk"] = sealed
        results["no plaintext state"] = !FileManager.default.fileExists(atPath: dir.appendingPathComponent("Cardholder/state.json").path)
        let b = CardholderStore(directory: dir)                 // a fresh instance reads and decrypts from disk
        results["reopen and decrypt"] = b.allCards.first(where: { $0.id == card.id })?.title == "Edited"
        results["last four kept"] = b.allCards.first(where: { $0.id == card.id })?.last4 == "1234"
        results["delete"] = b.delete(card.id) == nil && !CardholderStore(directory: dir).allCards.contains { $0.id == card.id }
        results["built-in not deletable"] = b.delete("membership") != nil
        results["photo redaction covers numbers"] = CardPhotoRedactor.redact(sampleCard()).1 >= 1
        write(results)
    }

    private static func write(_ b: [String: Bool]) {
        var r: [String: Any] = b; r["ranAt"] = ISO8601DateFormatter().string(from: Date())
        let url = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("wallet-selftest.json")
        try? JSONSerialization.data(withJSONObject: r, options: [.sortedKeys, .prettyPrinted]).write(to: url)
    }

    /// A plain card with a fake number and date printed on it.
    private static func sampleCard() -> CGImage {
        let w = 856, h = 540
        let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(CGColor(red: 0.9, green: 0.9, blue: 0.92, alpha: 1)); ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        ctx.setFillColor(CGColor(red: 0.2, green: 0.3, blue: 0.5, alpha: 1)); ctx.fill(CGRect(x: 300, y: 380, width: 260, height: 120))
        for (text, y) in [("0000 1111 2222 3333", 220.0), ("VALID THRU 04/29", 140.0)] {
            let font = CTFontCreateWithName("Menlo-Bold" as CFString, 48, nil)
            let str = NSAttributedString(string: text, attributes: [.init(kCTFontAttributeName as String): font,
                                                                     .init(kCTForegroundColorAttributeName as String): CGColor(gray: 0, alpha: 1)])
            ctx.textPosition = CGPoint(x: 60, y: y)
            CTLineDraw(CTLineCreateWithAttributedString(str), ctx)
        }
        return ctx.makeImage()!
    }
}
#endif
