import Foundation

enum APIError: Error, LocalizedError, Equatable {
    case unauthorized
    case notFound
    case rateLimited
    case server(Int)
    case network(String)
    case decoding(String)

    var errorDescription: String? {
        switch self {
        case .unauthorized:
            return "GitHub rejected the token (401/403). Re-authorization required."
        case .notFound:
            return "Copilot usage endpoint returned 404."
        case .rateLimited:
            return "Rate limited by GitHub (429)."
        case let .server(code):
            return "GitHub server error (\(code))."
        case let .network(message):
            return "Network error: \(message)"
        case let .decoding(message):
            return "Failed to parse response: \(message)"
        }
    }
}

/// Talks to the internal `copilot_internal/user` endpoint. See docs/API.md
/// for the verified contract, headers and status-code mapping.
enum CopilotAPI {
    static let usageURL = URL(string: "https://api.github.com/copilot_internal/user")!

    static func fetchUsage(token: String, session: URLSession = .shared) async throws -> UsagePayload {
        var request = URLRequest(url: usageURL)
        request.httpMethod = "GET"
        request.timeoutInterval = 30
        request.setValue("token \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("vscode/1.96.2", forHTTPHeaderField: "Editor-Version")
        request.setValue("copilot-chat/0.26.7", forHTTPHeaderField: "Editor-Plugin-Version")
        request.setValue("GitHubCopilotChat/0.26.7", forHTTPHeaderField: "User-Agent")
        request.setValue("2025-04-01", forHTTPHeaderField: "X-Github-Api-Version")

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw APIError.network(error.localizedDescription)
        }

        guard let http = response as? HTTPURLResponse else {
            throw APIError.network("non-HTTP response")
        }

        switch http.statusCode {
        case 200..<300:
            do {
                return try UsageParser.parse(data)
            } catch {
                throw APIError.decoding(error.localizedDescription)
            }
        case 401, 403:
            throw APIError.unauthorized
        case 404:
            throw APIError.notFound
        case 429:
            throw APIError.rateLimited
        default:
            throw APIError.server(http.statusCode)
        }
    }
}
