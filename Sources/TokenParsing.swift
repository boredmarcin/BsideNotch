import Foundation

struct TokenCount: Codable, Equatable {
    var total = 0
    var output = 0
}

/// Claude Code transcript line with an assistant message's usage -> message id (lines repeat it), time, tokens.
/// Total = input + cache writes + cache reads + output.
func claudeTokens(line: Data) -> (id: String?, at: Date, tokens: TokenCount)? {
    guard let obj = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
          obj["type"] as? String == "assistant",
          let message = obj["message"] as? [String: Any], let u = message["usage"] as? [String: Any],
          let at = (obj["timestamp"] as? String).flatMap(parseISO8601) else { return nil }
    func n(_ key: String) -> Int { (u[key] as? NSNumber)?.intValue ?? 0 }
    let output = n("output_tokens")
    let total = n("input_tokens") + n("cache_creation_input_tokens") + n("cache_read_input_tokens") + output
    return (message["id"] as? String, at, TokenCount(total: total, output: output))
}

/// Codex `token_count` event -> time and the session's cumulative totals (repeated events carry the same totals).
func codexTokens(line: Data) -> (at: Date, cumulative: TokenCount)? {
    guard let obj = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
          let at = (obj["timestamp"] as? String).flatMap(parseISO8601),
          let u = find("total_token_usage", in: obj) as? [String: Any],
          let total = (u["total_tokens"] as? NSNumber)?.intValue else { return nil }
    return (at, TokenCount(total: total, output: (u["output_tokens"] as? NSNumber)?.intValue ?? 0))
}

/// Local calendar day, "yyyy-MM-dd".
func dayKey(_ date: Date, calendar: Calendar = .current) -> String {
    let c = calendar.dateComponents([.year, .month, .day], from: date)
    return String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
}
