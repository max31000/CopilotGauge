import Foundation

/// Reads the OAuth token that VS Code / JetBrains Copilot plugins store in
/// `~/.config/github-copilot/apps.json`. See docs/API.md §2b.
enum AppsJsonImporter {
    static var defaultPath: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".config/github-copilot/apps.json")
    }

    static func fileExists(at url: URL = defaultPath) -> Bool {
        FileManager.default.fileExists(atPath: url.path)
    }

    /// Returns the first non-empty `oauth_token` found among the top-level
    /// entries of apps.json, or nil if the file is missing, unreadable, or
    /// contains no token.
    static func readToken(from url: URL = defaultPath) -> String? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }

        for value in json.values {
            if let entry = value as? [String: Any],
               let token = entry["oauth_token"] as? String,
               !token.isEmpty {
                return token
            }
        }
        return nil
    }
}
