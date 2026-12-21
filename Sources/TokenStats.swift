import Foundation

/// Tokens from the agents' own logs (Claude Code transcripts, Codex sessions) for the last 30 days,
/// per session, day and model. Logs are large, so each file is read once and then only from where the last scan stopped.
enum TokenStats {
    static let days = 30

    private struct FileState: Codable {
        var offset: UInt64 = 0
        var days: [String: [String: TokenCount]] = [:]   // day -> model -> tokens
        var last: TokenCount?   // Codex: last cumulative totals of the session
        var model: String?      // Codex: model of the latest turn
        var project: String?
        var lastAt: Date?       // time of the last counted entry
        var ids: Set<String> = []   // Claude: messages counted from this file (ends of their ids)
    }

    private static let cacheURL = URL.applicationSupportDirectory.appending(path: "BsideNotch/token-cache-6.json")

    /// Newest logs first. While there is a lot to read, `progress` gets what is counted so far and the share of bytes read,
    /// about once a second, so the latest days show up long before the whole window is done.
    @concurrent nonisolated static func scan(progress: @Sendable ([TokenEntry], Double) async -> Void = { _, _ in }) async -> [TokenEntry] {
        var cache = (try? JSONDecoder().decode([String: FileState].self, from: Data(contentsOf: cacheURL))) ?? [:]
        let home = FileManager.default.homeDirectoryForCurrentUser
        let codexHome = ProcessInfo.processInfo.environment["CODEX_HOME"].map { URL(fileURLWithPath: $0) } ?? home.appending(path: ".codex")
        let sources: [(agent: String, root: URL, needle: String)] = [
            ("Claude Code", home.appending(path: ".claude/projects"), #""usage""#),
            ("Codex", codexHome.appending(path: "sessions"), #""token_count""#),
        ]
        let now = Date()
        let window = Set((0..<days).map { dayKey(now.addingTimeInterval(-Double($0) * 86400)) })
        var result: [TokenEntry] = []
        var seen: [String: FileState] = [:]
        // A resumed session starts with a copy of the earlier one's messages: each counts once across all files.
        var counted = cache.values.reduce(into: Set<String>()) { $0.formUnion($1.ids) }
        let since = now.addingTimeInterval(-Double(days) * 86400)
        let files = sources.flatMap { source in recentLogs(in: source.root, since: since).map { (source: source, log: $0) } }
            .sorted { $0.log.modified > $1.log.modified }
        let todo = files.reduce(UInt64(0)) { $0 + unread($1.log.size, cache[$1.log.url.path]) }
        var read: UInt64 = 0
        var reported = Date()
        for file in files {
            let path = file.log.url.path
            var state = cache[path] ?? FileState()
            read += unread(file.log.size, cache[path])
            self.read(file.log.url, from: &state, counted: &counted, needle: Data(file.source.needle.utf8), claude: file.source.agent == "Claude Code")
            seen[path] = state
            for (day, models) in state.days where window.contains(day) {
                for (model, count) in models {
                    result.append(TokenEntry(day: day, agent: file.source.agent, model: model, project: state.project ?? "Unknown",
                                             session: path, count: count))
                }
            }
            if Date().timeIntervalSince(reported) >= 1 {
                reported = Date()
                // Kept as it goes, so quitting in the middle of a long first scan loses nothing.
                try? JSONEncoder().encode(cache.merging(seen) { $1 }).write(to: cacheURL, options: .atomic)
                await progress(result, todo > 0 ? min(1, Double(read) / Double(todo)) : 1)
            }
        }
        cache = seen   // files that left the window are dropped
        try? JSONEncoder().encode(cache).write(to: cacheURL, options: .atomic)
        return result
    }

    /// Bytes of a log not read yet.
    nonisolated private static func unread(_ size: UInt64, _ state: FileState?) -> UInt64 {
        let offset = state?.offset ?? 0
        return size >= offset ? size - offset : size
    }

    nonisolated private static func recentLogs(in root: URL, since: Date) -> [(url: URL, modified: Date, size: UInt64)] {
        let keys: [URLResourceKey] = [.contentModificationDateKey, .isRegularFileKey, .fileSizeKey]
        guard let walk = FileManager.default.enumerator(at: root, includingPropertiesForKeys: keys) else { return [] }
        return walk.compactMap { $0 as? URL }.compactMap { url in
            guard url.pathExtension == "jsonl", let v = try? url.resourceValues(forKeys: Set(keys)),
                  v.isRegularFile == true, let modified = v.contentModificationDate, modified >= since else { return nil }
            return (url, modified, UInt64(v.fileSize ?? 0))
        }
    }

    /// Adds complete lines after `state.offset`; a half-written last line waits for the next scan.
    nonisolated private static let turnContext = Data(#""turn_context""#.utf8)
    nonisolated private static let cwd = Data(#""cwd""#.utf8)

    nonisolated private static func read(_ url: URL, from state: inout FileState, counted: inout Set<String>, needle: Data, claude: Bool) {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return }
        defer { try? handle.close() }
        let size = (try? handle.seekToEnd()) ?? 0
        if size < state.offset {   // file was rewritten
            counted.subtract(state.ids)
            state = FileState()
        }
        guard size > state.offset, (try? handle.seek(toOffset: state.offset)) != nil else { return }
        var pending = Data()
        while let chunk = try? handle.read(upToCount: 4 << 20), !chunk.isEmpty {
            pending.append(chunk)
            var start = pending.startIndex
            while let newline = pending[start...].firstIndex(of: 10) {
                let line = pending[start..<newline]
                start = newline + 1
                if state.project == nil, line.firstRange(of: cwd) != nil { state.project = logProject(line: Data(line)) }
                if !claude, line.firstRange(of: turnContext) != nil {
                    state.model = codexModel(line: Data(line)) ?? state.model
                    continue
                }
                guard line.firstRange(of: needle) != nil else { continue }
                if claude {
                    guard let entry = claudeTokens(line: Data(line)) else { continue }
                    if let id = entry.id.map({ String($0.suffix(12)) }) {
                        guard counted.insert(id).inserted else { continue }
                        state.ids.insert(id)
                    }
                    guard entry.tokens.total > 0 else { continue }
                    var tokens = entry.tokens
                    tokens.seconds = workGap(from: state.lastAt, to: entry.at)
                    state.lastAt = entry.at
                    state.days[dayKey(entry.at), default: [:]][entry.model.isEmpty ? "unknown" : entry.model, default: TokenCount()].add(tokens)
                } else {
                    guard let entry = codexTokens(line: Data(line), model: state.model ?? "") else { continue }
                    let previous = state.last ?? TokenCount()
                    let reset = entry.cumulative.total < previous.total
                    var add = reset ? entry.cumulative : TokenCount(total: entry.cumulative.total - previous.total,
                                                                     output: entry.cumulative.output - previous.output,
                                                                     cost: max(0, entry.cumulative.cost - previous.cost))
                    state.last = entry.cumulative
                    guard add.total > 0 else { continue }
                    add.seconds = workGap(from: state.lastAt, to: entry.at)
                    state.lastAt = entry.at
                    state.days[dayKey(entry.at), default: [:]][state.model ?? "unknown", default: TokenCount()].add(add)
                }
            }
            state.offset += UInt64(start - pending.startIndex)
            pending = Data(pending[start...])
        }
    }
}
