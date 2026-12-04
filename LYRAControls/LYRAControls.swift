import AppIntents
import SwiftUI
import WidgetKit

/// Module 6: a Control Center (and iPhone Lock Screen / Action Button) control that only opens LYRA.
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
            ControlWidgetButton(action: OpenLYRAIntent()) {
                Label("Ask LYRA", systemImage: "sparkles")
            }
        }
        .displayName("Ask LYRA")
        .description("Opens LYRA. Nothing else happens until you ask.")
    }
}
