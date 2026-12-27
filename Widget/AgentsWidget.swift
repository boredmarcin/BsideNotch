import AppIntents
import SwiftUI
import WidgetKit

// MARK: - Settings shown under "Edit Widget"

enum AgentChoice: String, AppEnum {
    case both, claude, codex
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Agent"
    static let caseDisplayRepresentations: [AgentChoice: DisplayRepresentation] = [.both: "Both", .claude: "Claude Code", .codex: "Codex"]
    var names: [String] {
        switch self { case .both: ["Claude Code", "Codex"]; case .claude: ["Claude Code"]; case .codex: ["Codex"] }
    }
}

enum LimitChoice: String, AppEnum {
    case fiveHours, week
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Limit"
    static let caseDisplayRepresentations: [LimitChoice: DisplayRepresentation] = [.fiveHours: "5h", .week: "Week"]
    var label: String { self == .week ? "Week" : "5h" }
}

enum CostChoice: String, AppEnum {
    case today, week, off
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Cost"
    static let caseDisplayRepresentations: [CostChoice: DisplayRepresentation] = [.today: "Today", .week: "Week", .off: "Off"]
}

struct AgentsIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Agents"
    static let description = IntentDescription("Usage limits, sessions and cost of your AI agents.")
    @Parameter(title: "Agent", default: .both) var agent: AgentChoice
    @Parameter(title: "Limit", default: .fiveHours) var limit: LimitChoice
    @Parameter(title: "Show sessions", default: true) var sessions: Bool
    @Parameter(title: "Cost", default: .today) var cost: CostChoice
}

// MARK: - Timeline

struct AgentsEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot?   // nil while BsideNotch is not running or its figures are too old
    let config: AgentsIntent
}

struct AgentsProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> AgentsEntry { AgentsEntry(date: .now, snapshot: .sample, config: AgentsIntent()) }

    func snapshot(for configuration: AgentsIntent, in context: Context) async -> AgentsEntry {
        AgentsEntry(date: .now, snapshot: context.isPreview ? .sample : load()?.snapshot ?? .sample, config: configuration)
    }

    /// The app reloads the widget when its figures change; entries every 5 min keep the reset countdowns moving in between.
    /// The widget reads the file again after an hour; the entries past that hour run out by themselves if WidgetKit does not get to it.
    func timeline(for configuration: AgentsIntent, in context: Context) async -> Timeline<AgentsEntry> {
        let data = load()
        let now = Date()
        let entries = (0...18).map { index in
            let date = now.addingTimeInterval(Double(index) * 300)
            let fresh = data.map { widgetDataFresh(written: $0.written, read: now, shown: date) } ?? false
            return AgentsEntry(date: date, snapshot: fresh ? data?.snapshot : nil, config: configuration)
        }
        return Timeline(entries: entries, policy: .after(now.addingTimeInterval(3600)))
    }

    private func load() -> (snapshot: WidgetSnapshot, written: Date)? {
        let url = WidgetSnapshot.url
        guard let written = try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate,
              let snapshot = try? JSONDecoder().decode(WidgetSnapshot.self, from: Data(contentsOf: url)) else { return nil }
        return (snapshot, written)
    }
}

