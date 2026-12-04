import SwiftUI

@main
struct LYRAApp: App {
    @State private var model = AskModel()
    @State private var talk = TalkModel()
    @State private var today = TodayModel()
    @State private var call = CallModel()

    var body: some Scene {
        WindowGroup {
            TabView {
                Tab("Ask", systemImage: "sparkles") { AskView(model: model) }
                Tab("Talk", systemImage: "waveform") { TalkView(model: talk) }
                Tab("Today", systemImage: "sun.max") { TodayView(model: today) }
                Tab("Call", systemImage: "alarm") { CallView(model: call) }
            }
        }
    }
}
