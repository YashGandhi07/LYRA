#if DEBUG
import Foundation
import LYRAKit

/// Debug builds only (-debugImportDesigns YES): imports the owner's private holder photos staged in tmp/import
/// (designs.json + pictures, copied there from the Mac) through the normal import path, so they're re-encoded and
/// encrypted like any imported picture, then applies each one's fitted geometry. The staging folder is deleted.
@MainActor
enum DebugDesignImport {
    private struct Staged: Decodable { let name: String; let file: String; let geometry: HolderGeometry; let hidesPhotographedCards: Bool }

    static func runIfRequested() {
        if let name = UserDefaults.standard.string(forKey: "debugSelectDesign"),
           let d = CardholderStore.shared.state.importedDesigns.first(where: { $0.name == name }) {
            CardholderStore.shared.select(d.id)                  // screenshots: show this design
        }
        guard UserDefaults.standard.bool(forKey: "debugImportDesigns") else { return }
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("import")
        defer { try? FileManager.default.removeItem(at: dir) }
        guard let data = try? Data(contentsOf: dir.appendingPathComponent("designs.json")),
              let staged = try? JSONDecoder().decode([Staged].self, from: data) else { return }
        let holder = CardholderStore.shared
        var first: String?
        for s in staged {
            guard let picture = try? Data(contentsOf: dir.appendingPathComponent(s.file)),
                  holder.importDesign(picture) == nil, var d = holder.state.importedDesigns.last else { continue }
            d.name = s.name
            d.geometry = s.geometry
            d.hidesPhotographedCards = s.hidesPhotographedCards
            holder.update(d)
            if first == nil { first = d.id }
        }
        if let first { holder.select(first) }
    }
}
#endif
