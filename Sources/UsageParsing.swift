import Foundation

struct UsageWindow: Equatable {
    var label: String
    var percent: Double
    var resetsAt: Date?
}

/// An agent is about to hit a limit when any of its windows is at or above this share.
let agentLimitWarning: Double = 90

func nearLimit(_ windows: [UsageWindow]) -> Bool {
    windows.contains { $0.percent >= agentLimitWarning }
}

func windowLabel(minutes: Int) -> String {
    if minutes == 10080 { return "Week" }
    if minutes > 0, minutes % 1440 == 0 { return "\(minutes / 1440)d" }
    return "\(minutes / 60)h"
}

/// A window whose reset time has passed is back at 0%.
private func window(_ label: String, _ used: Double, _ resetsAt: Date?, now: Date) -> UsageWindow {
    UsageWindow(label: label, percent: (resetsAt.map { $0 < now } ?? false) ? 0 : used, resetsAt: resetsAt)
}

/// Newest `rate_limits` entry in a Codex session log (JSONL, newest lines last).
func codexUsage(jsonl: String, now: Date) -> [UsageWindow]? {
    for line in jsonl.split(separator: "\n").reversed() where line.contains("\"rate_limits\"") {
        guard let obj = try? JSONSerialization.jsonObject(with: Data(line.utf8)),
              let limits = find("rate_limits", in: obj) as? [String: Any] else { continue }
        let windows = ["primary", "secondary"].compactMap { key -> UsageWindow? in
            guard let w = limits[key] as? [String: Any], let used = (w["used_percent"] as? NSNumber)?.doubleValue else { return nil }
            let resets = (w["resets_at"] as? NSNumber).map { Date(timeIntervalSince1970: $0.doubleValue) }
            return window(windowLabel(minutes: (w["window_minutes"] as? NSNumber)?.intValue ?? 0), used, resets, now: now)
        }
        if !windows.isEmpty { return windows }
    }
    return nil
}

private func find(_ key: String, in obj: Any) -> Any? {
    if let dict = obj as? [String: Any] {
        if let value = dict[key] { return value }
        return dict.values.lazy.compactMap { find(key, in: $0) }.first
    }
    if let array = obj as? [Any] { return array.lazy.compactMap { find(key, in: $0) }.first }
    return nil
}

/// stream-json output of `claude` answering a `get_usage` control request; its `rate_limits` has the OAuth usage shape.
func claudeUsage(cliOutput: Data, now: Date) -> [UsageWindow]? {
    for line in cliOutput.split(separator: UInt8(ascii: "\n")) {
        guard let message = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
              message["type"] as? String == "control_response",
              let response = message["response"] as? [String: Any],
              response["request_id"] as? String == "usage" else { continue }
        guard let result = response["response"] as? [String: Any],
              let limits = result["rate_limits"] as? [String: Any],
              let json = try? JSONSerialization.data(withJSONObject: limits) else { return nil }
        return claudeUsage(json: json, now: now)
    }
    return nil
}

/// Claude usage limits: {"five_hour": {"utilization": 34.0, "resets_at": "<ISO 8601>"}, "seven_day": {...}}.
func claudeUsage(json: Data, now: Date) -> [UsageWindow]? {
    guard let dict = try? JSONSerialization.jsonObject(with: json) as? [String: Any] else { return nil }
    let windows = [("five_hour", "5h"), ("seven_day", "Week")].compactMap { key, label -> UsageWindow? in
        guard let w = dict[key] as? [String: Any], let used = (w["utilization"] as? NSNumber)?.doubleValue else { return nil }
        return window(label, used, (w["resets_at"] as? String).flatMap(parseISO8601), now: now)
    }
    return windows.isEmpty ? nil : windows
}

func parseISO8601(_ string: String) -> Date? {
    let f = ISO8601DateFormatter()
    f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    if let date = f.date(from: string) { return date }
    f.formatOptions = [.withInternetDateTime]
    return f.date(from: string)
}
