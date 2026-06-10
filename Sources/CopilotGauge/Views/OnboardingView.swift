import SwiftUI
import AppKit

/// First-run authorization UI, shown whenever AppState.authState != .signedIn.
struct OnboardingView: View {
    @ObservedObject var appState: AppState

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Sign in to GitHub Copilot")
                .font(.headline)

            content

            if let error = appState.authError {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
            }
        }
        .padding(20)
        .frame(width: 320)
    }

    @ViewBuilder
    private var content: some View {
        switch appState.authState {
        case .authenticating:
            if let code = appState.deviceCode {
                deviceCodeView(code)
            } else {
                ProgressView("Requesting device code…")
            }
        case .signedOut, .unauthorized, .signedIn:
            signInOptions
        }
    }

    private var signInOptions: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("CopilotGauge needs read-only access to your Copilot quota.")
                .font(.caption)
                .foregroundStyle(.secondary)

            Button("Sign in with GitHub") {
                appState.startDeviceFlow()
            }
            .buttonStyle(.borderedProminent)

            if appState.importAvailable {
                Button("Use token from VS Code / JetBrains") {
                    Task { await appState.importFromIDE() }
                }
            }
        }
    }

    private func deviceCodeView(_ code: DeviceCodeResponse) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Enter this code on GitHub:")
                .font(.caption)
                .foregroundStyle(.secondary)

            Text(code.userCode)
                .font(.system(.title2, design: .monospaced))
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .center)
                .padding(.vertical, 4)

            Button("Copy code & open browser") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(code.userCode, forType: .string)
                if let url = URL(string: code.verificationURI) {
                    NSWorkspace.shared.open(url)
                }
            }
            .buttonStyle(.borderedProminent)

            Text("Waiting for authorization…")
                .font(.caption)
                .foregroundStyle(.secondary)

            Button("Cancel") {
                appState.cancelDeviceFlow()
            }
        }
    }
}
