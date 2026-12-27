import AppKit
import WidgetKit

/// Writes the agent figures for the desktop widget when they change and asks WidgetKit to redraw it,
/// at most every 30 s (the system limits how often a widget reloads). Unchanged figures are written again every 5 min
/// without a redraw: the age of the file tells the widget whether the app still runs.
@MainActor enum WidgetFeed {
    static let kind = "agents"
    static var sessions: [String: [WidgetSnapshot.Session]] = [:]
    private static var last: WidgetSnapshot?
    private static var lastWrite = Date.distantPast
    private static var lastReload = Date.distantPast
    private static var pending = false

    static func publish(now: Date = Date()) {
        let model = AppModel.shared
        let today = dayKey(now)
        let week = Set((0..<7).compactMap { Calendar.current.date(byAdding: .day, value: -$0, to: now).map { dayKey($0) } })
        let order: [AgentStatus] = [.waiting, .done, .failed, .renewed]
        let hidden = Prefs.list(Prefs.hiddenAgents)
        let agents = AgentActivityMonitor.agents.filter { !hidden.contains($0) }.map { name in
            let entries = model.tokens?.filter { $0.agent == name }
            func cost(_ days: Set<String>) -> Double? { entries?.filter { days.contains($0.day) }.reduce(0) { $0 + $1.count.cost } }
            let windows = (model.usage[name] ?? []).filter { !$0.model }.map {
                WidgetSnapshot.Window(label: $0.label, percent: $0.percent, resetsAt: $0.resetsAt,
                                      near: nearLimit([$0], limit5h: Prefs.double(Prefs.limit5h), limitWeek: Prefs.double(Prefs.limitWeek)))
            }
            return WidgetSnapshot.Agent(name: name, windows: windows, status: model.agentStatus[name].flatMap { order.firstIndex(of: $0) },
                                        sessions: sessions[name] ?? [], costToday: cost([today]), costWeek: cost(week))
        }
        let snapshot = WidgetSnapshot(agents: agents, colors: (0..<4).map { StatusColors.pick($0).hex })
        let changed = snapshot != last
        guard changed || abs(now.timeIntervalSince(lastWrite)) >= 300 else { return }
        let url = WidgetSnapshot.url
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard (try? JSONEncoder().encode(snapshot).write(to: url, options: .atomic)) != nil else { return }
        // After a longer break (the Mac slept) the widget may have taken the old file for a closed app.
        let wasStale = !widgetDataFresh(written: lastWrite, read: now, shown: now)
        let agentsChanged = last.map { $0.agents.map(\.name) != agents.map(\.name) } ?? false
        last = snapshot
        lastWrite = now
        if changed || wasStale { reload(atOnce: agentsChanged) }
    }

    /// A widget process still running from a copy of the app that was since replaced fails every reload
    /// (WidgetKit bundleStubNotSupported) and WidgetKit waits an hour to retry; ending it at launch lets the next reload start a fresh one.
    static func endOldWidgetProcess() {
        let pkill = Process()
        pkill.executableURL = URL(fileURLWithPath: "/usr/bin/pkill")
        pkill.arguments = ["-x", "BsideNotchWidget"]
        try? pkill.run()
    }

    static func start() {
        startCostRefresh()
        Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { _ in MainActor.assumeIsolated { publish() } }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { publish() }
        }
    }

    /// Cost needs the token scan, which otherwise runs only while the menu bar window or Statistics are open:
    /// with a widget on the desktop it runs at launch and every 15 min.
    private static func startCostRefresh() {
        Task { await refreshCost() }
        Timer.scheduledTimer(withTimeInterval: 900, repeats: true) { _ in Task { await refreshCost() } }
    }

    private static func refreshCost() async {
        guard (try? await WidgetCenter.shared.currentConfigurations())?.isEmpty == false else { return }
        await AppModel.shared.refreshTokens()
    }

    /// At quit: without the file the widget asks to open the app instead of showing old figures.
    static func clear() {
        try? FileManager.default.removeItem(at: WidgetSnapshot.url)
        WidgetCenter.shared.reloadTimelines(ofKind: kind)
    }

    /// `atOnce` skips the 30 s limit: an agent turned on or off in the settings.
    private static func reload(atOnce: Bool = false) {
        if atOnce {
            lastReload = Date()
            WidgetCenter.shared.reloadTimelines(ofKind: kind)
            return
        }
        guard !pending else { return }
        pending = true
        let wait = max(0, 30 - Date().timeIntervalSince(lastReload))
        DispatchQueue.main.asyncAfter(deadline: .now() + wait) {
            MainActor.assumeIsolated {
                pending = false
                lastReload = Date()
                WidgetCenter.shared.reloadTimelines(ofKind: kind)
            }
        }
    }
}
