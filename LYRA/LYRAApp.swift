import SwiftUI

@main
struct LYRAApp: App {
    @State private var model = AskModel()
    @State private var talk = TalkModel()

    var body: some Scene {
        WindowGroup {
            TabView {
                Tab("Ask", systemImage: "sparkles") { AskView(model: model) }
                Tab("Talk", systemImage: "waveform") { TalkView(model: talk) }
            }
        }
    }
}
