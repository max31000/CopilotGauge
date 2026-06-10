import Foundation
import Testing
@testable import CopilotGauge

// MARK: - DeviceFlow.parseTokenResponse (pure, no network)

@Test func parseTokenResponseSuccess() throws {
    let json = """
    {"access_token":"gho_abc123","token_type":"bearer","scope":"read:user"}
    """
    let token = try DeviceFlow.parseTokenResponse(Data(json.utf8))
    #expect(token == "gho_abc123")
}

@Test func parseTokenResponseAuthorizationPending() {
    let json = """
    {"error":"authorization_pending"}
    """
    #expect(throws: DeviceFlowError.authorizationPending) {
        try DeviceFlow.parseTokenResponse(Data(json.utf8))
    }
}

@Test func parseTokenResponseSlowDown() {
    let json = """
    {"error":"slow_down","interval":10}
    """
    #expect(throws: DeviceFlowError.slowDown(interval: 10)) {
        try DeviceFlow.parseTokenResponse(Data(json.utf8))
    }
}

@Test func parseTokenResponseExpiredToken() {
    let json = """
    {"error":"expired_token"}
    """
    #expect(throws: DeviceFlowError.expiredToken) {
        try DeviceFlow.parseTokenResponse(Data(json.utf8))
    }
}

@Test func parseTokenResponseAccessDenied() {
    let json = """
    {"error":"access_denied"}
    """
    #expect(throws: DeviceFlowError.accessDenied) {
        try DeviceFlow.parseTokenResponse(Data(json.utf8))
    }
}

@Test func parseTokenResponseUnknownError() {
    let json = """
    {"error":"something_new"}
    """
    #expect(throws: DeviceFlowError.other("something_new")) {
        try DeviceFlow.parseTokenResponse(Data(json.utf8))
    }
}

// MARK: - AppsJsonImporter (file I/O against a temp directory, no network)

@Test func appsJsonImporterReadsFirstToken() throws {
    let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }

    let url = dir.appending(path: "apps.json")
    let json = """
    {"github.copilot": {"oauth_token": "gho_fromide", "user": "max31000"}}
    """
    try Data(json.utf8).write(to: url)

    #expect(AppsJsonImporter.fileExists(at: url))
    #expect(AppsJsonImporter.readToken(from: url) == "gho_fromide")
}

@Test func appsJsonImporterMissingFile() {
    let url = FileManager.default.temporaryDirectory.appending(path: "does-not-exist-\(UUID().uuidString).json")
    #expect(AppsJsonImporter.fileExists(at: url) == false)
    #expect(AppsJsonImporter.readToken(from: url) == nil)
}

@Test func appsJsonImporterMalformedFile() throws {
    let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }

    let url = dir.appending(path: "apps.json")
    try Data("not json".utf8).write(to: url)

    #expect(AppsJsonImporter.readToken(from: url) == nil)
}

// MARK: - Keychain round trip

@Test func keychainSaveLoadDeleteRoundTrip() throws {
    let account = "test-\(UUID().uuidString)"
    defer { try? Keychain.delete(account: account) }

    #expect(try Keychain.load(account: account) == nil)

    try Keychain.save("secret-value", account: account)
    #expect(try Keychain.load(account: account) == "secret-value")

    try Keychain.save("updated-value", account: account)
    #expect(try Keychain.load(account: account) == "updated-value")

    try Keychain.delete(account: account)
    #expect(try Keychain.load(account: account) == nil)
}
