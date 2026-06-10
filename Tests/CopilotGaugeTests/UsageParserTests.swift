import Foundation
import Testing
@testable import CopilotGauge

private func loadFixture(_ name: String) throws -> Data {
    let url = try #require(Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Fixtures"))
    return try Data(contentsOf: url)
}

@Test func realSample() throws {
    let payload = try UsageParser.parse(try loadFixture("real_sample"))

    #expect(payload.copilotPlan == "enterprise")
    #expect(payload.quotaResetDate == "2026-07-01")

    let primary = try #require(UsageParser.primaryQuota(of: payload))
    #expect(primary.id == "premium_interactions")
    #expect(primary.snapshot.entitlement == 4000)
    #expect(primary.snapshot.remaining == 323)
    #expect(primary.snapshot.unlimited == false)

    #expect(UsageParser.percentRemaining(for: primary.snapshot) == 8.0)
}

@Test func resetDateParsedFromUTCString() throws {
    let payload = try UsageParser.parse(try loadFixture("real_sample"))
    let reset = UsageParser.resetDate(from: payload, now: Date())

    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC")!
    let comps = calendar.dateComponents([.year, .month, .day], from: reset)
    #expect(comps.year == 2026)
    #expect(comps.month == 7)
    #expect(comps.day == 1)
}

@Test func unlimitedAllMeansNoPrimaryQuota() throws {
    let payload = try UsageParser.parse(try loadFixture("unlimited_all"))
    #expect(UsageParser.primaryQuota(of: payload) == nil)
}

@Test func overagePayload() throws {
    let payload = try UsageParser.parse(try loadFixture("overage"))
    let primary = try #require(UsageParser.primaryQuota(of: payload))

    #expect(primary.snapshot.overageCount == 42)
    #expect(primary.snapshot.overagePermitted == true)
    #expect(UsageParser.percentRemaining(for: primary.snapshot) == 0)
}

@Test func missingPercentIsComputedFromRemainingAndEntitlement() throws {
    let payload = try UsageParser.parse(try loadFixture("missing_percent"))
    let primary = try #require(UsageParser.primaryQuota(of: payload))

    #expect(primary.snapshot.percentRemaining == nil)
    #expect(UsageParser.percentRemaining(for: primary.snapshot) == 20)
}

@Test func garbageResponseThrowsInsteadOfCrashing() throws {
    let data = try loadFixture("garbage")
    #expect(throws: UsageParserError.self) {
        try UsageParser.parse(data)
    }
}

@Test func unknownExtraFieldsStillParse() throws {
    let payload = try UsageParser.parse(try loadFixture("unknown_extra_fields"))
    let primary = try #require(UsageParser.primaryQuota(of: payload))

    #expect(primary.id == "premium_interactions")
    #expect(UsageParser.percentRemaining(for: primary.snapshot) == 42.5)
}

@Test func nextResetIsFirstOfFollowingMonthUTC() {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC")!
    let now = calendar.date(from: DateComponents(year: 2026, month: 6, day: 15, hour: 12))!

    let reset = UsageParser.nextReset(after: now)
    let comps = calendar.dateComponents([.year, .month, .day], from: reset)
    #expect(comps.year == 2026)
    #expect(comps.month == 7)
    #expect(comps.day == 1)
}
