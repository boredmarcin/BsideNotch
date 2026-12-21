import Foundation

/// Agent activity as it happens: Claude Code through its hooks (each event appended to a local file),
/// Codex from its session logs (no setup). Reports whether any session waits for a decision and when a turn ends.
@MainActor final class AgentActivityMonitor {
    nonisolated static let eventsURL = URL.applicationSupportDirectory.appending(path: "BsideNotch/claude-events.jsonl")
    /// Hook command: appends four fields of the hook's JSON input as one line (never prompts, tool input or output),
    /// and only while the app runs - the file exists from launch to quit.
    nonisolated static let hookCommand = #"f="$HOME/Library/Application Support/BsideNotch/claude-events.jsonl"; [ -f "$f" ] && /usr/bin/jq -c '{hook_event_name,session_id,cwd,notification_type}' >> "$f" 2>/dev/null; true"#

    typealias Signal = (agent: String, signal: AgentSignal)
    static let agents = ["Claude Code", "Codex"]
    private let onChange: (_ waitingAgents: Set<String>, _ signal: Signal?, _ sessions: [String: String], _ working: Set<String>) -> Void
    private var lastSessions: [String: String] = [:]
    private var lastWorking: Set<String> = []
    private var lastWaiting: Set<String> = []
    private var tracker = ActivityTracker()
    private var timer: Timer?
    private var tick = 0
    private var claudeOffset: UInt64 = 0
    private var codexOffsets: [String: UInt64] = [:]
    private let started = Date()

    init(onChange: @escaping (Set<String>, Signal?, [String: String], Set<String>) -> Void) { self.onChange = onChange }

    func jumpTarget(agent: String) -> String? { tracker.jumpTarget(agent: agent) }

    func start() {
        // Events from before this launch say nothing about now.
        try? FileManager.default.removeItem(at: Self.eventsURL)
        FileManager.default.createFile(atPath: Self.eventsURL.path, contents: nil, attributes: [.posixPermissions: 0o600])
        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.poll() }
        }
    }

    private func poll() {
        var signal: Signal?
        for line in Self.newLines(Self.eventsURL, offset: &claudeOffset) {
            guard let e = claudeHookEvent(line: line) else { continue }
            if let s = tracker.apply(agent: "Claude Code", session: e.session, event: e.event, detail: e.detail, cwd: e.cwd) { signal = ("Claude Code", s) }
        }
        // shortcut: the events file is never trimmed while the app runs; it restarts empty on every launch.
        tick += 1
        if tick % 4 == 0 {   // Codex every 2 s
            for file in recentCodexLogs() {
                let key = file.path
                if codexOffsets[key] == nil {
                    // Sessions already running at launch: only what happens from now on.
                    let created = (try? file.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast
                    codexOffsets[key] = created < started ? Self.size(file) : 0
                }
                var offset = codexOffsets[key]!
                for line in Self.newLines(file, offset: &offset) {
                    if let cwd = codexCwd(line: line) { _ = tracker.apply(agent: "Codex", session: key, event: "context", cwd: cwd) }
                    guard let event = codexActivityEvent(line: line) else { continue }
                    if let s = tracker.apply(agent: "Codex", session: key, event: event) { signal = ("Codex", s) }
                }
                codexOffsets[key] = offset
            }
        }
        var sessions: [String: String] = [:]
        for agent in Self.agents { sessions[agent] = tracker.sessionText(agent: agent) }
        let working = tracker.workingAgents()
        let waiting = tracker.waitingAgents()
        var live: [String: [WidgetSnapshot.Session]] = [:]
        for agent in Self.agents { live[agent] = tracker.liveSessions(agent: agent).map { .init(project: $0.project, asks: $0.asks, working: $0.working) } }
        let widgetChanged = live != WidgetFeed.sessions
        WidgetFeed.sessions = live
        if signal != nil || waiting != lastWaiting || sessions != lastSessions || working != lastWorking || widgetChanged {
            lastSessions = sessions
            lastWorking = working
            lastWaiting = waiting
            onChange(waiting, signal, sessions, working)
        }
    }

    /// Today's and yesterday's Codex session logs written in the last 15 minutes.
    private func recentCodexLogs() -> [URL] {
        let home = ProcessInfo.processInfo.environment["CODEX_HOME"].map { URL(fileURLWithPath: $0) }
            ?? FileManager.default.homeDirectoryForCurrentUser.appending(path: ".codex")
        let now = Date()
        return [now, now.addingTimeInterval(-86400)].flatMap { day -> [URL] in
            let c = Calendar.current.dateComponents([.year, .month, .day], from: day)
            let dir = home.appending(path: String(format: "sessions/%04d/%02d/%02d", c.year!, c.month!, c.day!))
            let files = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
            return files.filter { url in
                url.pathExtension == "jsonl" &&
                    ((try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast) > now.addingTimeInterval(-900)
            }
        }
    }

    private static func size(_ url: URL) -> UInt64 {
        ((try? FileManager.default.attributesOfItem(atPath: url.path)[.size]) as? NSNumber)?.uint64Value ?? 0
    }

    /// Complete lines appended after `offset`; a half-written last line waits for the next poll.
    private static func newLines(_ url: URL, offset: inout UInt64) -> [Data] {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return [] }
        defer { try? handle.close() }
        let end = (try? handle.seekToEnd()) ?? 0
        if end < offset { offset = 0 }   // file was recreated
        guard end > offset, (try? handle.seek(toOffset: offset)) != nil, let data = try? handle.readToEnd(),
              let last = data.lastIndex(of: 10) else { return [] }
        offset += UInt64(last - data.startIndex + 1)
        return data[..<last].split(separator: 10).map { Data($0) }
    }
}

