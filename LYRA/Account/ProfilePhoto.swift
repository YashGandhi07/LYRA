import Observation
import PhotosUI
import SwiftUI

/// The owner's account photo, chosen from Photos in You → Account. Stored only in LYRA's container with complete
/// file protection (unreadable while the iPhone is locked); never uploaded or committed.
@MainActor @Observable
final class ProfilePhoto {
    static let shared = ProfilePhoto()
    private(set) var image: Image?
    private var url: URL { URL.applicationSupportDirectory.appending(path: "LYRA/profile-photo.jpg") }

    private init() { load() }

    private func load() {
        guard let d = try? Data(contentsOf: url) else { image = nil; return }
        #if os(iOS)
        image = UIImage(data: d).map(Image.init(uiImage:))
        #else
        image = NSImage(data: d).map(Image.init(nsImage:))
        #endif
    }

    func set(_ item: PhotosPickerItem?) async {
        guard let item, let data = try? await item.loadTransferable(type: Data.self) else { return }
        #if os(iOS)
        guard let ui = UIImage(data: data), let jpg = ui.preparingThumbnail(of: CGSize(width: 512, height: 512 * ui.size.height / max(ui.size.width, 1)))?.jpegData(compressionQuality: 0.85) else { return }
        #else
        let jpg = data
        #endif
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        #if os(iOS)
        try? jpg.write(to: url, options: [.atomic, .completeFileProtection])
        #else
        try? jpg.write(to: url, options: .atomic)
        #endif
        load()
    }

    func remove() { try? FileManager.default.removeItem(at: url); load() }
}
