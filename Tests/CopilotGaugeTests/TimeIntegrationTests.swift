import Foundation
import Testing
@testable import CopilotGauge

// MARK: - StatusTemplate

@Test func templateDefaultRendersUsedPercent() {
    // remaining 63 -> used 37
    #expect(StatusTemplate.render(StatusTemplate.defaultTemplate, used: 37, remaining: 63) == "37% used")
}

@Test func templateSubstitutesBothVariables() {
    let t = "{used_percentage}% used / {remaining_percentage}% left"
    #expect(StatusTemplate.render(t, used: 40, remaining: 60) == "40% used / 60% left")
}

@Test func templateLeavesUnknownTokensVerbatim() {
    #expect(StatusTemplate.render("{used_percentage}% ({unknown})", used: 5, remaining: 95) == "5% ({unknown})")
}

@Test func templateBoundaryValues() {
    #expect(StatusTemplate.render("{used_percentage}", used: 0, remaining: 100) == "0")
    #expect(StatusTemplate.render("{used_percentage}", used: 100, remaining: 0) == "100")
}

// MARK: - used/remaining rounding (mirrors AppState.publishToTimeIfNeeded)

private func usedRemaining(fromPercentRemaining percent: Double) -> (used: Int, remaining: Int) {
    let remaining = Int(percent.rounded())
    return (100 - remaining, remaining)
}

@Test func usedRemainingRounding() {
    #expect(usedRemaining(fromPercentRemaining: 63.0) == (37, 63))
    #expect(usedRemaining(fromPercentRemaining: 62.6) == (37, 63)) // rounds to 63
    #expect(usedRemaining(fromPercentRemaining: 62.4) == (38, 62)) // rounds to 62
    #expect(usedRemaining(fromPercentRemaining: 0.0) == (100, 0))
    #expect(usedRemaining(fromPercentRemaining: 100.0) == (0, 100))
}

// MARK: - TimeClient request building

private let testBase = URL(string: "https://time.example.com")!

@Test func meRequestShape() {
    let req = TimeClient.meRequest(baseURL: testBase, token: "abc123")
    #expect(req.httpMethod == "GET")
    #expect(req.url?.absoluteString == "https://time.example.com/api/v4/users/me")
    #expect(req.value(forHTTPHeaderField: "Authorization") == "Bearer abc123")
}

@Test func customStatusRequestShape() throws {
    let req = try TimeClient.customStatusRequest(baseURL: testBase, token: "tok", text: "37% used", emoji: "mango")
    #expect(req.httpMethod == "PUT")
    #expect(req.url?.absoluteString == "https://time.example.com/api/v4/users/me/status/custom")
    #expect(req.value(forHTTPHeaderField: "Authorization") == "Bearer tok")
    #expect(req.value(forHTTPHeaderField: "Content-Type") == "application/json")

    let body = try #require(req.httpBody)
    let json = try #require(try JSONSerialization.jsonObject(with: body) as? [String: String])
    #expect(json["emoji"] == "mango")
    #expect(json["text"] == "37% used")
    #expect(json["duration"] == "")
}

// MARK: - TimeClient username parsing (verify)

@Test func parseUsernameFromUserResponse() {
    let json = #"{"id":"u1","username":"max31000","props":{}}"#
    #expect(TimeClient.parseUsername(fromUser: Data(json.utf8)) == "max31000")
}

@Test func parseUsernameReturnsNilWhenMissing() {
    let json = #"{"id":"u1","props":{}}"#
    #expect(TimeClient.parseUsername(fromUser: Data(json.utf8)) == nil)
}

@Test func parseUsernameReturnsNilWhenEmpty() {
    let json = #"{"id":"u1","username":"","props":{}}"#
    #expect(TimeClient.parseUsername(fromUser: Data(json.utf8)) == nil)
}

// MARK: - shouldPublish (change-only cache vs. force)

@Test func shouldPublishWhenTextChanged() {
    #expect(AppState.shouldPublish(rendered: "37% used", cached: "38% used", force: false))
}

@Test func shouldNotPublishWhenTextUnchanged() {
    #expect(!AppState.shouldPublish(rendered: "37% used", cached: "37% used", force: false))
}

@Test func shouldNotPublishWhenNoCacheYet() {
    #expect(AppState.shouldPublish(rendered: "37% used", cached: nil, force: false))
}

@Test func forcePublishesEvenWhenUnchanged() {
    #expect(AppState.shouldPublish(rendered: "37% used", cached: "37% used", force: true))
}

// MARK: - TimeClient custom-status emoji parsing

@Test func parseEmojiFromUserProps() {
    let json = """
    {"id":"u1","props":{"customStatus":"{\\"emoji\\":\\"mango\\",\\"text\\":\\"On vacation\\"}"}}
    """
    #expect(TimeClient.parseCustomStatusEmoji(fromUser: Data(json.utf8)) == "mango")
}

@Test func parseEmojiReturnsNilWhenNoCustomStatus() {
    let json = #"{"id":"u1","props":{}}"#
    #expect(TimeClient.parseCustomStatusEmoji(fromUser: Data(json.utf8)) == nil)
}

@Test func parseEmojiReturnsNilWhenEmptyEmoji() {
    let json = """
    {"id":"u1","props":{"customStatus":"{\\"emoji\\":\\"\\",\\"text\\":\\"x\\"}"}}
    """
    #expect(TimeClient.parseCustomStatusEmoji(fromUser: Data(json.utf8)) == nil)
}
