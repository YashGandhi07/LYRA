import CryptoKit
import Foundation
import Testing
@testable import LYRAKit

@Suite("Membership and Wallet pass")
struct MembershipTests {
    final class Seq: @unchecked Sendable { var n: UInt64 = 0x1234_5678_9abc_def0; func next() -> UInt64 { n = n &* 6364136223846793005 &+ 1442695040888963407; return n } }
    let t0 = Date(timeIntervalSince1970: 1_797_000_000)          // 13 Dec 2026
    var toronto: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "America/Toronto")!; return c }

    @Test func identifierRoundTripsAndCatchesTypos() throws {
        let s = Seq()
        for _ in 0..<200 {
            let id = MembershipID.make(s.next)
            #expect(MembershipID(id.description) == id && MembershipID(id.description.lowercased()) == id)
            // Change one symbol: the check symbol must reject it.
            var a = Array(id.raw); a[3] = a[3] == "7" ? "8" : "7"
            #expect(MembershipID(String(a)) == nil)
        }
        #expect(MembershipID("LYR-12345") == nil && MembershipID("") == nil && MembershipID("LYR-UUUUU-UUUUU-0") == nil)
    }

    @Test func noDuplicateMembership() throws {
        let s = Seq()
        let first = try Membership.create(name: "  Ada   Lovelace ", tier: .founder, existing: nil, now: t0, random: s.next).get()
        #expect(first.name == "Ada Lovelace" && first.tier == .founder && first.createdAt == t0)
        let again = try Membership.create(name: "Someone Else", tier: .member, existing: first, now: t0 + 99, random: s.next).get()
        #expect(again == first)                                       // second tap or relaunch returns the same card
    }

    @Test func invalidNamesAreRefused() {
        let s = Seq()
        for (n, p) in [("", Membership.Problem.emptyName), ("   ", .emptyName), (String(repeating: "a", count: 41), .nameTooLong), ("Bad\u{0007}Name", .invalidCharacters)] {
            guard case .failure(let got) = Membership.create(name: n, tier: .member, existing: nil, now: t0, random: s.next) else { Issue.record("accepted \(n)"); continue }
            #expect(got == p)
        }
        #expect((try? Membership.validName("Seán O'Brien-Ng").get()) == "Seán O'Brien-Ng")
    }

    @Test func persistenceAndCorruption() throws {
        let m = try Membership.create(name: "Ada", tier: .founder, existing: nil, now: t0, random: Seq().next).get()
        #expect(try Membership.decode(m.encoded()) == m)
        #expect(throws: (any Error).self) { try Membership.decode(Data("{\"id\":\"LYR-00000-00000-X\"}".utf8)) }
        var future = try JSONSerialization.jsonObject(with: m.encoded()) as! [String: Any]; future["version"] = 99
        #expect(throws: Membership.Problem.unsupportedVersion) { try Membership.decode(JSONSerialization.data(withJSONObject: future)) }
    }

    @Test func memberSinceUsesLocalTime() throws {
        // 1 Jan 2027 03:00 UTC is still 31 Dec 2026 in Toronto.
        let m = try Membership.create(name: "Ada", tier: .founder, existing: nil, now: Date(timeIntervalSince1970: 1_798_772_400), random: Seq().next).get()
        #expect(m.memberSince(calendar: toronto) == "December 2026")
    }

    @Test func passContentsAndPrivacy() throws {
        let m = try Membership.create(name: "Ada Lovelace", tier: .founder, existing: nil, now: t0, random: Seq().next).get()
        let identity = try #require(WalletPass.Identity(passTypeIdentifier: "pass.app.lyra.membership", teamIdentifier: "ABCDE12345"))
        let json = try JSONSerialization.jsonObject(with: WalletPass.passJSON(m, identity: identity, calendar: toronto)) as! [String: Any]
        #expect(json["serialNumber"] as? String == m.passSerial && json["formatVersion"] as? Int == 1)
        #expect(json["posterGeneric"] != nil && json["generic"] != nil && json["voided"] == nil)
        let barcode = (json["barcodes"] as! [[String: String]])[0]
        #expect(barcode["message"] == m.id.description && !barcode["message"]!.contains("Ada"))
        let text = String(decoding: try WalletPass.passJSON(m, identity: identity, calendar: toronto), as: UTF8.self).lowercased()
        for banned in ["balance", "credit", "card number", "limit", "cvv"] { #expect(!text.contains(banned)) }
        var revoked = m; revoked.revoked = true
        let r = try JSONSerialization.jsonObject(with: WalletPass.passJSON(revoked, identity: identity, calendar: toronto)) as! [String: Any]
        #expect(r["voided"] as? Bool == true && r["serialNumber"] as? String == m.passSerial)   // replaces, same serial
        #expect(WalletPass.Identity(passTypeIdentifier: "app.lyra", teamIdentifier: "ABCDE12345") == nil)
        #expect(WalletPass.Identity(passTypeIdentifier: "pass.app.lyra", teamIdentifier: "abc") == nil)
    }

    @Test func manifestHashesAndRejectsBadNames() throws {
        let files = ["pass.json": Data("{}".utf8), "icon.png": Data([1, 2, 3])]
        let man = try JSONSerialization.jsonObject(with: WalletPass.manifest(files)) as! [String: String]
        #expect(man["pass.json"] == "bf21a9e8fbc5a3846fb05b4fa0859e0917b2202f")       // SHA-1 of "{}"
        #expect(man.count == 2)
        for bad in ["../x", "/etc/x", "manifest.json", "signature", ""] {
            #expect(throws: (any Error).self) { try WalletPass.manifest([bad: Data()]) }
        }
    }

    @Test func exportNeverContainsSecrets() throws {
        let e = LYRAExport(exportedAt: t0, membership: nil,
                           preferences: ["preferredName": "Ada", "telephone.passwordHint": "x", "pairingCode": "1234", "sip.secret": "s", "weather.enabled": "true"],
                           activityJSON: nil)
        #expect(Set(e.preferences.keys) == ["preferredName", "weather.enabled"])
        let back = try JSONDecoder.lyra.decode(LYRAExport.self, from: e.encoded())
        #expect(back.preferences == e.preferences && back.formatVersion == 1)
    }
}

