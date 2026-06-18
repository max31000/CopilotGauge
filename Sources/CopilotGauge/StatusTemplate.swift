import Foundation

/// Renders the Time custom-status text from a user-editable template.
///
/// Supported tokens (each expands to an integer, no `%` sign — the user adds
/// any literal text/`%`/emoji around them):
///   - `{used_percentage}`      → percent of quota used
///   - `{remaining_percentage}` → percent of quota remaining
///
/// Unknown `{tokens}` are left verbatim so saved templates keep working if we
/// add variables later.
enum StatusTemplate {
    static let defaultTemplate = "{used_percentage}% used"

    static func render(_ template: String, used: Int, remaining: Int) -> String {
        template
            .replacingOccurrences(of: "{used_percentage}", with: String(used))
            .replacingOccurrences(of: "{remaining_percentage}", with: String(remaining))
    }
}
