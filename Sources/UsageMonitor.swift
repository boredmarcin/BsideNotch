import Foundation
import Security

/// Polls agent usage: Codex from its local session logs, Claude Code from its OAuth usage endpoint.
@MainActor final class UsageMonitor {
    private let onUpdate: (_ agent: String, _ windows: [UsageWindow]) -> Void
    private var timer: Timer?
    private var tick = 0
    private var claudeDenied = false

    init(onUpdate: @escaping (String, [UsageWindow]) -> Void) { self.onUpdate = onUpdate }

    func start() {
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
    }

    private func refresh() {
        let askClaude = !claudeDenied && tick % 5 == 0 // endpoint every 5 min, local logs every minute
        tick += 1
        Task {
            if let codex = await Self.readCodex() { onUpdate("Codex", codex) }
            guard askClaude else { return }
            switch await Self.fetchClaude() {
            case .usage(let windows): onUpdate("Claude Code", windows)
            case .denied: claudeDenied = true // never re-prompt for the keychain after a refusal
            case .unavailable: break // keep the last known value
            }
        }
    }

    nonisolated private static func readCodex() async -> [UsageWindow]? {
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

    private enum ClaudeResult { case usage([UsageWindow]), unavailable, denied }

    nonisolated private static func fetchClaude() async -> ClaudeResult {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "Claude Code-credentials",
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var out: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &out)
        if status == errSecUserCanceled || status == errSecAuthFailed { return .denied }
        guard status == errSecSuccess, let data = out as? Data,
              let creds = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let oauth = creds["claudeAiOauth"] as? [String: Any],
              let token = oauth["accessToken"] as? String else { return .unavailable }
        // An expired token is left for Claude Code to refresh: refreshing here would rotate it and log Claude Code out.
        if let expires = (oauth["expiresAt"] as? NSNumber)?.doubleValue, expires / 1000 < Date().timeIntervalSince1970 {
            return .unavailable
        }
        var request = URLRequest(url: URL(string: "https://api.anthropic.com/api/oauth/usage")!)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("oauth-2025-04-20", forHTTPHeaderField: "anthropic-beta")
        guard let (body, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let windows = claudeUsage(json: body, now: Date()) else { return .unavailable }
        return .usage(windows)
    }
}
