import SwiftUI

@main
struct CopilotGaugeApp: App {
    @StateObject private var appState = AppState()

    var body: some Scene {
        MenuBarExtra("CopilotGauge", systemImage: "circle.dashed") {
            Group {
                if appState.authState == .signedIn {
                    SignedInPlaceholderView(appState: appState)
                } else {
                    OnboardingView(appState: appState)
                }
            }
        }
        .menuBarExtraStyle(.window)
    }
}

/// Temporary content for the signed-in state. Replaced by PopoverView in Phase 4.
private struct SignedInPlaceholderView: View {
    @ObservedObject var appState: AppState

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Signed in to GitHub Copilot")
                .font(.headline)
            Button("Sign out") { appState.signOut() }
            Divider()
            Button("Quit") { NSApplication.shared.terminate(nil) }
        }
        .padding(20)
        .frame(width: 280)
    }
}
