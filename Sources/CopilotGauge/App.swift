import SwiftUI

@main
struct CopilotGaugeApp: App {
    var body: some Scene {
        MenuBarExtra("CopilotGauge", systemImage: "circle.dashed") {
            Text("Hello, CopilotGauge")
                .padding()
        }
        .menuBarExtraStyle(.window)
    }
}
