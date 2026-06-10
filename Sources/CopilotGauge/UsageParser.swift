import Foundation

enum UsageParserError: Error, LocalizedError {
    case invalidJSON

    var errorDescription: String? {
        switch self {
        case .invalidJSON:
            return "Response was not valid JSON in the expected shape."
        }
    }
}

/// Pure, network-free parsing of the copilot_internal/user payload.
/// Kept separate from CopilotAPI so it can be unit tested against fixtures.
enum UsageParser {
    static func parse(_ data: Data) throws -> UsagePayload {
        do {
            return try JSONDecoder().decode(UsagePayload.self, from: data)
        } catch {
            throw UsageParserError.invalidJSON
        }
    }

    /// The quota snapshot that should drive the gauge, in priority order:
    /// 1. `premium_interactions` if present and not unlimited.
    /// 2. The first snapshot that has a real (non-unlimited) quota.
    /// 3. `nil` if every snapshot is unlimited (or there are none) — "unlimited mode".
    static func primaryQuota(of payload: UsagePayload) -> (id: String, snapshot: QuotaSnapshot)? {
        guard let snapshots = payload.quotaSnapshots, !snapshots.isEmpty else {
            return nil
        }

        if let premium = snapshots["premium_interactions"], premium.unlimited != true {
            return ("premium_interactions", premium)
        }

        if let usable = snapshots.first(where: { _, snapshot in
            snapshot.unlimited != true && (snapshot.hasQuota ?? true)
        }) {
            return (usable.key, usable.value)
        }

        return nil
    }

    /// Percent remaining, 0...100. Prefers the API-provided value; falls back
    /// to computing it from `remaining` (or `quota_remaining`) / `entitlement`.
    static func percentRemaining(for snapshot: QuotaSnapshot) -> Double? {
        if let percent = snapshot.percentRemaining {
            return min(100, max(0, percent))
        }
        if let entitlement = snapshot.entitlement, entitlement > 0,
           let remaining = snapshot.remaining ?? snapshot.quotaRemaining {
            return min(100, max(0, 100 * remaining / entitlement))
        }
        return nil
    }

    /// The next quota reset, preferring the API-provided date(s); falls back
    /// to the 1st of next month UTC if the payload doesn't say.
    static func resetDate(from payload: UsagePayload, now: Date) -> Date {
        if let utc = payload.quotaResetDateUTC, let date = parseISO8601(utc) {
            return date
        }
        if let dateOnly = payload.quotaResetDate {
            let formatter = DateFormatter()
            formatter.dateFormat = "yyyy-MM-dd"
            formatter.timeZone = TimeZone(identifier: "UTC")
            formatter.calendar = Calendar(identifier: .gregorian)
            if let date = formatter.date(from: dateOnly) {
                return date
            }
        }
        return nextReset(after: now)
    }

    static func nextReset(after date: Date) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let comps = calendar.dateComponents([.year, .month], from: date)
        var nextComps = DateComponents()
        nextComps.year = comps.year
        nextComps.month = (comps.month ?? 1) + 1
        nextComps.day = 1
        return calendar.date(from: nextComps) ?? date
    }

    private static func parseISO8601(_ string: String) -> Date? {
        let withFractional = ISO8601DateFormatter()
        withFractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = withFractional.date(from: string) {
            return date
        }
        let basic = ISO8601DateFormatter()
        basic.formatOptions = [.withInternetDateTime]
        return basic.date(from: string)
    }
}