/// Adds or removes the BsideNotch hooks in Claude Code's user settings (~/.claude/settings.json).
enum ClaudeHooks {
    static var settingsURL: URL {
        let dir = ProcessInfo.processInfo.environment["CLAUDE_CONFIG_DIR"].map { URL(fileURLWithPath: $0) }
            ?? FileManager.default.homeDirectoryForCurrentUser.appending(path: ".claude")
        return dir.appending(path: "settings.json")
    }

    static var isInstalled: Bool {
        guard let settings = try? read() else { return false }
        return claudeSettings(settings, hookCommand: AgentActivityMonitor.hookCommand, install: true) as NSDictionary == settings as NSDictionary
    }

    /// Replaces hooks written by an earlier version (they logged the whole hook input) with the current command.
    static func upgrade() {
        guard let settings = try? read(), !isInstalled,
              claudeSettings(settings, hookCommand: AgentActivityMonitor.hookCommand, install: false) as NSDictionary != settings as NSDictionary else { return }
        try? set(installed: true)
    }

    /// Writes the settings back with the hooks added or removed; keeps a one-time backup of the original file.
    static func set(installed: Bool) throws {
        let settings = try read()
        let fm = FileManager.default
        let backup = settingsURL.appendingPathExtension("bsidenotch-backup")
        if fm.fileExists(atPath: settingsURL.path), !fm.fileExists(atPath: backup.path) {
            try fm.copyItem(at: settingsURL, to: backup)
        }
        let updated = claudeSettings(settings, hookCommand: AgentActivityMonitor.hookCommand, install: installed)
        try fm.createDirectory(at: settingsURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let data = try JSONSerialization.data(withJSONObject: updated, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        try data.write(to: settingsURL, options: .atomic)
    }

    /// Missing file = empty settings; a file that is not a JSON object is an error, so it is never overwritten.
    private static func read() throws -> [String: Any] {
        guard let data = try? Data(contentsOf: settingsURL) else { return [:] }
        guard let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw CocoaError(.fileReadCorruptFile)
        }
        return obj
    }
}
