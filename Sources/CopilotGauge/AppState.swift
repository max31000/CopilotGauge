import Foundation

enum AuthState: Equatable {
    case signedOut
    case authenticating
    case signedIn
}

/// App-wide state: authentication for now (Phase 3); usage snapshot, refresh
/// timer and error/backoff state are added in Phase 4.
@MainActor
final class AppState: ObservableObject {
    static let tokenAccount = "github-oauth-token"

    @Published private(set) var authState: AuthState
    @Published private(set) var deviceCode: DeviceCodeResponse?
    @Published var authError: String?

    let importAvailable: Bool

    private var deviceFlowTask: Task<Void, Never>?

    init() {
        let hasToken: Bool
        if let token = try? Keychain.load(account: Self.tokenAccount), !token.isEmpty {
            hasToken = true
        } else {
            hasToken = false
        }
        authState = hasToken ? .signedIn : .signedOut
        importAvailable = AppsJsonImporter.fileExists()
    }

    /// Returns the stored token, or nil if signed out.
    func currentToken() -> String? {
        guard let token = try? Keychain.load(account: Self.tokenAccount) else { return nil }
        return token
    }

    func startDeviceFlow() {
        authError = nil
        deviceCode = nil
        authState = .authenticating

        deviceFlowTask?.cancel()
        deviceFlowTask = Task {
            do {
                let codeResponse = try await DeviceFlow.requestDeviceCode()
                self.deviceCode = codeResponse

                let token = try await DeviceFlow.pollForToken(
                    deviceCode: codeResponse.deviceCode,
                    interval: codeResponse.interval,
                    expiresIn: codeResponse.expiresIn
                )

                try Keychain.save(token, account: Self.tokenAccount)
                self.deviceCode = nil
                self.authState = .signedIn
            } catch is CancellationError {
                // User cancelled; cancelDeviceFlow() already reset state.
            } catch {
                self.authError = (error as? LocalizedError)?.errorDescription ?? "\(error)"
                self.deviceCode = nil
                self.authState = .signedOut
            }
        }
    }

    func cancelDeviceFlow() {
        deviceFlowTask?.cancel()
        deviceFlowTask = nil
        deviceCode = nil
        authState = .signedOut
    }

    /// Imports the OAuth token from `~/.config/github-copilot/apps.json` and
    /// validates it with one live call before accepting it.
    func importFromIDE() async {
        authError = nil
        guard let token = AppsJsonImporter.readToken() else {
            authError = "No GitHub Copilot token found in ~/.config/github-copilot/apps.json"
            return
        }

        do {
            _ = try await CopilotAPI.fetchUsage(token: token)
        } catch {
            authError = "Imported token failed validation: \((error as? LocalizedError)?.errorDescription ?? "\(error)")"
            return
        }

        do {
            try Keychain.save(token, account: Self.tokenAccount)
            authState = .signedIn
        } catch {
            authError = "Could not save token to Keychain: \(error.localizedDescription)"
        }
    }

    func signOut() {
        try? Keychain.delete(account: Self.tokenAccount)
        authState = .signedOut
    }
}
