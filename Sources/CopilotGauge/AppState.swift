import AppKit
import Foundation

enum AuthState: Equatable {
    case signedOut
    case authenticating
    /// We have a stored token but the API rejected it (401/403). The token
    /// is kept; only sign-out or a successful re-auth clears it.
    case unauthorized
    case signedIn
}

/// App-wide state: authentication, usage snapshot, refresh timer and the
/// rendered menu bar icon.
@MainActor
final class AppState: ObservableObject {
    static let tokenAccount = "github-oauth-token"
    private static let refreshInterval: TimeInterval = 5 * 60
    private static let staleThreshold: TimeInterval = 15 * 60

    @Published private(set) var authState: AuthState
    @Published private(set) var deviceCode: DeviceCodeResponse?
    @Published var authError: String?

    @Published private(set) var lastPayload: UsagePayload?
    @Published private(set) var lastFetchDate: Date?
    @Published private(set) var fetchError: String?
    @Published private(set) var menuBarIcon: NSImage = GaugeIcon.render(.unknown)

    let importAvailable: Bool

    private var deviceFlowTask: Task<Void, Never>?
    private var timerTask: Task<Void, Never>?

    init() {
        let hasToken: Bool
        if let token = try? Keychain.load(account: Self.tokenAccount), !token.isEmpty {
            hasToken = true
        } else {
            hasToken = false
        }
        authState = hasToken ? .signedIn : .signedOut
        importAvailable = AppsJsonImporter.fileExists()

        if hasToken {
            startSession()
        }
    }

    /// Returns the stored token, or nil if signed out.
    func currentToken() -> String? {
        guard let token = try? Keychain.load(account: Self.tokenAccount) else { return nil }
        return token
    }

    // MARK: - Auth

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
                self.startSession()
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
            startSession()
        } catch {
            authError = "Could not save token to Keychain: \(error.localizedDescription)"
        }
    }

    func signOut() {
        try? Keychain.delete(account: Self.tokenAccount)
        timerTask?.cancel()
        timerTask = nil
        authState = .signedOut
        lastPayload = nil
        lastFetchDate = nil
        fetchError = nil
        menuBarIcon = GaugeIcon.render(.unknown)
    }

    // MARK: - Usage refresh

    /// Starts (or restarts) the periodic refresh timer and performs an
    /// immediate refresh. Called once we have a token, whether from a
    /// previous session (init) or a fresh sign-in.
    private func startSession() {
        Task { await refresh() }

        timerTask?.cancel()
        timerTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: UInt64(Self.refreshInterval * 1_000_000_000))
                await self?.refresh()
            }
        }
    }

    /// Fetches the latest usage and updates the menu bar icon. Safe to call
    /// repeatedly (e.g. on popover open) — failures keep the last good data.
    func refresh() async {
        if let fixturePath = ProcessInfo.processInfo.environment["COPILOTGAUGE_FIXTURE"] {
            loadFixture(path: fixturePath)
            recomputeIcon()
            return
        }

        guard let token = currentToken() else {
            recomputeIcon()
            return
        }

        do {
            let payload = try await CopilotAPI.fetchUsage(token: token)
            lastPayload = payload
            lastFetchDate = Date()
            fetchError = nil
            if authState == .unauthorized {
                authState = .signedIn
            }
        } catch APIError.unauthorized {
            fetchError = APIError.unauthorized.errorDescription
            authState = .unauthorized
        } catch {
            fetchError = (error as? LocalizedError)?.errorDescription ?? "\(error)"
        }

        recomputeIcon()
    }

    /// Debug-only data source: `COPILOTGAUGE_FIXTURE=/path/to/file.json` loads
    /// a payload from disk instead of the network. Useful for exercising
    /// gauge states (low/high percent, unlimited, errors) without burning
    /// real quota. Safe to leave enabled in release builds.
    private func loadFixture(path: String) {
        let url = URL(fileURLWithPath: path)
        do {
            let data = try Data(contentsOf: url)
            lastPayload = try UsageParser.parse(data)
            lastFetchDate = Date()
            fetchError = nil
        } catch {
            fetchError = "Fixture load failed: \(error.localizedDescription)"
        }
    }

    var isStale: Bool {
        guard let lastFetchDate else { return false }
        return Date().timeIntervalSince(lastFetchDate) > Self.staleThreshold
    }

    private func recomputeIcon() {
        guard let payload = lastPayload else {
            menuBarIcon = GaugeIcon.render(.unknown)
            return
        }

        let stale = isStale
        if let primary = UsageParser.primaryQuota(of: payload) {
            let percent = UsageParser.percentRemaining(for: primary.snapshot) ?? 0
            menuBarIcon = GaugeIcon.render(.quota(percent: percent, stale: stale))
        } else {
            menuBarIcon = GaugeIcon.render(.unlimited(stale: stale))
        }
    }
}