@main
struct AgentsWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "agents", intent: AgentsIntent.self, provider: AgentsProvider()) { entry in
            AgentsView(entry: entry).containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("Agents")
        .description("Usage limits, sessions and cost of your AI agents.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

// MARK: - Views

struct AgentsView: View {
    let entry: AgentsEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        let agents = entry.config.agent.names.compactMap { name in entry.snapshot?.agents.first { $0.name == name } }
        if let snapshot = entry.snapshot, !agents.isEmpty {   // empty: the agents picked for this widget are hidden in the settings
            switch family {
            case .systemSmall: small(agents, snapshot)
            case .systemMedium: medium(agents, snapshot)
            default: large(agents, snapshot)
            }
        } else {
            Text(entry.snapshot == nil ? "Open BsideNotch to see your agents." : "This agent is hidden in BsideNotch settings.")
                .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
    }

    private func small(_ agents: [WidgetSnapshot.Agent], _ s: WidgetSnapshot) -> some View {
        Group {
            if agents.count == 1, let agent = agents.first {
                VStack(spacing: 6) {
                    AgentTitle(agent: agent, colors: s.colors).frame(maxWidth: .infinity, alignment: .leading)
                    Spacer(minLength: 0)
                    LimitRing(agent: agent, label: entry.config.limit.label, date: entry.date, colors: s.colors, size: 92)
                    Spacer(minLength: 0)
                }
            } else {
                HStack(spacing: 10) {
                    ForEach(agents, id: \.name) { agent in
                        VStack(spacing: 8) {
                            AgentLogo(name: agent.name, size: 14)
                            LimitRing(agent: agent, label: entry.config.limit.label, date: entry.date, colors: s.colors, size: 62)
                        }
                    }
                }
            }
        }
        .widgetURL(agents.count == 1 ? agents.first.map { agentURL($0.name) } : nil)
    }

    private func medium(_ agents: [WidgetSnapshot.Agent], _ s: WidgetSnapshot) -> some View {
        let side = entry.config.sessions || entry.config.cost != .off
        return HStack(spacing: 14) {
            ForEach(agents, id: \.name) { agent in
                Link(destination: agentURL(agent.name)) {
                    VStack(spacing: 6) {
                        AgentTitle(agent: agent, colors: s.colors)
                        LimitRing(agent: agent, label: entry.config.limit.label, date: entry.date, colors: s.colors, size: 84)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            if side {
                VStack(alignment: .leading, spacing: 4) {
                    if entry.config.sessions {
                        Caption("Sessions")
                        SessionList(sessions: agents.flatMap(\.sessions), colors: s.colors, limit: 3)
                    }
                    Spacer(minLength: 0)
                    CostView(agents: agents, choice: entry.config.cost)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private func large(_ agents: [WidgetSnapshot.Agent], _ s: WidgetSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(agents, id: \.name) { agent in
                Link(destination: agentURL(agent.name)) {
                    VStack(alignment: .leading, spacing: 8) {
                        AgentTitle(agent: agent, colors: s.colors)
                        HStack(alignment: .top, spacing: 14) {
                            LimitRing(agent: agent, label: "5h", date: entry.date, colors: s.colors, size: 70)
                            LimitRing(agent: agent, label: "Week", date: entry.date, colors: s.colors, size: 70)
                            if entry.config.sessions {
                                SessionList(sessions: agent.sessions, colors: s.colors, limit: agents.count == 1 ? 8 : 3)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                    }
                }
                if agent.name != agents.last?.name { Divider() }
            }
            Spacer(minLength: 0)
            CostView(agents: agents, choice: entry.config.cost)
        }
    }

    private func agentURL(_ name: String) -> URL {
        URL(string: "bsidenotch://agent/" + (name.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? ""))!
    }
}

/// Logo and name; a dot in the status colour while the agent waits, has just finished, failed or got its limit back.
struct AgentTitle: View {
    let agent: WidgetSnapshot.Agent
    let colors: [String]
    var body: some View {
        HStack(spacing: 5) {
            AgentLogo(name: agent.name, size: 13)
            Text(agent.name == "Claude Code" ? "Claude" : agent.name).font(.caption.weight(.semibold)).lineLimit(1)
            if let status = agent.status, colors.indices.contains(status) {
                Circle().fill(Color(hexString: colors[status])).frame(width: 6, height: 6)
            }
        }
    }
}

struct AgentLogo: View {
    let name: String
    let size: CGFloat
    var body: some View {
        Image(name == "Codex" ? "logo-openai" : "logo-claude").resizable().renderingMode(.template).scaledToFit()
            .frame(width: size, height: size).foregroundStyle(agentTint(name))
    }
}

/// Share of one limit window as a ring with the percentage inside and the time to its reset below.
struct LimitRing: View {
    let agent: WidgetSnapshot.Agent
    let label: String
    let date: Date
    let colors: [String]
    let size: CGFloat

    var body: some View {
        let window = agent.windows.first { $0.label == label }
        let over = window?.resetsAt.map { $0 <= date } ?? false   // the window started over since the app last wrote
        let percent = over ? 0 : window?.percent ?? 0
        let color = window?.near == true && !over && colors.count > 2 ? Color(hexString: colors[2]) : agentTint(agent.name)
        VStack(spacing: 4) {
            ZStack {
                Circle().stroke(.quaternary, lineWidth: size / 9)
                Circle().trim(from: 0, to: percent / 100)
                    .stroke(color, style: StrokeStyle(lineWidth: size / 9, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                VStack(spacing: 1) {
                    Text(window == nil ? "-" : "\(Int(percent.rounded()))%")
                        .font(.system(size: size / 4.4, weight: .semibold).monospacedDigit())
                    Text(label == "Week" ? String(localized: "Week") : label).font(.system(size: max(9, size / 9))).foregroundStyle(.secondary)
                }
            }
            .frame(width: size, height: size)
            Text(resetText(window?.resetsAt, over: over)).font(.caption2.monospacedDigit()).foregroundStyle(.secondary).lineLimit(1)
        }
    }

    private func resetText(_ at: Date?, over: Bool) -> String {
        guard let at, !over else { return " " }
        let f = DateComponentsFormatter()
        f.unitsStyle = .abbreviated
        f.allowedUnits = at.timeIntervalSince(date) >= 86400 ? [.day, .hour] : [.hour, .minute]
        f.maximumUnitCount = 2
        return "↻ " + (f.string(from: date, to: at) ?? "")
    }
}

/// Live sessions by project: the waiting colour when one asks for a decision, white while a turn runs, grey when idle.
struct SessionList: View {
    let sessions: [WidgetSnapshot.Session]
    let colors: [String]
    let limit: Int
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            if sessions.isEmpty { Text("No sessions").font(.caption).foregroundStyle(.secondary) }
            ForEach(Array(sessions.prefix(limit).enumerated()), id: \.offset) { _, session in
                HStack(spacing: 6) {
                    Circle().fill(session.asks ? Color(hexString: colors.first ?? "#0A84FF") : session.working ? .primary : .gray)
                        .frame(width: 7, height: 7)
                    Text(session.project).font(.caption).lineLimit(1)
                }
            }
            if sessions.count > limit { Text("+\(sessions.count - limit)").font(.caption2).foregroundStyle(.secondary) }
        }
    }
}

struct CostView: View {
    let agents: [WidgetSnapshot.Agent]
    let choice: CostChoice
    var body: some View {
        let values = agents.compactMap { choice == .week ? $0.costWeek : $0.costToday }
        if choice != .off, !values.isEmpty {
            let total = values.reduce(0, +)
            VStack(alignment: .leading, spacing: 0) {
                Caption(choice == .week ? "Week" : "Today")
                Text(total.formatted(.currency(code: "USD").precision(.fractionLength(total < 10 ? 2 : 0))))
                    .font(.title2.weight(.bold).monospacedDigit())
            }
        }
    }
}

struct Caption: View {
    let text: LocalizedStringKey
    init(_ text: LocalizedStringKey) { self.text = text }
    var body: some View { Text(text).font(.caption2.weight(.medium)).foregroundStyle(.secondary).textCase(.uppercase) }
}

func agentTint(_ name: String) -> Color { name == "Codex" ? .primary : Color(red: 0.85, green: 0.47, blue: 0.34) }

extension Color {
    /// Colour of a "#RRGGBB" string; grey when it is not one.
    init(hexString: String) {
        let value = UInt32(hexString.dropFirst(), radix: 16) ?? 0x808080
        self.init(red: Double(value >> 16 & 0xFF) / 255, green: Double(value >> 8 & 0xFF) / 255, blue: Double(value & 0xFF) / 255)
    }
}

extension WidgetSnapshot {
    /// Figures for the widget gallery and the placeholder.
    static var sample: WidgetSnapshot {
        let now = Date()
        return WidgetSnapshot(agents: [
            Agent(name: "Claude Code", windows: [Window(label: "5h", percent: 61, resetsAt: now.addingTimeInterval(6100), near: false),
                                                 Window(label: "Week", percent: 34, resetsAt: now.addingTimeInterval(4 * 86400), near: false)],
                  status: 0, sessions: [Session(project: "website", asks: true, working: false), Session(project: "api", asks: false, working: true)],
                  costToday: 12.4, costWeek: 86),
            Agent(name: "Codex", windows: [Window(label: "5h", percent: 27, resetsAt: now.addingTimeInterval(3 * 3600), near: false),
                                           Window(label: "Week", percent: 48, resetsAt: now.addingTimeInterval(2 * 86400), near: false)],
                  status: nil, sessions: [Session(project: "mobile-app", asks: false, working: false)], costToday: 3.1, costWeek: 19),
        ], colors: ["#0A84FF", "#30D158", "#FF453A", "#FFD60A"])
    }
}
