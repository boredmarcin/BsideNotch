import Foundation

struct TokenCount: Codable, Equatable {
    var total = 0
    var output = 0
    var cost = 0.0   // US dollars at API list prices; 0 for models without a known price
}

/// API list prices in US dollars per million tokens: input, 5-minute cache write, cache read, output.
/// Claude: platform.claude.com pricing; GPT-6.x Sol: third-party price lists (OpenAI's own page not checked).
func tokenPrice(model: String) -> (input: Double, write: Double, read: Double, output: Double)? {
    let id = model.replacingOccurrences(of: "[1m]", with: "")   // the 1M window is the default, same price
    switch id {
    case "claude-fable-5-2", "claude-mythos-5-2": return (8, 10, 0.20, 40)
    case "claude-opus-5-5": return (4, 5, 0.20, 20)
    case "claude-opus-5", "claude-opus-4-8", "claude-opus-4-7", "claude-opus-4-6": return (5, 6.25, 0.50, 25)
    case "claude-sonnet-5-5": return (2, 2.5, 0.10, 10)
    case "claude-sonnet-5": return (2, 2.5, 0.20, 10)
    case "claude-haiku-5-5": return (0.10, 0.125, 0.01, 0.50)
    default:
        if id.hasPrefix("gpt-6.1-sol") || id.hasPrefix("gpt-6.2-sol") { return (2, 2.5, 0.10, 10) }
        return nil
    }
}

/// Claude Code transcript line with an assistant message's usage -> message id (lines repeat it), time, tokens.
/// Total = input + cache writes + cache reads + output.
func claudeTokens(line: Data) -> (id: String?, at: Date, tokens: TokenCount)? {
    guard let obj = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
          obj["type"] as? String == "assistant",
          let message = obj["message"] as? [String: Any], let u = message["usage"] as? [String: Any],
          let at = (obj["timestamp"] as? String).flatMap(parseISO8601) else { return nil }
    func n(_ key: String) -> Int { (u[key] as? NSNumber)?.intValue ?? 0 }
    let output = n("output_tokens"), input = n("input_tokens"), write = n("cache_creation_input_tokens"), read = n("cache_read_input_tokens")
    let total = input + write + read + output
    var cost = 0.0
    if let p = tokenPrice(model: message["model"] as? String ?? "") {
        // 1-hour cache writes cost 2x input instead of the 5-minute 1.25x.
        let hour = ((u["cache_creation"] as? [String: Any])?["ephemeral_1h_input_tokens"] as? NSNumber)?.intValue ?? 0
        let fresh: Double = Double(input) * p.input
        let writes: Double = Double(write - hour) * p.write + Double(hour) * p.input * 2
        let rest: Double = Double(read) * p.read + Double(output) * p.output
        cost = (fresh + writes + rest) / 1_000_000
    }
    return (message["id"] as? String, at, TokenCount(total: total, output: output, cost: cost))
}

/// Codex `token_count` event -> time and the session's cumulative totals (repeated events carry the same totals).
/// Codex input includes the cached part.
func codexTokens(line: Data, model: String = "") -> (at: Date, cumulative: TokenCount)? {
    guard let obj = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
          let at = (obj["timestamp"] as? String).flatMap(parseISO8601),
          let u = find("total_token_usage", in: obj) as? [String: Any],
          let total = (u["total_tokens"] as? NSNumber)?.intValue else { return nil }
    func n(_ key: String) -> Int { (u[key] as? NSNumber)?.intValue ?? 0 }
    let output = n("output_tokens"), cached = n("cached_input_tokens"), write = n("cache_write_input_tokens")
    let fresh = max(0, n("input_tokens") - cached - write)
    var cost = 0.0
    if let p = tokenPrice(model: model) {
        let inputs: Double = Double(fresh) * p.input + Double(write) * p.write
        let rest: Double = Double(cached) * p.read + Double(output) * p.output
        cost = (inputs + rest) / 1_000_000
    }
    return (at, TokenCount(total: total, output: output, cost: cost))
}

/// Model named in a Codex `turn_context` line.
func codexModel(line: Data) -> String? {
    guard let obj = try? JSONSerialization.jsonObject(with: line) as? [String: Any], obj["type"] as? String == "turn_context" else { return nil }
    return (obj["payload"] as? [String: Any])?["model"] as? String
}

/// Local calendar day, "yyyy-MM-dd".
func dayKey(_ date: Date, calendar: Calendar = .current) -> String {
    let c = calendar.dateComponents([.year, .month, .day], from: date)
    return String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
}
