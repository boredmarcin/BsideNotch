import Foundation

enum AgentSignal: Equatable { case done, failed }

/// Which agent sessions wait for a decision; events come from Claude Code hooks and Codex session logs.
struct ActivityTracker {
    private(set) var waiting: Set<String> = []   // "agent#session"
    private(set) var working: Set<String> = []   // sessions in the middle of a turn
    private(set) var sessions: [String: (project: String, seen: Date, cwd: String?)] = [:]   // "agent#session"
    static let idle: TimeInterval = 30 * 60   // a session with no events for this long no longer counts

    /// Agents with an open question; one left without any event for `idle` no longer counts (its terminal was closed).
    func waitingAgents(now: Date = Date()) -> Set<String> {
        Set(waiting.filter { key in sessions[key].map { now.timeIntervalSince($0.seen) < Self.idle } ?? false }
            .compactMap { $0.split(separator: "#").first.map(String.init) })
    }

    /// Applies one event; returns a signal when a turn ended.
    mutating func apply(agent: String, session: String, event: String, detail: String? = nil, cwd: String? = nil, now: Date = Date()) -> AgentSignal? {
        let key = "\(agent)#\(session)"
        if event == "SessionEnd" {
            sessions[key] = nil
        } else {
            let project = cwd.map { URL(fileURLWithPath: $0).lastPathComponent } ?? sessions[key]?.project ?? "?"
            sessions[key] = (project, now, cwd ?? sessions[key]?.cwd)
        }
        switch event {
        case "PermissionRequest":
            waiting.insert(key)
            working.remove(key)
        case "Notification" where detail == "permission_prompt" || detail == "elicitation_dialog":
            waiting.insert(key)
            working.remove(key)
        case "UserPromptSubmit", "PreToolUse", "PostToolUse", "PostToolUseFailure", "PermissionDenied", "task_started":
            waiting.remove(key)
            working.insert(key)
        case "SessionEnd":
            waiting.remove(key)
            working.remove(key)
        case "Stop", "task_complete":
            waiting.remove(key)
            working.remove(key)
            return .done
        case "StopFailure", "turn_aborted":
            waiting.remove(key)
            working.remove(key)
            return .failed
        default:
            break
        }
        return nil
    }
}

extension ActivityTracker {
    /// Agents with a turn under way; a session silent for 10 minutes no longer counts (it was closed without an end event).
    func workingAgents(now: Date = Date()) -> Set<String> {
        Set(working.filter { key in sessions[key].map { now.timeIntervalSince($0.seen) < 600 } ?? false }
            .compactMap { $0.split(separator: "#").first.map(String.init) })
    }

    /// Folder of the session to bring to the front: one that waits for a decision first, else the most recent live one.
    func jumpTarget(agent: String, now: Date = Date()) -> String? {
        let live = sessions.filter { $0.key.hasPrefix("\(agent)#") && $0.value.cwd != nil && now.timeIntervalSince($0.value.seen) < Self.idle }
        let asking = live.filter { waiting.contains($0.key) }
        return (asking.isEmpty ? live : asking).max { $0.value.seen < $1.value.seen }?.value.cwd
    }

    /// Live sessions of one agent by project name: whether each waits for a decision and whether a turn is under way.
    func liveSessions(agent: String, now: Date = Date()) -> [(project: String, asks: Bool, working: Bool)] {
        sessions.filter { $0.key.hasPrefix("\(agent)#") && now.timeIntervalSince($0.value.seen) < Self.idle }
            .sorted { $0.value.project < $1.value.project }
            .map { ($0.value.project, waiting.contains($0.key), working.contains($0.key)) }
    }

    /// Live sessions of one agent as bubble text, e.g. "2 sessions: bsidenotch, vault (asks)"; nil when there are none.
    func sessionText(agent: String, now: Date = Date()) -> String? {
        let live = liveSessions(agent: agent, now: now).map { $0.project + ($0.asks ? String(localized: " (asks)") : "") }
        guard !live.isEmpty else { return nil }
        return (live.count == 1 ? String(localized: "Session: ") : String(localized: "\(live.count) sessions: ")) + live.joined(separator: ", ")
    }
}

/// One line appended by a Claude Code hook: the hook's JSON input.
func claudeHookEvent(line: Data) -> (event: String, session: String, detail: String?, cwd: String?)? {
    guard let obj = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
          let event = obj["hook_event_name"] as? String else { return nil }
    return (event, obj["session_id"] as? String ?? "", obj["notification_type"] as? String, obj["cwd"] as? String)
}

/// Working folder from a Codex session log's session_meta / turn_context line.
func codexCwd(line: Data) -> String? {
    guard let obj = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
          ["session_meta", "turn_context"].contains(obj["type"] as? String) else { return nil }
    return (obj["payload"] as? [String: Any])?["cwd"] as? String
}

/// Codex session log line with a turn start / end; other lines are nil.
func codexActivityEvent(line: Data) -> String? {
    guard let obj = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
          obj["type"] as? String == "event_msg",
          let type = (obj["payload"] as? [String: Any])?["type"] as? String,
          ["task_started", "task_complete", "turn_aborted"].contains(type) else { return nil }
    return type
}

/// Claude Code settings with the BsideNotch hooks added (each event once) or, with `install: false`, removed.
/// Hooks of other tools are left as they are; ours are known by the events file they write to, whatever the version.
func claudeSettings(_ settings: [String: Any], hookCommand: String, install: Bool) -> [String: Any] {
    let events: [(String, String?)] = [
        ("UserPromptSubmit", nil), ("PreToolUse", nil), ("PostToolUse", nil), ("PostToolUseFailure", nil),
        ("PermissionRequest", nil), ("PermissionDenied", nil), ("Notification", "permission_prompt|elicitation_dialog"),
        ("Stop", nil), ("StopFailure", nil), ("SessionEnd", nil),
    ]
    var settings = settings
    var hooks = settings["hooks"] as? [String: Any] ?? [:]
    func isOurs(_ group: Any) -> Bool {
        ((group as? [String: Any])?["hooks"] as? [[String: Any]])?.contains { ($0["command"] as? String)?.contains("BsideNotch/claude-events.jsonl") == true } ?? false
    }
    for (event, matcher) in events {
        var groups = (hooks[event] as? [Any] ?? []).filter { !isOurs($0) }
        if install {
            var group: [String: Any] = ["hooks": [["type": "command", "command": hookCommand, "timeout": 5]]]
            if let matcher { group["matcher"] = matcher }
            groups.append(group)
        }
        hooks[event] = groups.isEmpty ? nil : groups
    }
    settings["hooks"] = hooks.isEmpty ? nil : hooks
    return settings
}
