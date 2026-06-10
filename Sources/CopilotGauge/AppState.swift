import AppKit
import Foundation
import ServiceManagement
import UserNotifications

enum AuthState: Equatable {
    case signedOut
    case authenticating
    /// We have a stored token but the API rejected it (401/403). The token
    /// is kept; only sign-out or a successful re-auth clears it.
    case unauthorized
    case signedIn
}

/// App-wide state: authentication, usage snapshot, refresh timer/backoff and
/// the rendered menu bar icon, plus quality-of-life settings.
@MainActor
final class AppState: ObservableObject {
    static let tokenAccount = "github-oauth-token"
    private static let staleThreshold: TimeInterval = 15 * 60

    private static let lowQuotaNotificationsKey = "lowQuotaNotificationsEnabled"
    private static let lowQuotaNotifiedResetKey = "lowQuotaNotifiedResetKey"
    private static let lowQuotaThreshold: Double = 10
    private static let maxLogLines = 50

    @Published private(set) var authState: AuthState
    @Published private(set) var deviceCode: DeviceCodeResponse?
    @Published var authError: String?

    @Published private(set) var lastPayload: UsagePayload?
    @Published private(set) var lastFetchDate: Date?
    @Published private(set) var fetchError: String?
    @Published private(set) var menuBarIcon: NSImage = GaugeIcon.render(.unknown)

    @Published private(set) var launchAtLogin: Bool
    @Published private(set) var launchAtLoginError: String?
    @Published private(set) var lowQuotaNotificationsEnabled: Bool
    @Published private(set) var diagnosticsLog: [String] = []

    let importAvailable: Bool

    private var deviceFlowTask: Task<Void, Never>?
    private var timerTask: Task<Void, Never>?
    private var failureCount = 0

    init() {
        let hasToken: Bool
        if let token = try? Keychain.load(account: Self.tokenAccount), !token.isEmpty {
            hasToken = true
        } else {
            hasToken = false
        }
        authState = hasToken ? .signedIn : .signedOut
        importAvailable = AppsJsonImporter.fileExists()
        launchAtLogin = SMAppService.mainApp.status == .enabled
        lowQuotaNotificationsEnabled = UserDefaults.standard.bool(forKey: Self.lowQuotaNotificationsKey)

        if hasToken {
            startSession()
        }

        // AppState lives for the lifetime of the app, so this observer is
        // intentionally never removed.
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                await self?.refresh()
            }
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
        failureCount = 0
        authState = .signedOut
        lastPayload = nil
        lastFetchDate = nil
        fetchError = nil
        menuBarIcon = GaugeIcon.render(.unknown)
    }

    // MARK: - Settings

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            launchAtLoginError = nil
        } catch {
            launchAtLoginError = error.localizedDescription
        }
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }

    func setLowQuotaNotificationsEnabled(_ enabled: Bool) {
        lowQuotaNotificationsEnabled = enabled
        UserDefaults.standard.set(enabled, forKey: Self.lowQuotaNotificationsKey)
        if enabled {
            Task {
                _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
            }
        }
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
                guard let self else { return }
                let delay = self.nextRefreshDelay()
                try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
                guard !Task.isCancelled else { return }
                await self.refresh()
            }
        }
    }

    /// Delay before the next periodic refresh. See `BackoffPolicy`.
    private func nextRefreshDelay() -> TimeInterval {
        BackoffPolicy.delay(afterConsecutiveFailures: failureCount)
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
            failureCount = 0
            if authState == .unauthorized {
                authState = .signedIn
            }
            if let primary = UsageParser.primaryQuota(of: payload), let percent = UsageParser.percentRemaining(for: primary.snapshot) {
                log("Fetched usage (HTTP 200), \(primary.id)=\(Int(percent.rounded()))%")
            } else {
                log("Fetched usage (HTTP 200), unlimited")
            }
            checkLowQuotaNotification(payload: payload)
        } catch let error as APIError {
            fetchError = error.errorDescription
            switch error {
            case .unauthorized:
                authState = .unauthorized
                log("Fetch failed: \(error.errorDescription ?? "unauthorized")")
            case .network, .server, .rateLimited:
                failureCount += 1
                log("Fetch failed: \(error.errorDescription ?? "transient error") — next retry in \(Int(nextRefreshDelay()))s")
            case .notFound, .decoding:
                log("Fetch failed: \(error.errorDescription ?? "unknown error")")
            }
        } catch {
            fetchError = (error as? LocalizedError)?.errorDescription ?? "\(error)"
            log("Fetch failed: \(fetchError ?? "unknown error")")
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
            log("Loaded fixture \(url.lastPathComponent)")
        } catch {
            fetchError = "Fixture load failed: \(error.localizedDescription)"
            log("Fixture load failed: \(error.localizedDescription)")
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

    // MARK: - Low-quota notification

    /// Fires a local notification once per quota-reset period, the first
    /// time `percentRemaining` drops below `lowQuotaThreshold`. "Already
    /// notified" is tracked per reset date in UserDefaults so it survives
    /// relaunches and isn't repeated every refresh.
    private func checkLowQuotaNotification(payload: UsagePayload) {
        guard lowQuotaNotificationsEnabled else { return }
        guard let primary = UsageParser.primaryQuota(of: payload),
              let percent = UsageParser.percentRemaining(for: primary.snapshot),
              percent < Self.lowQuotaThreshold else { return }

        let resetKey = payload.quotaResetDateUTC ?? payload.quotaResetDate ?? "unknown"
        if UserDefaults.standard.string(forKey: Self.lowQuotaNotifiedResetKey) == resetKey {
            return
        }
        UserDefaults.standard.set(resetKey, forKey: Self.lowQuotaNotifiedResetKey)

        let content = UNMutableNotificationContent()
        content.title = "Copilot quota running low"
        content.body = "\(Int(percent.rounded()))% of your premium quota remains."
        content.sound = .default
        let request = UNNotificationRequest(identifier: "low-quota-\(resetKey)", content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }

    // MARK: - Diagnostics

    /// Appends a line to the in-memory diagnostics ring buffer (capped at
    /// `maxLogLines`). Never include the token or Authorization header here.
    private func log(_ message: String) {
        let timestamp = ISO8601DateFormatter().string(from: Date())
        diagnosticsLog.append("[\(timestamp)] \(message)")
        if diagnosticsLog.count > Self.maxLogLines {
            diagnosticsLog.removeFirst(diagnosticsLog.count - Self.maxLogLines)
        }
    }

    /// Human-readable diagnostics summary for the "Copy diagnostics" button.
    /// Contains only state and redacted/derived payload fields — never the token.
    func diagnosticsText() -> String {
        let iso = ISO8601DateFormatter()
        var lines = [
            "CopilotGauge diagnostics",
            "Generated: \(iso.string(from: Date()))",
            "Auth state: \(authState)",
            "Plan: \(lastPayload?.copilotPlan ?? "unknown")",
            "Last fetch: \(lastFetchDate.map { iso.string(from: $0) } ?? "never")",
            "Stale: \(isStale)",
            "Consecutive failures: \(failureCount)",
            "",
            "Recent log:",
        ]
        lines.append(contentsOf: diagnosticsLog)
        return lines.joined(separator: "\n")
    }
}
