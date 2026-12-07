import Foundation

struct TokenSummary: Equatable {
    var today = TokenCount()
    var week = TokenCount()
    var sessionsToday = 0
    var sessionsWeek = 0
}

/// Token totals from the agents' own logs (Claude Code transcripts, Codex sessions) for the last 7 days.
/// Logs are large, so each file is read once and then only from where the last scan stopped.
enum TokenStats {
    private struct FileState: Codable {
        var offset: UInt64 = 0
        var days: [String: TokenCount] = [:]
        var last: TokenCount?   // Codex: last cumulative totals of the session
        var model: String?      // Codex: model of the latest turn
    }

    private static let cacheURL = URL.applicationSupportDirectory.appending(path: "BsideNotch/token-cache-2.json")

    @concurrent nonisolated static func scan() async -> [String: TokenSummary] {
        var cache = (try? JSONDecoder().decode([String: FileState].self, from: Data(contentsOf: cacheURL))) ?? [:]
        let home = FileManager.default.homeDirectoryForCurrentUser
        let codexHome = ProcessInfo.processInfo.environment["CODEX_HOME"].map { URL(fileURLWithPath: $0) } ?? home.appending(path: ".codex")
        let sources: [(agent: String, root: URL, needle: String)] = [
            ("Claude Code", home.appending(path: ".claude/projects"), #""usage""#),
            ("Codex", codexHome.appending(path: "sessions"), #""token_count""#),
        ]
        let now = Date()
        let week = (0..<7).map { dayKey(now.addingTimeInterval(-Double($0) * 86400)) }
        var result: [String: TokenSummary] = [:]
        var seen: [String: FileState] = [:]
        for source in sources {
            var summary = TokenSummary()
            for file in recentLogs(in: source.root, since: now.addingTimeInterval(-7 * 86400)) {
                var state = cache[file.path] ?? FileState()
                read(file, from: &state, needle: Data(source.needle.utf8), claude: source.agent == "Claude Code")
                seen[file.path] = state
                for (day, count) in state.days where week.contains(day) {
                    summary.week.add(count)
                    if day == week[0] { summary.today.add(count) }
                }
                if state.days[week[0]] != nil { summary.sessionsToday += 1 }
                if state.days.keys.contains(where: week.contains) { summary.sessionsWeek += 1 }
            }
            result[source.agent] = summary
        }
        cache = seen   // files that left the 7-day window are dropped
        try? JSONEncoder().encode(cache).write(to: cacheURL, options: .atomic)
        return result
    }

    nonisolated private static func recentLogs(in root: URL, since: Date) -> [URL] {
        let keys: [URLResourceKey] = [.contentModificationDateKey, .isRegularFileKey]
        guard let walk = FileManager.default.enumerator(at: root, includingPropertiesForKeys: keys) else { return [] }
        return walk.compactMap { $0 as? URL }.filter { url in
            guard url.pathExtension == "jsonl", let v = try? url.resourceValues(forKeys: Set(keys)) else { return false }
            return v.isRegularFile == true && (v.contentModificationDate ?? .distantPast) >= since
        }
    }

    /// Adds complete lines after `state.offset`; a half-written last line waits for the next scan.
    nonisolated private static let turnContext = Data(#""turn_context""#.utf8)

    nonisolated private static func read(_ url: URL, from state: inout FileState, needle: Data, claude: Bool) {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return }
        defer { try? handle.close() }
        let size = (try? handle.seekToEnd()) ?? 0
        if size < state.offset { state = FileState() }   // file was rewritten
        guard size > state.offset, (try? handle.seek(toOffset: state.offset)) != nil else { return }
        // shortcut: duplicate message ids are only skipped within one scan; a repeat split across scans counts twice.
        var ids = Set<String>()
        var pending = Data()
        while let chunk = try? handle.read(upToCount: 4 << 20), !chunk.isEmpty {
            pending.append(chunk)
            var start = pending.startIndex
            while let newline = pending[start...].firstIndex(of: 10) {
                let line = pending[start..<newline]
                start = newline + 1
                if !claude, line.firstRange(of: turnContext) != nil {
                    state.model = codexModel(line: Data(line)) ?? state.model
                    continue
                }
                guard line.firstRange(of: needle) != nil else { continue }
                if claude {
                    guard let entry = claudeTokens(line: Data(line)) else { continue }
                    if let id = entry.id, !ids.insert(id).inserted { continue }
                    state.days[dayKey(entry.at), default: TokenCount()].add(entry.tokens)
                } else {
                    guard let entry = codexTokens(line: Data(line), model: state.model ?? "") else { continue }
                    let previous = state.last ?? TokenCount()
                    let reset = entry.cumulative.total < previous.total
                    let add = reset ? entry.cumulative : TokenCount(total: entry.cumulative.total - previous.total,
                                                                     output: entry.cumulative.output - previous.output,
                                                                     cost: max(0, entry.cumulative.cost - previous.cost))
                    state.last = entry.cumulative
                    guard add.total > 0 else { continue }
                    state.days[dayKey(entry.at), default: TokenCount()].add(add)
                }
            }
            state.offset += UInt64(start - pending.startIndex)
            pending = Data(pending[start...])
        }
    }
}

extension TokenCount {
    mutating func add(_ other: TokenCount) {
        total += other.total
        output += other.output
        cost += other.cost
    }
}
