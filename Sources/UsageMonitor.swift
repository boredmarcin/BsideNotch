import Foundation

/// Claude Code CLI in its usual install locations.
/// shortcut: fixed install locations only (GUI apps have no shell PATH); add a setting if users report misses.
nonisolated func claudeCLIPath() -> String? {
    let home = FileManager.default.homeDirectoryForCurrentUser.path
    let candidates = ["\(home)/.local/bin/claude", "\(home)/.claude/local/claude", "/opt/homebrew/bin/claude", "/usr/local/bin/claude"]
    return candidates.first(where: FileManager.default.isExecutableFile)
}

/// Polls agent usage: Codex from its local session logs, Claude Code through its own CLI.
@MainActor final class UsageMonitor {
    private let onUpdate: (_ agent: String, _ windows: [UsageWindow]) -> Void
    private var timer: Timer?
    private var tick = 0

    init(onUpdate: @escaping (String, [UsageWindow]) -> Void) { self.onUpdate = onUpdate }

    func start() {
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
    }

    private func refresh() {
        let askClaude = tick % 5 == 0 // Claude CLI every 5 min, local logs every minute
        tick += 1
        let hidden = Prefs.list(Prefs.hiddenAgents)
        Task {
            if !hidden.contains("Codex"), let codex = await Self.readCodex() { onUpdate("Codex", codex) }
            guard askClaude, !hidden.contains("Claude Code") else { return }
            if let claude = await Self.fetchClaude() { onUpdate("Claude Code", claude) } // nil keeps the last value
        }
    }

    @concurrent nonisolated private static func readCodex() async -> [UsageWindow]? {
        let home = ProcessInfo.processInfo.environment["CODEX_HOME"].map { URL(fileURLWithPath: $0) }
            ?? FileManager.default.homeDirectoryForCurrentUser.appending(path: ".codex")
        guard let file = newestSessionLog(in: home.appending(path: "sessions")),
              let handle = try? FileHandle(forReadingFrom: file) else { return nil }
        defer { try? handle.close() }
        let size = (try? handle.seekToEnd()) ?? 0
        try? handle.seek(toOffset: size > 512_000 ? size - 512_000 : 0)
        guard let data = try? handle.readToEnd() else { return nil }
        return codexUsage(jsonl: String(decoding: data, as: UTF8.self), now: Date())
    }

    /// sessions/YYYY/MM/DD/rollout-*.jsonl; a session started yesterday may still be the one being written.
    nonisolated private static func newestSessionLog(in root: URL) -> URL? {
        let fm = FileManager.default
        func newest(_ dir: URL) -> [URL] {
            ((try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? [])
                .filter { !$0.lastPathComponent.hasPrefix(".") }
                .sorted { $0.lastPathComponent > $1.lastPathComponent }
        }
        var days: [URL] = []
        outer: for year in newest(root) {
            for month in newest(year) {
                for day in newest(month) {
                    days.append(day)
                    if days.count == 2 { break outer }
                }
            }
        }
        let logs = days.flatMap(newest).filter { $0.pathExtension == "jsonl" }
        func modified(_ url: URL) -> Date {
            (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
        }
        return logs.max { modified($0) < modified($1) }
    }

    /// Asks Claude Code itself (the data behind `/usage`) over its stream-json control protocol.
    /// No prompt is sent, no tools, MCP servers or hooks run; sign-in and token refresh stay with Claude Code.
    @concurrent nonisolated private static func fetchClaude() async -> [UsageWindow]? {
        guard let path = claudeCLIPath() else { return nil }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = ["--print", "--input-format", "stream-json", "--output-format", "stream-json", "--verbose",
                             "--no-session-persistence", "--tools", "", "--strict-mcp-config", "--mcp-config", #"{"mcpServers":{}}"#,
                             "--setting-sources", "", "--settings", #"{"disableAllHooks":true}"#]
        // API keys would switch Claude Code to API billing, which has no plan limits to report.
        var env = ProcessInfo.processInfo.environment.filter { !$0.key.hasPrefix("ANTHROPIC_") }
        env["DISABLE_AUTOUPDATER"] = "1"
        process.environment = env
        process.currentDirectoryURL = FileManager.default.temporaryDirectory
        let input = Pipe(), output = Pipe()
        process.standardInput = input
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return nil }

        let requests = """
        {"type":"control_request","request_id":"initialize","request":{"subtype":"initialize"}}
        {"type":"control_request","request_id":"usage","request":{"subtype":"get_usage","skip_behaviors":true}}

        """
        try? input.fileHandleForWriting.write(contentsOf: Data(requests.utf8))
        try? input.fileHandleForWriting.close()

        let deadline = DispatchWorkItem { if process.isRunning { process.terminate() } }
        DispatchQueue.global().asyncAfter(deadline: .now() + 30, execute: deadline)
        // shortcut: a child of claude that keeps stdout open after it is killed would block this read; not seen so far.
        let data = output.fileHandleForReading.readDataToEndOfFile()
        deadline.cancel()
        return claudeUsage(cliOutput: data, now: Date())
    }
}
