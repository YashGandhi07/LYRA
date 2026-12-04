import SwiftUI

@main
struct LYRAApp: App {
    @State private var model = AskModel()

    var body: some Scene {
        WindowGroup {
            AskView(model: model)
        }
    }
}
