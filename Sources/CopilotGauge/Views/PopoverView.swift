import SwiftUI
import AppKit

/// Details view shown when the menu bar icon is clicked while signed in.
struct PopoverView: View {
    @ObservedObject var appState: AppState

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
            footer
        }
        .padding(16)
        .frame(width: 280)
        .onAppear {
            Task { await appState.refresh() }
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
        if let lastFetchDate = appState.lastFetchDate {
            Text("Updated \(relativeFormatter.localizedString(for: lastFetchDate, relativeTo: Date()))")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }

    private var settingsSection: some View {
        VStack(alignment: .leading, spacing: 4) {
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
        }
        .toggleStyle(.switch)
        .font(.caption)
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

        return "Resets \(formatter.string(from: resetDate))"
    }

    private var relativeFormatter: RelativeDateTimeFormatter {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .abbreviated
        return formatter
    }
}
