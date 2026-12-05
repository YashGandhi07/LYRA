import AppIntents
import SwiftUI
import WidgetKit

/// Module 6: a Control Center (and iPhone Lock Screen / Action Button) control that opens LYRA's voice screen.
/// It runs no request and no action: everything still happens in the app, through the full pipeline.
@main
struct LYRAControlsBundle: WidgetBundle {
    var body: some Widget {
        OpenLYRAControl()
    }
}

struct OpenLYRAControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "app.lyra.prototype.k7q2.controls.open") {
            ControlWidgetButton(action: StartLYRAConversationIntent()) {
                Label("Talk to LYRA", systemImage: "waveform")
            }
        }
        .displayName("Talk to LYRA")
        .description("Opens a voice conversation with LYRA. Nothing else happens until you speak.")
    }
}
