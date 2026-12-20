import CoreGraphics
import CryptoKit
import Foundation
import ImageIO
import LYRAKit
import Security
import Vision

/// Encryption for everything the cardholder saves: AES-256-GCM with a key made on this device and kept in the
/// Keychain (this device only, after first unlock). On iOS the files are also under Data Protection. The key never
/// leaves the Keychain, so copied files can't be read elsewhere.
enum WalletVault {
    private static let service = "app.lyra.wallet", account = "vault-key-v1"

    static func seal(_ data: Data) throws -> Data {
        guard let combined = try AES.GCM.seal(data, using: key()).combined else { throw CocoaError(.fileWriteUnknown) }
        return magic + combined
    }

    /// Opens sealed data; returns nil for data that was never sealed (older plaintext files, migrated on next save).
    static func open(_ data: Data) -> Data? {
        guard data.starts(with: magic), let k = try? key(),
              let box = try? AES.GCM.SealedBox(combined: data.dropFirst(magic.count)) else { return nil }
        return try? AES.GCM.open(box, using: k)
    }

    static func isSealed(_ data: Data) -> Bool { data.starts(with: magic) }

    private static let magic = Data("LYRAV1".utf8)

    private static func key() throws -> SymmetricKey {
        var query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                    kSecAttrAccount as String: account, kSecReturnData as String: true]
        #if os(macOS)
        query[kSecUseDataProtectionKeychain as String] = true
        #endif
        var out: CFTypeRef?
        if SecItemCopyMatching(query as CFDictionary, &out) == errSecSuccess, let d = out as? Data { return SymmetricKey(data: d) }
        let k = SymmetricKey(size: .bits256)
        var add: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                  kSecAttrAccount as String: account, kSecValueData as String: k.withUnsafeBytes { Data($0) },
                                  kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]
        #if os(macOS)
        add[kSecUseDataProtectionKeychain as String] = true
        #endif
        let status = SecItemAdd(add as CFDictionary, nil)
        guard status == errSecSuccess else { throw NSError(domain: NSOSStatusErrorDomain, code: Int(status)) }
        return k
    }
}

/// Covers numbers, dates and codes in an imported card photo before it is saved, using on-device text and barcode
/// recognition (Vision). Nothing is sent anywhere.
enum CardPhotoRedactor {
    /// Returns the redacted picture and how many areas were covered.
    static func redact(_ img: CGImage) -> (CGImage, Int) {
        let text = VNRecognizeTextRequest()
        text.recognitionLevel = .accurate
        text.usesLanguageCorrection = false
        let codes = VNDetectBarcodesRequest()
        let handler = VNImageRequestHandler(cgImage: img, options: [:])
        try? handler.perform([text, codes])
        var boxes: [CGRect] = (text.results ?? []).compactMap { obs in
            guard let s = obs.topCandidates(1).first?.string, CardRedaction.isSensitive(s) else { return nil }
            return obs.boundingBox
        }
        boxes += (codes.results ?? []).map(\.boundingBox)
        guard !boxes.isEmpty else { return (img, 0) }
        let w = img.width, h = img.height
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return (img, 0) }
        ctx.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
        for b in boxes {
            // Vision boxes are normalised with a bottom-left origin, like this context.
            let r = CGRect(x: b.minX * Double(w), y: b.minY * Double(h), width: b.width * Double(w), height: b.height * Double(h)).insetBy(dx: -6, dy: -6)
            ctx.setFillColor(CGColor(red: 0.08, green: 0.08, blue: 0.09, alpha: 1))
            ctx.fill(r)
        }
        return (ctx.makeImage() ?? img, boxes.count)
    }
}
