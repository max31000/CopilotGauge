import Foundation

/// One entry of `quota_snapshots` in the copilot_internal/user response.
/// All fields are optional — the endpoint is internal/undocumented and may
/// change shape without notice. Only `decode` what we actually use.
struct QuotaSnapshot: Codable, Equatable {
    let quotaID: String?
    let entitlement: Double?
    let remaining: Double?
    let quotaRemaining: Double?
    let percentRemaining: Double?
    let unlimited: Bool?
    let hasQuota: Bool?
    let overageCount: Double?
    let overagePermitted: Bool?
    let tokenBasedBilling: Bool?
    let timestampUTC: String?

    enum CodingKeys: String, CodingKey {
        case quotaID = "quota_id"
        case entitlement
        case remaining
        case quotaRemaining = "quota_remaining"
        case percentRemaining = "percent_remaining"
        case unlimited
        case hasQuota = "has_quota"
        case overageCount = "overage_count"
        case overagePermitted = "overage_permitted"
        case tokenBasedBilling = "token_based_billing"
        case timestampUTC = "timestamp_utc"
    }
}

/// The relevant subset of `GET /copilot_internal/user`. See docs/API.md.
struct UsagePayload: Codable, Equatable {
    let copilotPlan: String?
    let quotaResetDate: String?
    let quotaResetDateUTC: String?
    let quotaSnapshots: [String: QuotaSnapshot]?

    enum CodingKeys: String, CodingKey {
        case copilotPlan = "copilot_plan"
        case quotaResetDate = "quota_reset_date"
        case quotaResetDateUTC = "quota_reset_date_utc"
        case quotaSnapshots = "quota_snapshots"
    }
}
