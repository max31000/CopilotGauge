import Foundation

/// Pure backoff policy for the periodic refresh timer: the normal cadence
/// on success, escalating delays after consecutive transient failures
/// (network error, server error, rate limit), capped at 16 minutes so the
/// timer never busy-loops.
enum BackoffPolicy {
    static let normalInterval: TimeInterval = 5 * 60
    /// 1, 2, 4, 8, 16 minutes.
    static let delays: [TimeInterval] = [60, 120, 240, 480, 960]

    static func delay(afterConsecutiveFailures failureCount: Int) -> TimeInterval {
        guard failureCount > 0 else { return normalInterval }
        let index = min(failureCount - 1, delays.count - 1)
        return delays[index]
    }
}