@Suite("Pass archive")
struct StoredZipTests {
    @Test func crcMatchesStandardVector() { #expect(StoredZip.crc32(Data("123456789".utf8)) == 0xCBF4_3926) }

    /// The archive is checked by the system's own unzip, not only by this code.
    @Test func systemUnzipAcceptsTheArchive() async throws {
        let files = ["pass.json": Data("{\"a\":1}".utf8), "manifest.json": Data("{}".utf8), "thumbnail.png": Data(repeating: 7, count: 300)]
        let zip = StoredZip.archive(files)
        #expect(zip == StoredZip.archive(files))                              // deterministic
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("t.pkpass")
        try zip.write(to: url)
        #expect(try await unzip(["-tq", url.path]) == 0)
        #expect(try await unzip(["-q", url.path, "-d", dir.appendingPathComponent("out").path]) == 0)
        for (n, d) in files { #expect(try Data(contentsOf: dir.appendingPathComponent("out").appendingPathComponent(n)) == d) }
    }
}

/// Runs unzip without blocking a Swift concurrency thread (a blocked thread on a 3-core CI runner delays the
/// timing tests: the root cause of two CI failures).
private func unzip(_ args: [String]) async throws -> Int32 {
    try await withCheckedThrowingContinuation { (c: CheckedContinuation<Int32, Error>) in
        let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/unzip"); p.arguments = args
        p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
        p.terminationHandler = { c.resume(returning: $0.terminationStatus) }
        do { try p.run() } catch { c.resume(throwing: error) }
    }
}
