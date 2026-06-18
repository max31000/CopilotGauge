import SwiftUI
import AppKit

/// Details view shown when the menu bar icon is clicked while signed in.
struct PopoverView: View {
    @ObservedObject var appState: AppState

    @State private var timeTokenField = ""
    @State private var showTokenField = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("GitHub Copilot")
                .font(.headline)

            if appState.authState == .unauthorized {
                reauthorizeBanner
            }

            quotaSection
            secondaryQuotaSection
            statusSection

            Divider()
            settingsSection

            Divider()
            timeSection

            Divider()
            footer
        }
        .padding(16)
        .frame(width: 300)
        .onAppear {
            Task {
                await appState.refresh()
                await appState.verifyTimeTokenIfStale()
            }
        }
    }

    // MARK: - Sections

    private var reauthorizeBanner: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("GitHub rejected the stored token.")
                .font(.caption)
                .foregroundStyle(.red)
            Button("Sign in again") {
                appState.startDeviceFlow()
            }
            .buttonStyle(.borderedProminent)
        }
    }

    @ViewBuilder
    private var quotaSection: some View {
        if let payload = appState.lastPayload {
            if let primary = primaryQuota(of: payload) {
                primaryQuotaView(primary, payload: payload)
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Unlimited")
                        .font(.system(size: 24, weight: .semibold))
                    Text("No quota limit on this plan")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
        } else if let error = appState.fetchError {
            VStack(alignment: .leading, spacing: 4) {
                Text("No data yet")
                    .font(.subheadline)
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
            }
        } else {
            ProgressView("Loading…")
        }
    }

    private func primaryQuotaView(_ primary: (id: String, snapshot: QuotaSnapshot), payload: UsagePayload) -> some View {
        let percent = UsageParser.percentRemaining(for: primary.snapshot) ?? 0
        let overage = primary.snapshot.overageCount ?? 0

        return VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text("\(Int(percent.rounded()))%")
                    .font(.system(size: 32, weight: .semibold))
                Text("remaining")
                    .foregroundStyle(.secondary)
            }

            if let remaining = primary.snapshot.remaining, let total = primary.snapshot.entitlement, total > 0 {
                Text("\(Int(remaining.rounded())) / \(Int(total.rounded())) \u{2014} \(quotaDisplayName(primary.id))")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            if overage > 0 {
                let permitted = primary.snapshot.overagePermitted ?? false
                Text("Overage: \(Int(overage.rounded())) \u{00B7} \(permitted ? "permitted" : "blocked")")
                    .font(.caption)
                    .foregroundStyle(permitted ? .orange : .red)
            }

            Text(resetText(payload: payload))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private var secondaryQuotaSection: some View {
        if let payload = appState.lastPayload, let snapshots = payload.quotaSnapshots {
            let primaryID = primaryQuota(of: payload)?.id
            let others = snapshots
                .filter { $0.key != primaryID }
                .sorted { $0.key < $1.key }

            if !others.isEmpty {
                Divider()
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(others, id: \.key) { id, snapshot in
                        HStack {
                            Text(quotaDisplayName(id))
                            Spacer()
                            secondaryQuotaValue(snapshot)
                                .foregroundStyle(.secondary)
                        }
                        .font(.caption)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func secondaryQuotaValue(_ snapshot: QuotaSnapshot) -> some View {
        if snapshot.unlimited == true {
            Text("Unlimited")
        } else if let remaining = snapshot.remaining, let total = snapshot.entitlement, total > 0 {
            Text("\(Int(remaining.rounded())) / \(Int(total.rounded()))")
        } else {
            Text("\u{2014}")
        }
    }

    @ViewBuilder
    private var statusSection: some View {
        if appState.isStale {
            Label("Data may be stale", systemImage: "exclamationmark.triangle")
                .font(.caption)
                .foregroundStyle(.orange)
        }
        if let error = appState.fetchError, appState.lastPayload != nil {
            Text(error)
                .font(.caption)
                .foregroundStyle(.red)
        }
    }

    private var settingsSection: some View {
        VStack(alignment: .leading, spacing: 4) {
            sectionLabel("Settings")
            Toggle("Launch at login", isOn: Binding(
                get: { appState.launchAtLogin },
                set: { appState.setLaunchAtLogin($0) }
            ))
            if let error = appState.launchAtLoginError {
                Text(error)
                    .font(.caption2)
                    .foregroundStyle(.red)
            }
            Toggle("Notify when quota is low", isOn: Binding(
                get: { appState.lowQuotaNotificationsEnabled },
                set: { appState.setLowQuotaNotificationsEnabled($0) }
            ))
            Toggle("Show Copilot mark in icon", isOn: Binding(
                get: { appState.showCopilotMark },
                set: { appState.setShowCopilotMark($0) }
            ))
        }
        .toggleStyle(.switch)
        .font(.caption)
    }

    private var timeSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                sectionLabel("Time status")
                Spacer()
                connectionChip
            }

            Toggle("Publish quota to Time", isOn: Binding(
                get: { appState.timeIntegrationEnabled },
                set: { appState.setTimeIntegrationEnabled($0) }
            ))
            .toggleStyle(.switch)

            if appState.timeIntegrationEnabled {
                VStack(alignment: .leading, spacing: 6) {
                    templateField

                    if let preview = templatePreview {
                        Text(preview)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    Text("Variables: {used_percentage}, {remaining_percentage}")
                        .font(.caption2)
                        .foregroundStyle(.secondary)

                    publishStatusRow
                    tokenArea
                }
                .padding(.leading, 4)
            }
        }
        .font(.caption)
    }

    // MARK: - Time section subviews

    @ViewBuilder
    private var connectionChip: some View {
        switch appState.timeConnection {
        case .noToken:
            chip(text: "No token", color: .secondary)
        case .verifying:
            chip(text: "Checking…", color: .secondary)
        case let .connected(username):
            chip(text: "@\(username)", color: .green)
        case .invalid:
            chip(text: "Session expired", color: .red)
        }
    }

    private func chip(text: String, color: Color) -> some View {
        HStack(spacing: 4) {
            Circle()
                .fill(color)
                .frame(width: 6, height: 6)
            Text(text)
        }
        .font(.caption2)
        .padding(.horizontal, 6)
        .padding(.vertical, 2)
        .background(Capsule().fill(color.opacity(0.15)))
        .foregroundStyle(color)
    }

    private var templateField: some View {
        TextField("Status template", text: Binding(
            get: { appState.timeStatusTemplate },
            set: { appState.setTimeStatusTemplate($0) }
        ))
        .textFieldStyle(.roundedBorder)
    }

    private var templatePreview: String? {
        guard let (used, remaining) = appState.currentUsedRemaining() else { return nil }
        let rendered = StatusTemplate.render(appState.timeStatusTemplate, used: used, remaining: remaining)
        return "Preview: \(rendered)"
    }

    private var publishStatusRow: some View {
        HStack {
            if let last = appState.timeLastPublished {
                Text("\u{2713} Published \u{201C}\(last.text)\u{201D} \u{00B7} \(relativeFormatter.localizedString(for: last.date, relativeTo: Date()))")
            } else {
                Text("Not published yet")
            }
            Spacer()
            Button("Publish now") {
                Task { await appState.publishToTimeIfNeeded(force: true) }
            }
        }
        .font(.caption2)
        .foregroundStyle(.secondary)
    }

    @ViewBuilder
    private var tokenArea: some View {
        switch appState.timeConnection {
        case .connected where !showTokenField:
            HStack(spacing: 4) {
                Button("Change token…") { showTokenField = true }
                Text("\u{00B7}")
                    .foregroundStyle(.secondary)
                Button("Forget token") {
                    appState.forgetTimeToken()
                    timeTokenField = ""
                    showTokenField = false
                }
            }
            .buttonStyle(.plain)
            .foregroundStyle(Color.accentColor)
            .font(.caption2)
        default:
            tokenInputArea
        }
    }

    private var tokenInputArea: some View {
        VStack(alignment: .leading, spacing: 4) {
            if case let .invalid(message) = appState.timeConnection {
                Text(message)
                    .font(.caption2)
                    .foregroundStyle(.red)
            }
            HStack(spacing: 6) {
                SecureField("Paste MMAUTHTOKEN", text: $timeTokenField)
                    .textFieldStyle(.roundedBorder)
                if appState.timeConnection == .verifying {
                    ProgressView()
                        .controlSize(.small)
                } else {
                    Button("Connect") {
                        let token = timeTokenField
                        timeTokenField = ""
                        showTokenField = false
                        Task { await appState.connectTime(token: token) }
                    }
                    .disabled(timeTokenField.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            Text("Time in browser \u{2192} DevTools \u{2192} Application \u{2192} Cookies \u{2192} MMAUTHTOKEN")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Button("Refresh") {
                    Task { await appState.refresh() }
                }
                Spacer()
                Button("Copy diagnostics") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(appState.diagnosticsText(), forType: .string)
                }
            }
            HStack {
                Spacer()
                Button("Sign out") { appState.signOut() }
                Button("Quit") { NSApplication.shared.terminate(nil) }
            }
        }
        .font(.caption)
    }

    // MARK: - Helpers

    private func sectionLabel(_ text: String) -> some View {
        Text(text.uppercased())
            .font(.caption2)
            .foregroundStyle(.tertiary)
    }

    private func primaryQuota(of payload: UsagePayload) -> (id: String, snapshot: QuotaSnapshot)? {
        UsageParser.primaryQuota(of: payload)
    }

    private func quotaDisplayName(_ id: String) -> String {
        switch id {
        case "premium_interactions": return "Premium interactions"
        case "chat": return "Chat"
        case "completions": return "Completions"
        default: return id.replacingOccurrences(of: "_", with: " ").capitalized
        }
    }

    private func resetText(payload: UsagePayload) -> String {
        let resetDate = UsageParser.resetDate(from: payload, now: Date())
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!

        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.dateStyle = .long
        formatter.timeStyle = .none

        var text = "Resets \(formatter.string(from: resetDate))"
        if let lastFetchDate = appState.lastFetchDate {
            text += " \u{00B7} updated \(relativeFormatter.localizedString(for: lastFetchDate, relativeTo: Date()))"
        }
        return text
    }

    private var relativeFormatter: RelativeDateTimeFormatter {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .abbreviated
        return formatter
    }
}
