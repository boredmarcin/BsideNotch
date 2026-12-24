import Foundation

struct UsageWindow: Equatable {
    var label: String
    var percent: Double
    var resetsAt: Date?
    var model = false   // weekly limit of one model (label = its name), next to the overall ones
}

/// Share of a limit's window that has already passed (0...1), from its reset time; nil when the length or the reset is unknown.
func windowElapsed(_ window: UsageWindow, now: Date = Date()) -> Double? {
    let length: TimeInterval? = window.label == "5h" ? 5 * 3600 : window.label == "Week" || window.model ? 7 * 86400 : nil
    guard let length, let left = window.resetsAt?.timeIntervalSince(now), left > 0, left <= length else { return nil }
    return 1 - left / length
}

/// An agent is about to hit a limit when any of its windows is at or above its threshold
/// (the weekly one has its own, every shorter window uses the 5-hour one).
func nearLimit(_ windows: [UsageWindow], limit5h: Double = 90, limitWeek: Double = 90) -> Bool {
    windows.contains { $0.percent >= ($0.label == "Week" || $0.model ? limitWeek : limit5h) }
}

/// A limit window started over: the same window dropped by at least 10 points (a 3% window resetting is no news).
func limitRenewed(old: [UsageWindow], new: [UsageWindow]) -> Bool {
    new.contains { w in old.contains { $0.label == w.label && $0.percent - w.percent >= 10 } }
}

/// Puts the window the ring should show first: a label ("5h", "Week") or "max" for the fuller one.
func ringOrder(_ windows: [UsageWindow], mode: String) -> [UsageWindow] {
    let pick = mode == "max" ? windows.indices.max { windows[$0].percent < windows[$1].percent }
                             : windows.firstIndex { $0.label == mode }
    guard let pick else { return windows }
    var rest = windows
    let first = rest.remove(at: pick)
    return [first] + rest
}

/// When a window reaches 100% at its recent pace (samples within `lookback` since the last reset),
/// or nil when it is not rising or would reset first.
func limitForecast(_ samples: [(at: Date, percent: Double)], resetsAt: Date?, lookback: TimeInterval, now: Date) -> Date? {
    var current = samples.sorted { $0.at < $1.at }
    if let drop = current.indices.last(where: { $0 > 0 && current[$0].percent < current[$0 - 1].percent }) {
        current = Array(current[drop...])
    }
    let recent = current.filter { now.timeIntervalSince($0.at) <= lookback }
    guard let first = recent.first, let last = recent.last, last.percent > first.percent,
          last.at.timeIntervalSince(first.at) >= 600 else { return nil }
    let rate = (last.percent - first.percent) / last.at.timeIntervalSince(first.at)
    let eta = last.at.addingTimeInterval((100 - last.percent) / rate)
    if let resetsAt, eta >= resetsAt { return nil }
    return eta
}

/// Whether the desktop widget may show figures written at `written`, read at `read`, in an entry that appears at `shown`.
/// The running app writes every 5 min, so a file 15 min old when read means it is gone. An entry shown without a new read
/// gets 90 min: the widget reads again every hour, and WidgetKit may be late with it.
func widgetDataFresh(written: Date, read: Date, shown: Date) -> Bool {
    abs(read.timeIntervalSince(written)) < 15 * 60 && shown.timeIntervalSince(written) < 90 * 60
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

func find(_ key: String, in obj: Any) -> Any? {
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

/// Claude usage limits: {"five_hour": {"utilization": 34.0, "resets_at": "<ISO 8601>"}, "seven_day": {...}},
/// plus per-model weekly limits from `limits` entries of kind `weekly_scoped` (scope.model.display_name).
func claudeUsage(json: Data, now: Date) -> [UsageWindow]? {
    guard let dict = try? JSONSerialization.jsonObject(with: json) as? [String: Any] else { return nil }
    let windows = [("five_hour", "5h"), ("seven_day", "Week")].compactMap { key, label -> UsageWindow? in
        guard let w = dict[key] as? [String: Any], let used = (w["utilization"] as? NSNumber)?.doubleValue else { return nil }
        return window(label, used, (w["resets_at"] as? String).flatMap(parseISO8601), now: now)
    }
    let scoped = (dict["limits"] as? [[String: Any]] ?? []).compactMap { limit -> UsageWindow? in
        guard limit["kind"] as? String == "weekly_scoped",
              let name = ((limit["scope"] as? [String: Any])?["model"] as? [String: Any])?["display_name"] as? String, !name.isEmpty,
              let used = ((limit["percent_precise"] ?? limit["percent"]) as? NSNumber)?.doubleValue else { return nil }
        var scopedWindow = window(name, used, (limit["resets_at"] as? String).flatMap(parseISO8601), now: now)
        scopedWindow.model = true
        return scopedWindow
    }
    return windows.isEmpty ? nil : windows + scoped
}

func parseISO8601(_ string: String) -> Date? {
    let f = ISO8601DateFormatter()
    f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    if let date = f.date(from: string) { return date }
    f.formatOptions = [.withInternetDateTime]
    return f.date(from: string)
}
