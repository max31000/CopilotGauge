import SwiftUI

@main
struct CopilotGaugeApp: App {
    @StateObject private var appState = AppState()

    var body: some Scene {
        MenuBarExtra {
            Group {
                switch appState.authState {
                case .authenticating:
                    OnboardingView(appState: appState)
                case .signedIn, .unauthorized:
                    PopoverView(appState: appState)
                case .signedOut:
                    OnboardingView(appState: appState)
                }
            }
        } label: {
            Image(nsImage: appState.menuBarIcon)
        }
        .menuBarExtraStyle(.window)
    }
}
