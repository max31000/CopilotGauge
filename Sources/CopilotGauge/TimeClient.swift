import Foundation

enum TimeError: Error, LocalizedError, Equatable {
    case unauthorized
    case server(Int)
    case network(String)
    case decoding(String)

    var errorDescription: String? {
        switch self {
        case .unauthorized:
            return "Time session expired or token is invalid. Paste a fresh MMAUTHTOKEN."
        case let .server(code):
            return "Time server error (\(code))."
        case let .network(message):
            return "Network error: \(message)"
        case let .decoding(message):
            return "Failed to parse Time response: \(message)"
        }
    }
}

/// Talks to the Time (Mattermost) REST API to publish the Copilot quota as the
/// user's custom status. Auth is the browser session token (`MMAUTHTOKEN`),
/// sent as a bearer token. See docs/TIME_INTEGRATION_PLAN.md.
struct TimeClient {
    /// Emoji used only when the user has no custom status set yet (the PUT
    /// requires a non-empty emoji). Once they pick one in Time, it's preserved.
    static let defaultEmoji = "robot_face"

    let baseURL: URL
    private let session: URLSession

    init(baseURL: URL = URL(string: "https://dodobrands.time-messenger.ru")!, session: URLSession = .shared) {
        self.baseURL = baseURL
        self.session = session
    }

    // MARK: - Request building (pure, unit-testable)

    static func meRequest(baseURL: URL, token: String) -> URLRequest {
        var request = URLRequest(url: baseURL.appendingPathComponent("api/v4/users/me"))
        request.httpMethod = "GET"
        request.timeoutInterval = 30
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        return request
    }

    static func customStatusRequest(baseURL: URL, token: String, text: String, emoji: String) throws -> URLRequest {
        var request = URLRequest(url: baseURL.appendingPathComponent("api/v4/users/me/status/custom"))
        request.httpMethod = "PUT"
        request.timeoutInterval = 30
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let body: [String: String] = ["emoji": emoji, "text": text, "duration": ""]
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        return request
    }

    /// Extracts the `username` field from a Mattermost `/users/me` response.
    static func parseUsername(fromUser data: Data) -> String? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let username = root["username"] as? String,
              !username.isEmpty else {
            return nil
        }
        return username
    }

    /// Extracts the emoji from a Mattermost user object's `props.customStatus`
    /// (a JSON-encoded string), or nil if no custom status is set.
    static func parseCustomStatusEmoji(fromUser data: Data) -> String? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let props = root["props"] as? [String: Any],
              let raw = props["customStatus"] as? String,
              let statusData = raw.data(using: .utf8),
              let status = try? JSONSerialization.jsonObject(with: statusData) as? [String: Any],
              let emoji = status["emoji"] as? String,
              !emoji.isEmpty else {
            return nil
        }
        return emoji
    }

    // MARK: - Calls

    /// Verifies a token by fetching `/users/me`, returning the username.
    /// Throws `TimeError.unauthorized` if the token is invalid/expired.
    func verify(token: String) async throws -> String {
        let data = try await send(Self.meRequest(baseURL: baseURL, token: token))
        guard let username = Self.parseUsername(fromUser: data) else {
            throw TimeError.decoding("missing username")
        }
        return username
    }

    /// Reads the user's current custom-status emoji so we can preserve it.
    func currentCustomStatusEmoji(token: String) async throws -> String? {
        let data = try await send(Self.meRequest(baseURL: baseURL, token: token))
        return Self.parseCustomStatusEmoji(fromUser: data)
    }

    /// Replaces the custom status with `text`, keeping `emoji`.
    func publish(text: String, emoji: String, token: String) async throws {
        _ = try await send(try Self.customStatusRequest(baseURL: baseURL, token: token, text: text, emoji: emoji))
    }

    @discardableResult
    private func send(_ request: URLRequest) async throws -> Data {
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw TimeError.network(error.localizedDescription)
        }

        guard let http = response as? HTTPURLResponse else {
            throw TimeError.network("non-HTTP response")
        }

        switch http.statusCode {
        case 200..<300:
            return data
        case 401, 403:
            throw TimeError.unauthorized
        default:
            throw TimeError.server(http.statusCode)
        }
    }
}
