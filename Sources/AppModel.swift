import Foundation
import Observation

struct UsageSample: Codable, Equatable {
    var at: Date
    var agent: String
    var window: String
    var percent: Double
}

/// Latest data for the menu bar and the settings window, plus the locally kept usage history.
@MainActor @Observable final class AppModel {
    static let shared = AppModel()

    var usage: [String: [UsageWindow]] = [:]
    var updatedAt: [String: Date] = [:]
    var batteries: [DeviceBattery] = []      // before hiding, so settings can list every device
    var history: [UsageSample] = []
    var tokens: [TokenEntry]?                // nil until the first scan finishes
    var scanningTokens = false
    var tokenProgress: Double?               // share of the logs read while the first long scan runs
    var agentSessions: [String: String] = [:]      // agent -> "2 sessions: a, b"
    var agentStatus: [String: AgentStatus] = [:]
    var update: (version: String, page: URL)?   // newer release on GitHub, nil when up to date

    private let historyURL: URL = {
        let dir = URL.applicationSupportDirectory.appending(path: "BsideNotch")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appending(path: "usage-history.json")
    }()

    private init() {
        history = (try? JSONDecoder().decode([UsageSample].self, from: Data(contentsOf: historyURL))) ?? []
    }

    /// Stores a sample when a window changes, and at least every 10 min while it stays flat; keeps 31 days.
    func record(_ agent: String, _ windows: [UsageWindow], now: Date = Date()) {
        usage[agent] = windows
        updatedAt[agent] = now
        for w in windows {
            let last = history.last { $0.agent == agent && $0.window == w.label }
            if let last, last.percent == w.percent, now.timeIntervalSince(last.at) < 600 { continue }
            history.append(UsageSample(at: now, agent: agent, window: w.label, percent: w.percent))
        }
        history.removeAll { now.timeIntervalSince($0.at) > 31 * 86400 }
        try? JSONEncoder().encode(history).write(to: historyURL, options: .atomic)
    }

    func refreshTokens() async {
        guard !scanningTokens else { return }
        scanningTokens = true
        // Partial results only on the first scan: a later one must not swap complete figures for half of them.
        let first = tokens == nil
        tokens = await TokenStats.scan { partial, share in
            guard first else { return }
            await MainActor.run {
                AppModel.shared.tokens = partial
                AppModel.shared.tokenProgress = share
            }
        }
        tokenProgress = nil
        scanningTokens = false
    }
}
