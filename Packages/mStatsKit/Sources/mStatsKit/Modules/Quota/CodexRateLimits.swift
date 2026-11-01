import Foundation

/// Reads Codex's rate-limit usage out of its local session log (JSONL). Codex
/// writes `payload.rate_limits` with a `primary` (5-hour) and `secondary`
/// (weekly) window on every token-count event, so no login or network call is
/// needed. Pure so it is testable without any files.
enum CodexRateLimits {
    /// Newest event wins: lines are scanned from the end.
    static func parse(jsonl: String, now: Date = Date()) -> ProviderQuota? {
        for line in jsonl.split(separator: "\n").reversed() where line.contains("\"rate_limits\"") {
            guard let object = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any],
                  let limits = (object["payload"] as? [String: Any])?["rate_limits"] as? [String: Any]
            else { continue }
            let windows = ["primary", "secondary"].compactMap { window(limits[$0] as? [String: Any], now: now) }
            if !windows.isEmpty { return ProviderQuota(name: "Codex", windows: windows) }
        }
        return nil
    }

    private static func window(_ raw: [String: Any]?, now: Date) -> QuotaWindow? {
        guard let raw, let used = raw["used_percent"] as? Double, let minutes = raw["window_minutes"] as? Int else {
            return nil
        }
        let label = minutes >= 7 * 24 * 60 ? "Weekly" : "Session"
        let resetsAt = (raw["resets_at"] as? Double).map { Date(timeIntervalSince1970: $0) }
        // A reset time in the past means the window rolled over after this
        // event was logged, so the logged percentage no longer applies.
        if let resetsAt, resetsAt <= now { return QuotaWindow(label: label, usedPercent: 0, resetsAt: nil) }
        return QuotaWindow(label: label, usedPercent: used, resetsAt: resetsAt)
    }
}
