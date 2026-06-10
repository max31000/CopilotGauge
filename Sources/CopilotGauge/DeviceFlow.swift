import Foundation

enum DeviceFlowError: Error, LocalizedError, Equatable {
    case invalidResponse
    case authorizationPending
    case slowDown(interval: Int)
    case expiredToken
    case accessDenied
    case other(String)

    var errorDescription: String? {
        switch self {
        case .invalidResponse:
            return "GitHub returned an unexpected response."
        case .authorizationPending:
            return "Waiting for authorization in the browser…"
        case let .slowDown(interval):
            return "Polling too fast; slowing down to every \(interval)s."
        case .expiredToken:
            return "The sign-in code expired before it was used. Please try again."
        case .accessDenied:
            return "Sign-in was cancelled."
        case let .other(message):
            return "GitHub sign-in failed: \(message)"
        }
    }
}

struct DeviceCodeResponse: Decodable, Sendable {
    let deviceCode: String
    let userCode: String
    let verificationURI: String
    let expiresIn: Int
    let interval: Int

    enum CodingKeys: String, CodingKey {
        case deviceCode = "device_code"
        case userCode = "user_code"
        case verificationURI = "verification_uri"
        case expiresIn = "expires_in"
        case interval
    }
}

struct AccessTokenSuccess: Decodable, Sendable {
    let accessToken: String
    let tokenType: String
    let scope: String

    enum CodingKeys: String, CodingKey {
        case accessToken = "access_token"
        case tokenType = "token_type"
        case scope
    }
}

struct AccessTokenErrorResponse: Decodable, Sendable {
    let error: String
    let interval: Int?
}

/// GitHub OAuth Device Flow. See docs/API.md §2a for the verified contract
/// (client_id, scopes, endpoints, error codes).
enum DeviceFlow {
    static let clientID = "Iv1.b507a08c87ecfe98"
    static let scope = "read:user"

    static func requestDeviceCode(session: URLSession = .shared) async throws -> DeviceCodeResponse {
        var request = URLRequest(url: URL(string: "https://github.com/login/device/code")!)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = formBody(["client_id": clientID, "scope": scope])

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            throw DeviceFlowError.invalidResponse
        }
        return try JSONDecoder().decode(DeviceCodeResponse.self, from: data)
    }

    /// Pure parsing of the access-token endpoint response: returns the token
    /// on success, or throws the corresponding `DeviceFlowError` for the
    /// documented `{"error": "..."}` shapes. No I/O — testable with fixtures.
    static func parseTokenResponse(_ data: Data) throws -> String {
        if let success = try? JSONDecoder().decode(AccessTokenSuccess.self, from: data),
           !success.accessToken.isEmpty {
            return success.accessToken
        }

        let errorResponse = try JSONDecoder().decode(AccessTokenErrorResponse.self, from: data)
        switch errorResponse.error {
        case "authorization_pending":
            throw DeviceFlowError.authorizationPending
        case "slow_down":
            throw DeviceFlowError.slowDown(interval: errorResponse.interval ?? 5)
        case "expired_token":
            throw DeviceFlowError.expiredToken
        case "access_denied":
            throw DeviceFlowError.accessDenied
        default:
            throw DeviceFlowError.other(errorResponse.error)
        }
    }

    /// Polls the access-token endpoint once.
    static func pollOnce(deviceCode: String, session: URLSession = .shared) async throws -> String {
        var request = URLRequest(url: URL(string: "https://github.com/login/oauth/access_token")!)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = formBody([
            "client_id": clientID,
            "device_code": deviceCode,
            "grant_type": "urn:ietf:params:oauth:grant-type:device_code",
        ])

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            throw DeviceFlowError.invalidResponse
        }
        return try parseTokenResponse(data)
    }

    /// Drives the full polling loop until success, expiry, or denial.
    /// `onWaiting` is called after each "still pending" poll so the UI can
    /// reflect progress; it is not called on the final success/failure.
    static func pollForToken(
        deviceCode: String,
        interval initialInterval: Int,
        expiresIn: Int,
        session: URLSession = .shared,
        onWaiting: (@Sendable () -> Void)? = nil
    ) async throws -> String {
        var interval = max(initialInterval, 1)
        let deadline = Date().addingTimeInterval(TimeInterval(expiresIn))

        while Date() < deadline {
            try await Task.sleep(nanoseconds: UInt64(interval) * 1_000_000_000)
            do {
                return try await pollOnce(deviceCode: deviceCode, session: session)
            } catch DeviceFlowError.authorizationPending {
                onWaiting?()
            } catch let DeviceFlowError.slowDown(newInterval) {
                interval = max(newInterval, interval + 5)
                onWaiting?()
            }
        }
        throw DeviceFlowError.expiredToken
    }

    private static func formBody(_ params: [String: String]) -> Data {
        let pairs = params.map { key, value -> String in
            let encodedKey = key.addingPercentEncoding(withAllowedCharacters: .urlQueryParamAllowed) ?? key
            let encodedValue = value.addingPercentEncoding(withAllowedCharacters: .urlQueryParamAllowed) ?? value
            return "\(encodedKey)=\(encodedValue)"
        }
        return Data(pairs.joined(separator: "&").utf8)
    }
}

private extension CharacterSet {
    static let urlQueryParamAllowed: CharacterSet = {
        var set = CharacterSet.alphanumerics
        set.insert(charactersIn: "-._~")
        return set
    }()
}
