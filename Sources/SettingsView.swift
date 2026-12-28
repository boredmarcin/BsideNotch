import Charts
import CoreBluetooth
import SwiftUI
import UniformTypeIdentifiers

extension Notification.Name {
    static let previewAlert = Notification.Name("BsideNotchPreviewAlert")
}

private enum Pane: String, CaseIterable, Identifiable {
    case general = "General", appearance = "Appearance"
    case leftEdge = "Left Edge", rightEdge = "Right Edge"
    case agents = "AI Agents", github = "GitHub", calendar = "Calendar & Weather", sound = "Sound & Music", batteries = "Batteries & Devices"
    case camera = "Camera", files = "Files", pomodoro = "Pomodoro", system = "System & Tools"
    case screenshots = "Screenshots", clipboard = "Clipboard", snippets = "Snippets"
    case statistics = "Statistics", about = "About"
    var id: Self { self }

    /// Sidebar groups in order; an empty title = no heading.
    static let groups: [(title: String, panes: [Pane])] = [
        ("", [.general, .appearance]),
        ("Strips", [.leftEdge, .rightEdge]),
        ("On the strips", [.agents, .github, .calendar, .sound, .batteries, .system, .camera, .files, .pomodoro]),
        ("Shortcuts", [.screenshots, .clipboard, .snippets]),
        ("", [.statistics, .about]),
    ]

    var symbol: String {
        switch self {
        case .general: "gearshape"
        case .appearance: "paintbrush"
        case .leftEdge: "rectangle.lefthalf.inset.filled"
        case .rightEdge: "rectangle.righthalf.inset.filled"
        case .agents: "circle.circle"
        case .github: "arrow.triangle.pull"
        case .calendar: "calendar"
        case .sound: "speaker.wave.2.fill"
        case .batteries: "battery.75percent"
        case .camera: "video.fill"
        case .files: "tray.full.fill"
        case .pomodoro: "timer"
        case .system: "cpu"
        case .screenshots: "camera.viewfinder"
        case .clipboard: "doc.on.clipboard"
        case .snippets: "text.cursor"
        case .statistics: "chart.xyaxis.line"
        case .about: "info.circle"
        }
    }
    var tint: Color {
        switch self {
        case .general: .gray
        case .appearance: .blue
        case .leftEdge: .orange
        case .rightEdge: .purple
        case .agents: .indigo
        case .github: .black
        case .calendar: .red
        case .sound: .orange
        case .batteries: .green
        case .camera: .teal
        case .files: .gray
        case .pomodoro: .pink
        case .system: .indigo
        case .screenshots: .purple
        case .clipboard: .green
        case .snippets: .pink
        case .statistics: .teal
        case .about: .blue
        }
    }
}

struct SettingsView: View {
    @State private var pane: Pane? = .general
    @State private var columns = NavigationSplitViewVisibility.all

    var body: some View {
        NavigationSplitView(columnVisibility: $columns) {
            List(selection: $pane) {
                ForEach(Pane.groups, id: \.panes) { group in
                    Section {
                        ForEach(group.panes) { pane in
                            Label { Text(localized(pane.rawValue)) } icon: { PaneIcon(symbol: pane.symbol, tint: pane.tint) }
                                .tag(pane)
                        }
                    } header: {
                        if !group.title.isEmpty { Text(localized(group.title)) }
                    }
                }
            }
            .safeAreaInset(edge: .top) { SidebarHeader() }
            .navigationSplitViewColumnWidth(210)
            .toolbar(removing: .sidebarToggle)
        } detail: {
            Group {
                switch pane ?? .general {
                case .general: GeneralPane()
                case .appearance: AppearancePane()
                case .leftEdge: LeftEdgePane()
                case .rightEdge: RightEdgePane()
                case .agents: AgentsPane()
                case .github: GitHubPane()
                case .calendar: CalendarPane()
                case .sound: SoundPane()
                case .batteries: BatteriesPane()
                case .camera: CameraPane()
                case .files: FilesPane()
                case .pomodoro: PomodoroPane()
                case .system: SystemPane()
                case .screenshots: ScreenshotsPane()
                case .clipboard: ClipboardPane()
                case .snippets: SnippetsPane()
                case .statistics: StatisticsPane()
                case .about: AboutPane()
                }
            }
            .formStyle(.grouped)
            .navigationTitle(localized((pane ?? .general).rawValue))
            .animation(.spring(duration: 0.35), value: pane)
        }
        .onChange(of: columns) { columns = .all }   // the sidebar always stays
        .frame(minWidth: 760, minHeight: 540)
    }
}

/// Coloured rounded square behind a white symbol, like System Settings.
private struct PaneIcon: View {
    let symbol: String
    let tint: Color
    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: 22, height: 22)
            .background(tint.gradient, in: .rect(cornerRadius: 6))
    }
}

private struct SidebarHeader: View {
    var body: some View {
        HStack(spacing: 10) {
            MascotImage().frame(width: 40, height: 40)
            VStack(alignment: .leading, spacing: 1) {
                Text("BsideNotch").font(.headline)
                Text("Version \(appVersion)").font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
    }
}

/// The mascot when the asset is in the app, the app icon otherwise.
struct MascotImage: View {
    var body: some View {
        if let mascot = NSImage(named: "Mascot") {
            Image(nsImage: mascot).resizable().scaledToFit()
        } else {
            Image(nsImage: NSApp.applicationIconImage).resizable().scaledToFit()
        }
    }
}

let appVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "-"

// MARK: - AI Agents

private struct AgentsPane: View {
    @AppStorage(Prefs.agentOrder) private var order = ""
    @AppStorage(Prefs.hiddenAgents) private var hidden = ""
    @AppStorage(Prefs.ringWindow) private var ringWindow = "5h"
    @AppStorage(Prefs.limit5h) private var limit5h = 90.0
    @AppStorage(Prefs.limitWeek) private var limitWeek = 90.0
    @AppStorage(Prefs.haptics) private var haptics = true
    @AppStorage(Prefs.agentHaptics) private var agentHaptics = true
    private var model: AppModel { .shared }

    var body: some View {
        Form {
            Section {
                ForEach(Prefs.agentOrderList, id: \.self) { id in
                    if let item = BumpItem.agents.first(where: { $0.id == id }) {
                        AgentRow(item: item, hidden: hiddenBinding(id))
                    }
                }
                .onMove { from, to in
                    var list = Prefs.agentOrderList
                    list.move(fromOffsets: from, toOffset: to)
                    withAnimation(.spring(duration: 0.3)) { order = list.joined(separator: "\n") }
                }
            } header: {
                Text("Agents on the right edge")
            } footer: {
                Text("Drag to reorder. Hidden agents are not checked at all.").foregroundStyle(.secondary)
            }
            ActivitySection()
            Section("Ring") {
                Picker("Ring shows", selection: $ringWindow) {
                    Text("5-hour limit").tag("5h")
                    Text("Weekly limit").tag("Week")
                    Text("The fuller one").tag("max")
                }
                .pickerStyle(.segmented)
            }
            Section("Limit alerts") {
                PercentSlider(title: "5-hour limit alert at", value: $limit5h, range: 50...100)
                PercentSlider(title: "Weekly limit alert at", value: $limitWeek, range: 50...100)
                Toggle("Tap when an agent asks, finishes or fails", isOn: $agentHaptics).disabled(!haptics)
            }
        }
    }

    private func hiddenBinding(_ id: String) -> Binding<Bool> {
        Binding {
            hidden.split(separator: "\n").contains(Substring(id))
        } set: { isHidden in
            var list = hidden.split(separator: "\n").map(String.init).filter { $0 != id }
            if isHidden { list.append(id) }
            withAnimation(.spring(duration: 0.3)) { hidden = list.joined(separator: "\n") }
        }
    }
}

private struct AgentRow: View {
    let item: BumpItem
    @Binding var hidden: Bool
    private var model: AppModel { .shared }

    var body: some View {
        HStack(spacing: 12) {
            AgentLogo(item: item, percent: model.usage[item.id]?.first?.percent)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.id).font(.body.weight(.medium))
                Text(status).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Toggle("Show", isOn: Binding { !hidden } set: { hidden = !$0 }).labelsHidden().toggleStyle(.switch)
        }
        .padding(.vertical, 3)
        .opacity(hidden ? 0.5 : 1)
    }

    private var status: String {
        if let windows = model.usage[item.id], !windows.isEmpty {
            let parts = windows.map { "\(localized($0.label)) \(Int($0.percent.rounded()))%" }.joined(separator: " · ")
            let at = model.updatedAt[item.id].map { String(localized: " · updated \($0.formatted(date: .omitted, time: .shortened))") } ?? ""
            return parts + at
        }
        switch item.id {
        case "Claude Code": return String(localized: "No data yet - needs the Claude Code CLI, signed in with a Pro or Max plan")
        case "Codex": return String(localized: "No data yet - appears after the first Codex CLI session")
        default: return String(localized: "Usage source coming soon")
        }
    }
}

/// Agent logo inside its usage ring, as on the strip.
struct AgentLogo: View {
    let item: BumpItem
    let percent: Double?
    var size: CGFloat = 30

    var body: some View {
        ZStack {
            Circle().stroke(.quaternary, lineWidth: 2.5)
            Circle()
                .trim(from: 0, to: (percent ?? 0) / 100)
                .stroke(item.logoStyle, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.spring(duration: 0.6), value: percent)
            if let logo = item.logo {
                Image(logo).resizable().renderingMode(.template).scaledToFit()
                    .foregroundStyle(item.logoStyle)
                    .padding(size * 0.26)
            }
        }
        .frame(width: size, height: size)
    }
}

/// Live agent status on the right strip: Claude Code needs its hooks, Codex works from its logs.
private struct ActivitySection: View {
    @State private var installed = ClaudeHooks.isInstalled
    @State private var error: String?

    var body: some View {
        Section {
            LabeledContent {
                Button(installed ? "Disconnect" : "Connect…") {
                    do {
                        try ClaudeHooks.set(installed: !installed)
                        error = nil
                    } catch {
                        self.error = String(localized: "Could not update \(ClaudeHooks.settingsURL.path): \(error.localizedDescription)")
                    }
                    withAnimation(.spring(duration: 0.3)) { installed = ClaudeHooks.isInstalled }
                }
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Claude Code")
                    Label(installed ? "Connected" : "Not connected", systemImage: installed ? "checkmark.circle.fill" : "circle.dashed")
                        .font(.caption).foregroundStyle(installed ? Color.green : Color.secondary)
                }
            }
            LabeledContent("Codex") {
                Text("Automatic").foregroundStyle(.secondary)
            }
            if let error { Text(error).font(.caption).foregroundStyle(.red) }
        } header: {
            Text("Live status")
        } footer: {
            Text("Blue strip: an agent waits for your decision (Claude Code only). Green waves: an agent finished. Red waves: it stopped on an error. Connecting adds small hooks to ~/.claude/settings.json that write events to a file on this Mac; nothing leaves it.")
                .foregroundStyle(.secondary)
        }
    }
}

// MARK: - Statistics

private struct StatisticsPane: View {
    @State private var range = 7   // days
    @State private var byCost = true
    private var model: AppModel { .shared }
    private static let palette: [Color] = [.orange, .mint, .indigo, .pink, .teal, .yellow, .gray]

    var body: some View {
        let days = Set((0..<range).map { dayKey(Date().addingTimeInterval(-Double($0) * 86400)) })
        let entries = (model.tokens ?? []).filter { days.contains($0.day) }
        let models = tokenTotals(entries) { $0.model }
        let colors = models.indices.map { Self.palette[$0 % Self.palette.count] }
        Form {
            Section {
                Picker("Range", selection: $range) {
                    Text("24 hours").tag(1)
                    Text("7 days").tag(7)
                    Text("30 days").tag(30)
                }
                .pickerStyle(.segmented)
            } footer: {
                Text("History is kept on this Mac only, starting from when BsideNotch first ran.").foregroundStyle(.secondary)
            }
            if let share = model.tokenProgress {
                Section {
                    ProgressView(value: share) {
                        Text("Reading the last 30 days of agent logs, newest first - \(Int(share * 100))%").foregroundStyle(.secondary)
                    }
                }
            }
            if model.tokens == nil {
                Section {
                    HStack(spacing: 10) {
                        ProgressView().controlSize(.small)
                        Text("Counting tokens - the first run reads the last 30 days of logs…").foregroundStyle(.secondary)
                    }
                }
            } else {
                Section("Summary") { SummaryTiles(entries: entries, today: range == 1) }
            }
            if let all = model.tokens {
                Section {
                    ActivityCard(entries: all)
                } header: {
                    Text("Activity")
                } footer: {
                    Text("API value per day, last \(TokenStats.days) days.").foregroundStyle(.secondary)
                }
            }
            ForEach(Prefs.agentOrderList, id: \.self) { agent in
                Section(agent) { AgentChart(agent: agent, days: Double(range)) }
            }
            if model.tokens != nil {
                Section("Day by day, by model") {
                    DailyChart(entries: entries, models: models.map(\.key), colors: colors, byCost: $byCost)
                }
                Section {
                    TotalsTable(rows: models, colors: colors, sessions: nil)
                } header: {
                    Text("Models")
                } footer: {
                    Text("Counted from the agents' own logs on this Mac. Tokens include cached input. $ = what the same tokens would cost at API list prices - with a subscription you don't pay per token.").foregroundStyle(.secondary)
                }
            }
        }
        .task {
            while !Task.isCancelled {
                await model.refreshTokens()
                try? await Task.sleep(for: .seconds(60))
            }
        }
    }
}

private func money(_ value: Double) -> String {
    value.formatted(.currency(code: "USD").precision(.fractionLength(value < 10 ? 2 : 0)))
}

private func compact(_ value: Int) -> String {
    value.formatted(.number.notation(.compactName))
}

/// "yyyy-MM-dd" -> start of that local day.
private func dayDate(_ key: String) -> Date? {
    let parts = key.split(separator: "-").compactMap { Int($0) }
    guard parts.count == 3 else { return nil }
    return Calendar.current.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
}

/// One cell per scanned day, oldest first, shaded by API value, with streaks and per-session averages.
private struct ActivityCard: View {
    let entries: [TokenEntry]
    @State private var pointed: Date?

    var body: some View {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        let dates = (0..<TokenStats.days).reversed().compactMap { calendar.date(byAdding: .day, value: -$0, to: today) }
        let perDay = Dictionary(uniqueKeysWithValues: tokenTotals(entries) { $0.day }.map { ($0.key, $0.count) })
        let top = perDay.values.map(\.cost).max() ?? 0
        let streaks = dayStreaks(dates.map { perDay[dayKey($0)] != nil })
        let sessions = Set(entries.map(\.session)).count
        let total = entries.reduce(into: TokenCount()) { $0.add($1.count) }
        let perSession = tokenTotals(entries) { $0.session }.map(\.count.seconds)
        VStack(alignment: .leading, spacing: 14) {
            VStack(spacing: 5) {
                HStack(spacing: 3) {
                    ForEach(dates, id: \.self) { date in
                        let count = perDay[dayKey(date)]
                        RoundedRectangle(cornerRadius: 4)
                            .fill(count == nil ? AnyShapeStyle(.quaternary.opacity(0.5))
                                               : AnyShapeStyle(Color.accentColor.opacity(0.25 + 0.75 * (top > 0 ? (count!.cost / top).squareRoot() : 1))))
                            .frame(maxWidth: .infinity)
                            .frame(height: 34)
                            .overlay { if pointed == date { RoundedRectangle(cornerRadius: 4).strokeBorder(.primary, lineWidth: 1.5) } }
                            .onHover { inside in
                                if inside { pointed = date } else if pointed == date { pointed = nil }
                            }
                            .accessibilityLabel(date.formatted(date: .abbreviated, time: .omitted) + (count.map { ", \(money($0.cost))" } ?? String(localized: ", no activity")))
                    }
                }
                HStack {
                    Text(dates.first?.formatted(.dateTime.day().month(.abbreviated)) ?? "")
                    Spacer()
                    if let pointed {
                        let count = perDay[dayKey(pointed)]
                        Text(pointed.formatted(.dateTime.weekday(.wide).day().month(.abbreviated))
                             + (count.map { String(localized: " · \(money($0.cost)) · \(compact($0.total)) tokens · \(workTime($0.seconds))") } ?? String(localized: " · no activity")))
                            .foregroundStyle(.primary).monospacedDigit()
                        Spacer()
                    }
                    Text("Today")
                }
                .font(.caption).foregroundStyle(.secondary)
            }
            HStack(alignment: .top, spacing: 12) {
                figure("\(perDay.count)", "active days of \(dates.count)")
                figure(String(localized: "\(streaks.current) days"), "streak · longest \(streaks.longest)")
                figure(sessions > 0 ? money(total.cost / Double(sessions)) : "-", "average per session")
                figure(sessions > 0 ? compact(total.total / sessions) : "-", "tokens per session")
            }
            HStack(alignment: .top, spacing: 12) {
                figure(workTime(total.seconds), "agents worked")
                figure(perDay.isEmpty ? "-" : workTime(total.seconds / Double(perDay.count)), "per active day")
                figure(perSession.max().map(workTime) ?? "-", "longest session")
                figure(sessions > 0 ? workTime(total.seconds / Double(sessions)) : "-", "average session")
            }
            Text("Working time counts the gaps between an agent's log entries; pauses over 5 minutes are left out. Sessions running side by side add up.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
    }

    private func figure(_ value: String, _ caption: LocalizedStringKey) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(.title3.weight(.semibold).monospacedDigit())
            Text(caption).font(.caption).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

private struct SummaryTiles: View {
    let entries: [TokenEntry]
    let today: Bool

    var body: some View {
        let total = entries.reduce(into: TokenCount()) { $0.add($1.count) }
        let busiest = tokenTotals(entries) { $0.day }.first
        HStack(spacing: 10) {
            tile(money(total.cost), "API value")
            tile(compact(total.total), "tokens")
            tile("\(Set(entries.map(\.session)).count)", "sessions")
            if today {
                tile(compact(total.output), "output tokens")
            } else {
                tile(busiest.flatMap { dayDate($0.key) }?.formatted(.dateTime.weekday(.abbreviated).day()) ?? "-",
                     busiest.map { "busiest day · \(money($0.count.cost))" } ?? "busiest day")
            }
        }
    }

    private func tile(_ value: String, _ caption: LocalizedStringKey) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(.title2.weight(.semibold).monospacedDigit()).lineLimit(1).minimumScaleFactor(0.6)
            Text(caption).font(.caption).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
        .accessibilityElement(children: .combine)
    }
}

/// Stacked bar per day, one segment per model; pointing at a day shows its breakdown.
private struct DailyChart: View {
    let entries: [TokenEntry]
    let models: [String]
    let colors: [Color]
    @Binding var byCost: Bool
    @State private var hover: Date?

    var body: some View {
        let bars = tokenTotals(entries) { $0.day + "|" + $0.model }.compactMap { row -> (date: Date, model: String, count: TokenCount)? in
            let parts = row.key.split(separator: "|", maxSplits: 1).map(String.init)
            guard parts.count == 2, let date = dayDate(parts[0]) else { return nil }
            return (date, parts[1], row.count)
        }
        VStack(alignment: .leading, spacing: 10) {
            Picker("Show", selection: $byCost) {
                Text("API value").tag(true)
                Text("Tokens").tag(false)
            }
            .pickerStyle(.segmented).labelsHidden().frame(width: 180)
            if bars.isEmpty {
                ContentUnavailableView("Nothing in this range", systemImage: "chart.bar")
                    .frame(height: 150)
            } else {
                Chart {
                    ForEach(bars.indices, id: \.self) { i in
                        BarMark(x: .value("Day", bars[i].date, unit: .day),
                                y: .value(byCost ? "API value" : "Tokens", byCost ? bars[i].count.cost : Double(bars[i].count.total)))
                            .foregroundStyle(by: .value("Model", bars[i].model))
                    }
                    if let hover, let day = dayDate(dayKey(hover)) {
                        let picked = entries.filter { $0.day == dayKey(hover) }
                        if !picked.isEmpty {
                            RuleMark(x: .value("Day", day, unit: .day))
                                .foregroundStyle(.secondary.opacity(0.25))
                                .annotation(position: .trailing, alignment: .top, spacing: 8, overflowResolution: .init(x: .fit(to: .chart), y: .fit(to: .chart))) {
                                    dayTip(day, picked)
                                }
                        }
                    }
                }
                .chartForegroundStyleScale(domain: models, range: colors)
                .chartXSelection(value: $hover)
                .chartLegend(.hidden)
                .frame(height: 170)
            }
        }
        .padding(.vertical, 4)
    }

    private func dayTip(_ day: Date, _ picked: [TokenEntry]) -> some View {
        let total = picked.reduce(into: TokenCount()) { $0.add($1.count) }
        return VStack(alignment: .leading, spacing: 3) {
            Text("\(day.formatted(.dateTime.weekday(.wide).day().month(.abbreviated))) · \(money(total.cost)) · \(compact(total.total)) tokens")
                .fontWeight(.semibold)
            ForEach(tokenTotals(picked) { $0.model }, id: \.key) { row in
                HStack(spacing: 6) {
                    Circle().fill(models.firstIndex(of: row.key).map { colors[$0] } ?? .gray).frame(width: 7, height: 7)
                    Text(row.key)
                    Spacer(minLength: 12)
                    Text(byCost ? money(row.count.cost) : compact(row.count.total)).monospacedDigit()
                }
            }
            Text("\(Set(picked.map(\.session)).count) sessions").foregroundStyle(.secondary)
        }
        .font(.caption)
        .padding(8)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
        .fixedSize()
    }
}

/// Rows of totals with their share: models (coloured dot) or projects (session count).
private struct TotalsTable: View {
    let rows: [(key: String, count: TokenCount)]
    let colors: [Color]?
    let sessions: [String: Int]?

    var body: some View {
        let cost = rows.reduce(0) { $0 + $1.count.cost }
        let tokens = rows.reduce(0) { $0 + $1.count.total }
        if rows.isEmpty {
            Text("Nothing in this range").foregroundStyle(.secondary)
        } else {
            Grid(alignment: .trailing, horizontalSpacing: 16, verticalSpacing: 8) {
                GridRow {
                    Text(colors == nil ? "Project" : "Model").gridColumnAlignment(.leading)
                    Text("Share")
                    if sessions != nil { Text("Sessions") }
                    Text("Tokens"); Text("Output"); Text("API value")
                }
                .font(.caption).foregroundStyle(.secondary)
                ForEach(rows.indices, id: \.self) { i in
                    let row = rows[i]
                    let share = cost > 0 ? row.count.cost / cost : (tokens > 0 ? Double(row.count.total) / Double(tokens) : 0)
                    GridRow {
                        HStack(spacing: 6) {
                            if let colors { Circle().fill(colors[i]).frame(width: 8, height: 8) }
                            Text(row.key).lineLimit(1).truncationMode(.middle)
                        }
                        HStack(spacing: 6) {
                            ProgressView(value: share).tint(colors?[i] ?? .accentColor).frame(width: 70)
                            Text("\(Int((share * 100).rounded()))%").monospacedDigit().frame(width: 36, alignment: .trailing)
                        }
                        if let sessions { Text("\(sessions[row.key] ?? 0)").monospacedDigit() }
                        Text(compact(row.count.total)).monospacedDigit()
                        Text(compact(row.count.output)).monospacedDigit().foregroundStyle(.secondary)
                        Text(row.count.cost > 0 ? money(row.count.cost) : "-").monospacedDigit()
                    }
                }
            }
            .frame(maxWidth: .infinity)
        }
    }
}

private struct AgentChart: View {
    let agent: String
    let days: Double
    @AppStorage(Prefs.limit5h) private var limit5h = 90.0
    @State private var hover: Date?
    private var model: AppModel { .shared }

    var body: some View {
        let since = Date().addingTimeInterval(-days * 86400)
        let samples = model.history.filter { $0.agent == agent && $0.at >= since && ["5h", "Week"].contains($0.window) }
        VStack(alignment: .leading, spacing: 10) {
            if samples.isEmpty {
                ContentUnavailableView("No history yet", systemImage: "chart.xyaxis.line",
                                       description: Text("Usage is recorded while BsideNotch runs."))
                    .frame(height: 150)
            } else {
                Chart {
                    ForEach(samples, id: \.at) { s in
                        LineMark(x: .value("Time", s.at), y: .value("Used", s.percent))
                            .foregroundStyle(by: .value("Window", windowName(s.window)))
                            .interpolationMethod(.monotone)
                    }
                    RuleMark(y: .value("Alert", limit5h))
                        .foregroundStyle(.red.opacity(0.6))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
                    if let hover {
                        RuleMark(x: .value("Time", hover))
                            .foregroundStyle(.secondary)
                            .lineStyle(StrokeStyle(lineWidth: 1, dash: [2, 3]))
                            .annotation(position: .trailing, alignment: .top, spacing: 8, overflowResolution: .init(x: .fit(to: .chart), y: .fit(to: .chart))) {
                                tip(hover, samples)
                            }
                    }
                }
                .chartYScale(domain: 0...100)
                .chartYAxis {
                    AxisMarks(values: [0, 25, 50, 75, 100]) { value in
                        AxisGridLine()
                        AxisValueLabel("\(value.as(Int.self) ?? 0)%")
                    }
                }
                .chartForegroundStyleScale([windowName("5h"): Color.mint, windowName("Week"): Color.indigo])
                .chartXSelection(value: $hover)
                .frame(height: 150)
            }
            ForEach(model.usage[agent] ?? [], id: \.label) { window in
                ForecastLine(agent: agent, window: window)
            }
        }
        .padding(.vertical, 4)
    }

    /// Latest reading of each window at or before the pointed time.
    private func tip(_ at: Date, _ samples: [UsageSample]) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(at.formatted(.dateTime.weekday(.abbreviated).hour().minute())).fontWeight(.semibold)
            ForEach(["5h", "Week"], id: \.self) { window in
                if let s = samples.last(where: { $0.window == window && $0.at <= at }) ?? samples.first(where: { $0.window == window }) {
                    HStack(spacing: 6) {
                        Circle().fill(window == "Week" ? Color.indigo : .mint).frame(width: 7, height: 7)
                        Text("\(windowName(window)) \(Int(s.percent.rounded()))%").monospacedDigit()
                    }
                }
            }
        }
        .font(.caption)
        .padding(8)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
        .fixedSize()
    }
}

private struct ForecastLine: View {
    let agent: String
    let window: UsageWindow
    private var model: AppModel { .shared }

    var body: some View {
        let eta = model.eta(agent: agent, window: window)
        HStack(spacing: 8) {
            Image(systemName: eta == nil ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                .foregroundStyle(eta == nil ? Color.green : Color.orange)
            Text(window.label == "Week" ? windowName(window.label) : window.label).fontWeight(.medium)
            Text("\(Int(window.percent.rounded()))%").monospacedDigit().foregroundStyle(.secondary)
            Spacer()
            Text(detail(eta)).font(.callout).foregroundStyle(.secondary)
        }
    }

    private func detail(_ eta: Date?) -> String {
        let reset = window.resetsAt.map { String(localized: "resets \(when($0))") } ?? ""
        guard let eta else { return reset.isEmpty ? String(localized: "on track") : String(localized: "on track · \(reset)") }
        return String(localized: "at this pace full \(when(eta)) · \(reset)")
    }

    private func when(_ date: Date) -> String {
        Calendar.current.isDateInToday(date) ? date.formatted(date: .omitted, time: .shortened)
                                             : date.formatted(.dateTime.weekday(.abbreviated).hour().minute())
    }
}


private struct PercentSlider: View {
    let title: LocalizedStringKey
    @Binding var value: Double
    let range: ClosedRange<Double>

    var body: some View {
        LabeledContent(title) {
            HStack(spacing: 12) {
                Slider(value: $value, in: range, step: 5).frame(width: 220)
                Text("\(Int(value))%").monospacedDigit().frame(width: 42, alignment: .trailing)
                    .contentTransition(.numericText(value: value))
                    .animation(.spring(duration: 0.25), value: value)
            }
        }
    }
}

// MARK: - Left Edge

private struct LeftEdgePane: View {
    @AppStorage(Prefs.leftEnabled) private var leftEnabled = true

    var body: some View {
        Form {
            Section {
                Toggle("Show the left strip", isOn: $leftEnabled)
            }
            Section {
                LayoutEditor(key: Prefs.leftLayout, defaults: Layouts.left, edge: "left")
            } header: {
                Text("Pages")
            } footer: {
                Text(LayoutEditor.hint).foregroundStyle(.secondary)
            }
        }
    }
}

private struct SoundPane: View {
    @AppStorage(Prefs.replaceHUD) private var replaceHUD = true
    @AppStorage(Prefs.musicCard) private var musicCard = true
    @AppStorage(Prefs.audioCard) private var audioCard = true
    @State private var trusted = AXIsProcessTrusted()
    @State private var keysTaken = MediaKeyTap.keysTaken

    var body: some View {
        Form {
            Section {
                Toggle("Replace the system volume and brightness indicator", isOn: $replaceHUD)
                LabeledContent("Accessibility access") {
                    if trusted {
                        Label("Granted", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                    } else {
                        Button("Open Privacy Settings…") {
                            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
                        }
                    }
                }
                if replaceHUD, keysTaken {
                    Label("Another app takes over the volume or brightness keys, so BsideNotch can't see them. Turn that off in the other app, for example in BetterDisplay under Settings > Keyboard.", systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                }
            } header: {
                Text("Keys")
            } footer: {
                Text("Reading the volume and brightness keys needs Accessibility access.").foregroundStyle(.secondary)
            }
            Section {
                Toggle("Audio output switcher", isOn: $audioCard)
                Toggle("Music controls card", isOn: $musicCard)
            } header: {
                Text("Sound")
            } footer: {
                Text("Audio output: hover the output icon above Silent and pick a device from the drawer (shown with two or more outputs). Music: previous, play / pause and next - work with any player, like the keyboard's media keys.").foregroundStyle(.secondary)
            }
        }
        .task {
            while !Task.isCancelled {
                trusted = AXIsProcessTrusted()
                keysTaken = MediaKeyTap.keysTaken
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }
}

private struct CameraPane: View {
    @AppStorage(Prefs.privacyGlow) private var privacyGlow = true
    @AppStorage(Prefs.mirror) private var mirror = true

    var body: some View {
        Form {
            Section {
                Toggle("Show when the camera or a microphone is on", isOn: $privacyGlow)
                Toggle("Camera mirror", isOn: $mirror)
            } header: {
                Text("Camera")
            } footer: {
                Text("The left strip turns green while a camera is in use and orange for a microphone, like the dots in the menu bar. The mirror shows your camera while you hover its icon; the camera is off otherwise.").foregroundStyle(.secondary)
            }
        }
    }
}

private struct BatteriesPane: View {
    @AppStorage(Prefs.batteryCard) private var batteryCard = true
    @AppStorage(Prefs.hiddenDevices) private var hiddenDevices = ""
    @AppStorage(Prefs.batteryLow) private var batteryLow = defaultLowBattery
    @AppStorage(Prefs.useDeviceLevel) private var useDeviceLevel = true
    @AppStorage(Prefs.announceConnect) private var announceConnect = true
    @AppStorage(Prefs.announceDisconnect) private var announceDisconnect = true
    @State private var bluetooth = CBManager.authorization
    private var model: AppModel { .shared }

    var body: some View {
        Form {
            Section {
                Toggle("Device batteries card", isOn: $batteryCard)
                LabeledContent("Bluetooth access") {
                    switch bluetooth {
                    case .allowedAlways: Label("Granted", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                    case .notDetermined: Button("Allow…") { NotificationCenter.default.post(name: .requestBluetooth, object: nil) }
                    default:
                        Button("Open Privacy Settings…") {
                            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Bluetooth")!)
                        }
                    }
                }
            } header: {
                Text("Batteries")
            } footer: {
                Text("Bluetooth access makes connect and disconnect notices instant.").foregroundStyle(.secondary)
            }
            Section("Devices") {
                if model.batteries.isEmpty {
                    Text("No devices with a battery right now").foregroundStyle(.secondary)
                }
                ForEach(model.batteries, id: \.name) { device in
                    Toggle(isOn: shownBinding(device.name)) {
                        Label {
                            HStack {
                                Text(device.name)
                                Spacer()
                                Text("\(Int(device.percent))%").monospacedDigit().foregroundStyle(.secondary)
                            }
                        } icon: { Image(systemName: device.symbol) }
                    }
                    .disabled(!batteryCard)
                }
            }
            Section("Alerts") {
                PercentSlider(title: "Low battery at", value: $batteryLow, range: 5...50)
                Toggle("Use the device's own warning level when it reports one", isOn: $useDeviceLevel)
                Toggle("Show when a device connects", isOn: $announceConnect)
                Toggle("Show when a device disconnects", isOn: $announceDisconnect)
            }
        }
        .task {
            while !Task.isCancelled {
                bluetooth = CBManager.authorization
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    private func shownBinding(_ name: String) -> Binding<Bool> {
        Binding {
            !hiddenDevices.split(separator: "\n").contains(Substring(name))
        } set: { shown in
            var list = hiddenDevices.split(separator: "\n").map(String.init).filter { $0 != name }
            if !shown { list.append(name) }
            hiddenDevices = list.joined(separator: "\n")
        }
    }
}

/// Long name of a usage window ("5h" / "Week") for charts and forecasts.
private func windowName(_ label: String) -> String {
    label == "Week" ? String(localized: "Weekly") : label == "5h" ? String(localized: "5-hour") : label
}

// MARK: - General

private struct GeneralPane: View {
    @AppStorage(Prefs.checkUpdates) private var checkUpdates = true

    var body: some View {
        Form {
            Section {
                LoginItemToggle(title: "Open at login")
            }
            Section {
                Toggle("Check for updates", isOn: $checkUpdates)
            } footer: {
                Text("Once a day BsideNotch asks GitHub for the latest release and shows a dot on the menu bar icon when there is a newer one. Nothing is downloaded on its own.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section {
                LabeledContent("Welcome guide") {
                    Button("Show Again…") { NotificationCenter.default.post(name: .showOnboarding, object: nil) }
                }
            }
            AppListSection(key: Prefs.excludedApps, title: "Hidden in apps",
                           footer: "While one of these apps is in front, both strips stay hidden and the volume and brightness keys show the system display.")
            AppListSection(key: Prefs.shortcutApps, title: "Shortcuts off in apps",
                           footer: "While one of these apps is in front, ⌘⇧V, ⌘⇧1 and ⌘⇧2 go to the app instead of BsideNotch - for apps that use them, such as photo and graphics editors.")
        }
    }
}

/// Apps picked from the Applications folder, kept by bundle identifier as a "\n"-joined list under one setting.
private struct AppListSection: View {
    @AppStorage private var stored: String
    let title: LocalizedStringKey
    let footer: LocalizedStringKey

    init(key: String, title: LocalizedStringKey, footer: LocalizedStringKey) {
        _stored = AppStorage(wrappedValue: "", key)
        self.title = title
        self.footer = footer
    }

    var body: some View {
        Section {
            ForEach(apps, id: \.self) { id in
                let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id)
                LabeledContent {
                    Button("Remove") { stored = apps.filter { $0 != id }.joined(separator: "\n") }
                } label: {
                    Label {
                        Text(url.map { FileManager.default.displayName(atPath: $0.path) } ?? id)
                    } icon: {
                        if let url { Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable().frame(width: 20, height: 20) }
                    }
                }
            }
            Button("Add App…") { add() }
        } header: {
            Text(title)
        } footer: {
            Text(footer).foregroundStyle(.secondary)
        }
    }

    private var apps: [String] { Demo.on ? [] : stored.split(separator: "\n").map(String.init) }

    private func add() {
        guard !Demo.on else { return }
        let open = NSOpenPanel()
        open.directoryURL = URL(fileURLWithPath: "/Applications")
        open.allowedContentTypes = [.application]
        open.allowsMultipleSelection = true
        open.prompt = String(localized: "Add")
        guard open.runModal() == .OK else { return }
        var list = apps
        for id in open.urls.compactMap({ Bundle(url: $0)?.bundleIdentifier }) where !list.contains(id) { list.append(id) }
        stored = list.joined(separator: "\n")
    }
}

private struct AppearancePane: View {
    @AppStorage(Prefs.stripPosition) private var position = "center"
    @AppStorage(Prefs.stripDisplay) private var display = "outer"
    @AppStorage(Prefs.stripStyle) private var stripStyle = "black"
    @AppStorage(Prefs.stripTint) private var tint = StripTint.black
    @AppStorage(Prefs.controlLabels) private var controlLabels = true
    @AppStorage(Prefs.haptics) private var haptics = true
    @AppStorage(Prefs.alertWave) private var alertWave = true
    @AppStorage(Prefs.statusPalette) private var palette = "default"
    @AppStorage(Prefs.statusSymbols) private var symbols = false
    @AppStorage(Prefs.colorWaiting) private var waiting = ""
    @AppStorage(Prefs.colorDone) private var done = ""
    @AppStorage(Prefs.colorFailed) private var failed = ""
    @AppStorage(Prefs.colorRenewed) private var renewed = ""

    var body: some View {
        Form {
            Section {
                Picker("Position", selection: $position) {
                    Text("Higher").tag("upper")
                    Text("Centre").tag("center")
                    Text("Lower").tag("lower")
                }
                .pickerStyle(.segmented)
                Picker("Look", selection: $stripStyle) {
                    Text("Black").tag("black")
                    Text("Semi Glass").tag("semi")
                    Text("Liquid Glass").tag("glass")
                }
                .pickerStyle(.segmented)
                if stripStyle == "semi" {
                    LabeledContent("Tint") {
                        HStack(spacing: 10) {
                            Text(tint.name).foregroundStyle(.secondary)
                            ForEach(StripTint.allCases) { option in
                                Button { tint = option } label: {
                                    Circle().fill(option.swatch)
                                        .overlay { Circle().strokeBorder(.primary.opacity(0.2)) }
                                        .frame(width: 20, height: 20)
                                        .padding(3)
                                        .overlay { if tint == option { Circle().strokeBorder(Color.accentColor, lineWidth: 2) } }
                                }
                                .buttonStyle(.plain)
                                .help(option.name)
                                .accessibilityLabel(option.name)
                                .accessibilityAddTraits(tint == option ? .isSelected : [])
                            }
                        }
                    }
                }
            } header: {
                Text("Strips")
            } footer: {
                Text("Semi Glass is dark glass that lets the background show through. Liquid Glass is the system's clear glass - an experiment, hard to read over bright windows.")
                    .foregroundStyle(.secondary)
            }
            Section {
                Picker("With several displays", selection: $display) {
                    Text("Outer edges").tag("outer")
                    Text("Main display").tag("main")
                }
                .pickerStyle(.segmented)
            } footer: {
                Text(display == "outer"
                     ? "The strips sit on the outermost left and right edges of all your displays, where the cursor stops."
                     : "The strips stay on the display with the menu bar. An edge shared with another display is easy to overshoot.")
                    .foregroundStyle(.secondary)
            }
            Section {
                Picker("Colours", selection: $palette) {
                    Text("Default").tag("default")
                    Text("Colour-blind friendly").tag("friendly")
                    Text("Custom").tag("custom")
                }
                .pickerStyle(.segmented)
                ForEach(Array(["Waiting for you", "Finished", "Stopped on an error", "Limit renewed"].enumerated()), id: \.offset) { index, name in
                    if palette == "custom" {
                        ColorPicker(localized(name), selection: customColor(index), supportsOpacity: false)
                    } else {
                        LabeledContent(localized(name)) {
                            Circle().fill(StatusColors.pick(index, palette: palette)).frame(width: 14, height: 14)
                        }
                    }
                }
                Toggle("Show the state as a symbol", isOn: $symbols)
            } header: {
                Text("State colours")
            } footer: {
                (Text("The error colour also marks limit and battery alerts, the finished colour also marks charging.") + Text(" With symbols on, an agent's logo turns into ? ✓ ✕ or ↻ while its state lasts.")).foregroundStyle(.secondary)
            }
            Section {
                Toggle("Show labels of simple controls", isOn: $controlLabels)
            } footer: {
                Text("The name next to a control you point at, such as \"Silent off\" or \"Keep awake on\". Labels with information - agent limits, batteries, the calendar, the playing track - always show.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section {
                Toggle("Haptic feedback", isOn: $haptics)
            } footer: {
                Text("A light tap on a Force Touch trackpad when a strip opens, the pointer moves to another icon, a card changes or a file lands. Agents: two taps when one asks, one when it finishes, three when it stops on an error - felt only if a finger rests on the trackpad at that moment. Mice feel nothing.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section {
                Toggle("Red wave on the strip", isOn: $alertWave)
            } header: {
                Text("Alerts")
            } footer: {
                HStack {
                    Spacer()
                    Button("Preview Alert", systemImage: "play.fill") { NotificationCenter.default.post(name: .previewAlert, object: nil) }
                        .disabled(!alertWave)
                }
            }
        }
    }

    private func customColor(_ index: Int) -> Binding<Color> {
        let key = StatusColors.customKeys[index]
        return Binding { Color(hex: custom[index]) } set: { UserDefaults.standard.set($0.hex, forKey: key) }
    }

    private var custom: [String] { [waiting, done, failed, renewed] }
}

// MARK: - About

private struct ClipboardPane: View {
    @AppStorage(Prefs.clipboard) private var clipboard = false
    @AppStorage(Prefs.plainCopies) private var plainCopies = false
    @AppStorage(Prefs.cleanLinks) private var cleanLinks = false
    @AppStorage(Prefs.notes) private var notes = false
    @AppStorage(Prefs.notesToApp) private var notesToApp = false
    @AppStorage(Prefs.notesAppTitle) private var notesAppTitle = "BsideNotch"
    @State private var query = ""
    private let history = ClipboardHistory.shared

    var body: some View {
        Form {
            Section {
                Toggle("Clipboard history with ⌘⇧V", isOn: $clipboard)
                    .onChange(of: clipboard) { history.apply() }
                Toggle("Quick notes with ⌘⇧1", isOn: $notes)
                    .onChange(of: notes) { history.apply() }
            } footer: {
                Text("Keeps the text and images you copy for 7 days, on this Mac only. ⌘⇧V shows the last 15: arrows pick, Return pastes, ⌘1-9 paste at once (⌘0 the last note), ⌘P pins the selected copy so it stays, right under the newest one, ⌘Return or ⌘-click marks several texts and Return pastes them one under another. Copies that password managers mark as secret are skipped. Pasting needs Accessibility; without it the item is only copied. ⌘⇧1 opens a field for a note: Return keeps it, Escape throws it away. Notes sit on their own tab under ⌘⇧V (Tab switches) and stay until you remove them.").foregroundStyle(.secondary)
            }
            Section {
                Toggle("Remove formatting from copied text", isOn: $plainCopies)
                    .onChange(of: plainCopies) { history.apply() }
                Toggle("Remove tracking from copied links", isOn: $cleanLinks)
                    .onChange(of: cleanLinks) { history.apply() }
            } header: {
                Text("Every copy")
            } footer: {
                Text("Works with a plain ⌘C and ⌘V, also with the history off. Without formatting, text loses its font, bold, links and tables. Links lose utm_…, fbclid, gclid and similar parts. Copies with a picture in them, files and secret copies are left as they are.").foregroundStyle(.secondary)
            }
            if plainCopies {
                AppListSection(key: Prefs.plainExcept, title: "Formatting kept in apps",
                               footer: "Text copied in one of these apps keeps its formatting - for apps where you move styled text or cells around, such as word processors and spreadsheets.")
            }
            if notes {
                Section {
                    Toggle("Also add quick notes to the Notes app", isOn: $notesToApp)
                    TextField("Note name", text: $notesAppTitle).disabled(!notesToApp)
                } footer: {
                    Text("Each quick note is also added at the end of the note with this name in the Notes app; the note is made when it is missing. macOS asks once whether BsideNotch may control Notes. Notes stay in BsideNotch as before.").foregroundStyle(.secondary)
                }
            }
            if notes || history.entries.contains(where: \.isNote) {
                Section("Notes") {
                    let kept = clipMatches(history.entries, query: "", limit: 200, notes: true)
                    if kept.isEmpty { Text("No notes yet - press ⌘⇧1 to write one").foregroundStyle(.secondary) }
                    ForEach(kept) { entry in
                        HStack {
                            ClipRow(entry: entry)
                            Text(entry.date, format: .relative(presentation: .named)).font(.caption).foregroundStyle(.secondary)
                            Button("Copy") { history.copy(entry) }
                            Button("Remove") { history.remove(entry) }
                        }
                    }
                }
            }
            Section {
                TextField("Search", text: $query)
                let found = clipMatches(history.entries, query: query, limit: 200, notes: false)
                if found.isEmpty {
                    Text(query.isEmpty ? "Nothing copied yet" : "No matches").foregroundStyle(.secondary)
                }
                ForEach(found) { entry in
                    HStack {
                        ClipRow(entry: entry)
                        Text(entry.date, format: .relative(presentation: .named)).font(.caption).foregroundStyle(.secondary)
                        Button("Copy") { history.copy(entry) }
                        Button("Remove") { history.remove(entry) }
                    }
                }
            } header: {
                HStack {
                    Text("Last 7 days")
                    Spacer()
                    Button("Clear History") { history.clear() }.disabled(!history.entries.contains { !$0.isNote })
                }
            }
        }
    }
}

private struct SnippetsPane: View {
    @State private var snippets = Demo.on ? Demo.snippets : decodeSnippets(Prefs.string(Prefs.snippets))
    @State private var trusted = AXIsProcessTrusted()

    var body: some View {
        Form {
            Section {
                ForEach($snippets) { $snippet in
                    HStack(alignment: .firstTextBaseline) {
                        TextField("Shortcut", text: $snippet.trigger, prompt: Text(verbatim: ":sig"))
                            .labelsHidden().frame(width: 110).autocorrectionDisabled()
                        TextField("Text", text: $snippet.text, prompt: Text("Text to type"), axis: .vertical)
                            .labelsHidden()
                        Button("Remove") { snippets.removeAll { $0.id == snippet.id } }
                    }
                }
                Button("Add Snippet") { snippets.append(Snippet()) }
                if !trusted {
                    Label("Needs Accessibility (System Settings > Privacy & Security)", systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.secondary)
                }
            } footer: {
                Text("Type a shortcut in any app and it is replaced by its text. To spot shortcuts BsideNotch watches the keys you type: it remembers only the last few characters and stores none of them. Password fields are never seen. Snippets are saved unencrypted, so do not keep passwords in them.").foregroundStyle(.secondary)
            }
        }
        .onChange(of: snippets) {
            // A shortcut longer than what the expander remembers could never match.
            for index in snippets.indices where snippets[index].trigger.count > snippetMemory {
                snippets[index].trigger = String(snippets[index].trigger.prefix(snippetMemory))
            }
            guard !Demo.on else { return }
            UserDefaults.standard.set(encodeSnippets(snippets), forKey: Prefs.snippets)
            SnippetExpander.shared.apply()
        }
        .onAppear { trusted = AXIsProcessTrusted() }
    }
}

private struct GitHubPane: View {
    @AppStorage(Prefs.github) private var on = false
    @AppStorage(Prefs.githubAuth) private var auth = "gh"
    @State private var token = ""
    @State private var saved = GitHubMonitor.savedToken != nil
    private var monitor: GitHubMonitor { .shared }

    var body: some View {
        Form {
            Section {
                Toggle("GitHub page on the right edge", isOn: $on)
                    .onChange(of: on) { monitor.apply() }
            } footer: {
                Text("A page with four icons: pull requests waiting for your review, your open pull requests, today's commits and your contributions. Hover one for the list, click it to open GitHub. Their order and pages are set in Right Edge.")
                    .foregroundStyle(.secondary)
            }
            Section {
                Picker("Sign in with", selection: $auth) {
                    Text("GitHub CLI").tag("gh")
                    Text("Access token").tag("token")
                }
                .pickerStyle(.segmented)
                .onChange(of: auth) { monitor.apply() }
                if auth == "token" {
                    HStack {
                        SecureField("Token", text: $token, prompt: Text(saved ? "Saved in the Keychain" : "ghp_… or github_pat_…"))
                            .onSubmit(save)
                        Button("Save", action: save).disabled(token.isEmpty)
                        if saved { Button("Remove") { token = ""; GitHubMonitor.save(token: ""); saved = false; monitor.apply() } }
                    }
                }
                LabeledContent("Account") {
                    if let login = monitor.summary?.login {
                        Label(login, systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                    } else {
                        Text(on ? monitor.problem ?? String(localized: "Checking…") : String(localized: "Turned off")).foregroundStyle(.secondary)
                    }
                }
            } header: {
                Text("Account")
            } footer: {
                (auth == "gh"
                 ? Text("Uses the account the gh command is signed in to; nothing to set up here. BsideNotch asks gh for its token each time it reads and does not store it.")
                 : Text("A classic token with the repo and read:user scopes, or a fine-grained one with read access to pull requests. It is kept in your Keychain and sent only to api.github.com."))
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func save() {
        guard !token.isEmpty else { return }
        GitHubMonitor.save(token: token)
        token = ""
        saved = true
        monitor.apply()
    }
}

private struct AboutPane: View {
    var body: some View {
        VStack(spacing: 14) {
            Spacer()
            MascotImage().frame(width: 180, height: 180)
                .shadow(color: .black.opacity(0.15), radius: 20, y: 10)
            Text("BsideNotch").font(.largeTitle.weight(.semibold))
            Text("Version \(appVersion)").foregroundStyle(.secondary)
            Text("A notch that lives on the side of your screen.").foregroundStyle(.secondary)
            Link(destination: URL(string: "https://github.com/boredmarcin/BsideNotch")!) {
                Label("Source code on GitHub", systemImage: "chevron.left.forwardslash.chevron.right")
            }
            .padding(.top, 6)
            Spacer()
            Text("Agent logos from Simple Icons (CC0). Trademarks belong to their owners.")
                .font(.caption).foregroundStyle(.tertiary)
        }
        .frame(maxWidth: .infinity)
        .padding(24)
    }
}

private struct RightEdgePane: View {
    @AppStorage(Prefs.rightEnabled) private var rightEnabled = true

    var body: some View {
        Form {
            Section {
                Toggle("Show the right strip", isOn: $rightEnabled)
            }
            Section {
                LayoutEditor(key: Prefs.rightLayout, defaults: Layouts.right, edge: "right")
            } header: {
                Text("Pages")
            } footer: {
                Text(LayoutEditor.hint).foregroundStyle(.secondary)
            }
        }
    }
}

private struct CalendarPane: View {
    @AppStorage(Prefs.calendar) private var calendar = true
    @AppStorage(Prefs.weather) private var weather = false
    @AppStorage(Prefs.weatherCity) private var weatherCity = ""

    var body: some View {
        Form {
            Section {
                Toggle("Calendar card", isOn: $calendar)
            } header: {
                Text("Calendar")
            } footer: {
                Text("A dot while you have events left today; hover it for the day, the next event and the time left to it. Click it to allow access or to open Calendar; from 10 minutes before a Meet, Zoom, Teams or Webex call until its end, a click joins the call. Google calendars show up once your Google account is added in System Settings > Internet Accounts.")
                    .foregroundStyle(.secondary)
            }
            Section {
                Toggle("Weather", isOn: $weather)
                    .onChange(of: weather) { WeatherMonitor.shared.apply() }
                if weather {
                    TextField("City", text: $weatherCity, prompt: Text("e.g. Warsaw"))
                        // Looked up once typing pauses, so no Return is needed.
                        .task(id: weatherCity) {
                            guard (try? await Task.sleep(for: .milliseconds(700))) != nil else { return }
                            WeatherMonitor.shared.apply()
                        }
                    LabeledContent("Now") {
                        if let now = WeatherMonitor.shared.now {
                            Label("\(Int(now.temperature.rounded()))°", systemImage: now.symbol).symbolRenderingMode(.multicolor)
                        } else {
                            Text(weatherCity.trimmingCharacters(in: .whitespaces).isEmpty ? String(localized: "Type a city") : WeatherMonitor.shared.missing ? String(localized: "City not found") : String(localized: "Checking…"))
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            } header: {
                Text("Weather")
            } footer: {
                Text("An icon of the sky on the strip; hover it for the temperature and today's high and low, click it to open Weather. The data comes from Open-Meteo; only the city name is sent.")
                    .foregroundStyle(.secondary)
            }
        }
    }
}

private struct FilesPane: View {
    @AppStorage(Prefs.fileTray) private var fileTray = true
    @AppStorage(Prefs.trayMinutes) private var trayMinutes = 30.0
    @AppStorage(Prefs.airDrop) private var airDrop = true

    var body: some View {
        Form {
            Section {
                Toggle("File tray", isOn: $fileTray)
                Picker("Keep files in the tray for", selection: $trayMinutes) {
                    Text("10 minutes").tag(10.0)
                    Text("30 minutes").tag(30.0)
                    Text("1 hour").tag(60.0)
                    Text("Until BsideNotch quits").tag(0.0)
                }
                .disabled(!fileTray)
            } header: {
                Text("Tray")
            } footer: {
                Text("Drag files to the right edge and drop them on the strip: they wait in a tray until you drag them out.").foregroundStyle(.secondary)
            }
            Section {
                Toggle("AirDrop", isOn: $airDrop)
            } header: {
                Text("AirDrop")
            } footer: {
                Text("Drag files to the left edge and drop them on the strip to send them with AirDrop.").foregroundStyle(.secondary)
            }
        }
    }
}

private struct ScreenshotsPane: View {
    @AppStorage(Prefs.screenshots) private var screenshots = false
    @AppStorage(Prefs.screenshotFolder) private var screenshotFolder = ""
    @AppStorage(Prefs.screenshotFreeze) private var screenshotFreeze = false
    @AppStorage(Prefs.screenshotMarks) private var screenshotMarks = true

    var body: some View {
        Form {
            Section {
                Toggle("Screenshot with ⌘⇧2", isOn: $screenshots)
                    .onChange(of: screenshots) { ScreenshotTool.shared.apply() }
                Toggle("Freeze the screen while selecting", isOn: $screenshotFreeze)
                    .onChange(of: screenshotFreeze) { if screenshotFreeze, !ScreenFreeze.allowed { CGRequestScreenCaptureAccess() } }
                    .disabled(!screenshots)
                Toggle("Mark up before taking the shot (arrows, boxes, blur)", isOn: $screenshotMarks)
                    .disabled(!screenshots || !screenshotFreeze)
                if screenshots, screenshotFreeze, !ScreenFreeze.allowed {
                    LabeledContent {
                        Button("Open System Settings") {
                            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!)
                        }
                    } label: {
                        Label("Needs Screen Recording - until it is allowed, the system picker is used", systemImage: "exclamationmark.triangle")
                            .foregroundStyle(.secondary)
                    }
                }
                LabeledContent("Save to") {
                    HStack(spacing: 8) {
                        Text(screenshotFolder.isEmpty ? String(localized: "\(ScreenshotTool.saveFolder.lastPathComponent) (as macOS)") : URL(fileURLWithPath: screenshotFolder).lastPathComponent)
                            .foregroundStyle(.secondary)
                            .help(ScreenshotTool.saveFolder.path)
                        Button("Choose…") {
                            let open = NSOpenPanel()
                            open.canChooseDirectories = true
                            open.canChooseFiles = false
                            open.canCreateDirectories = true
                            open.directoryURL = ScreenshotTool.saveFolder
                            open.prompt = String(localized: "Choose")
                            if open.runModal() == .OK, let url = open.url { screenshotFolder = url.path }
                        }
                        if !screenshotFolder.isEmpty {
                            Button("Reset") { screenshotFolder = "" }
                        }
                    }
                }
                .disabled(!screenshots)
            } header: {
                Text("Screenshots")
            } footer: {
                Text("Select an area, then pick Copy, Save or Copy Text (the text in the shot, read on this Mac) in the drawer at the right edge, or drag the shot out. Left alone, it is copied when the bar runs out; the x throws it away. Shots also wait in the tray. With the screen frozen, whatever is open - a slid-out strip, a menu - stays in the shot; Esc cancels.")
                    .foregroundStyle(.secondary)
            }
        }
    }
}

private struct SystemPane: View {
    @AppStorage(Prefs.cpuCard) private var cpu = false
    @AppStorage(Prefs.ramCard) private var ram = false
    @AppStorage(Prefs.netCard) private var net = false
    @AppStorage(Prefs.colorPicker) private var picker = false

    var body: some View {
        Form {
            Section {
                Toggle("Processor load", isOn: $cpu)
                Toggle("Memory in use", isOn: $ram)
                Toggle("Network speed", isOn: $net)
            } footer: {
                Text("Icons on the left strip with the figure under each (download speed for the network); hover one for the details. They are read only while the strip is open, every two seconds - nothing runs in the background.")
                    .foregroundStyle(.secondary)
            }
            Section {
                Toggle("Color picker", isOn: $picker)
            } footer: {
                Text("An eyedropper on the left strip: click it, then click anywhere on screen; the colour is copied as #RRGGBB. Hover it for the last five colours, click one to copy it again.")
                    .foregroundStyle(.secondary)
            }
        }
    }
}

/// Pomodoro lives on one edge at a time, or nowhere.
private struct PomodoroPane: View {
    @AppStorage(Prefs.pomodoroEdge) private var pomodoroEdge = "left"
    @AppStorage(Prefs.pomodoroMinutes) private var pomodoroMinutes = 25.0

    var body: some View {
        Form {
            Section {
                Picker("Timer on", selection: $pomodoroEdge) {
                    Text("Off").tag("off")
                    Text("Left edge").tag("left")
                    Text("Right edge").tag("right")
                }
                .pickerStyle(.segmented)
                Stepper("Session: \(Int(pomodoroMinutes)) min", value: $pomodoroMinutes, in: 5...90, step: 5)
                    .disabled(pomodoroEdge == "off")
            } footer: {
                Text("Click the timer to start or stop. The ring fills as the session runs; at the end the strip waves orange.")
                    .foregroundStyle(.secondary)
            }
        }
    }
}

/// The strip's pages side by side, like the strip itself: drag a module up or down, onto another page,
/// or onto "New page". Pages left empty disappear.
private struct LayoutEditor: View {
    static let hint: LocalizedStringKey = "Drag to change the order or move something to another page - on the strip you scroll between pages. The eye turns an item on or off."
    let defaults: [LayoutEntry]
    let edge: String   // "left" | "right"
    @AppStorage private var text: String
    @State private var target: Int?
    @State private var changes = 0   // counts settings changes, so the eyes follow switches flipped on other pages

    init(key: String, defaults: [LayoutEntry], edge: String) {
        self.defaults = defaults
        self.edge = edge
        _text = AppStorage(wrappedValue: "", key)
    }

    private func isOn(_ module: String) -> Bool { changes >= 0 && Prefs.moduleOn(module, edge: edge) }

    private var entries: [LayoutEntry] { parseLayout(text, defaults: defaults) }

    var body: some View {
        let pages = layoutPages(entries)
        VStack(alignment: .leading, spacing: 10) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 12) {
                    ForEach(Array(pages.enumerated()), id: \.offset) { index, modules in
                        page(index + 1, modules)
                    }
                    newPage(pages.count + 1)
                }
                .padding(.vertical, 4)
            }
            .onReceive(NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification).receive(on: RunLoop.main)) { _ in changes += 1 }
            if !text.isEmpty {
                Button("Restore Default Layout") { withAnimation(.spring(duration: 0.35)) { text = "" } }
                    .buttonStyle(.link)
            }
        }
    }

    private func page(_ number: Int, _ modules: [String]) -> some View {
        VStack(spacing: 6) {
            Text("Page \(number)").font(.caption.weight(.medium)).foregroundStyle(.secondary)
            VStack(spacing: 6) {
                ForEach(modules, id: \.self) { module in
                    chip(module)
                        .draggable(module)
                        .dropDestination(for: String.self) { items, _ in move(items, page: number, before: module) } isTargeted: { _ in }
                }
            }
            .padding(8)
            .frame(width: 160, alignment: .top)
            .frame(minHeight: 120, alignment: .top)
            .background(.black, in: .rect(cornerRadius: 16))
            .overlay { RoundedRectangle(cornerRadius: 16).stroke(.white.opacity(target == number ? 0.7 : 0), lineWidth: 2) }
            .dropDestination(for: String.self) { items, _ in move(items, page: number, before: nil) } isTargeted: { on in
                target = on ? number : (target == number ? nil : target)
            }
        }
    }

    private func newPage(_ number: Int) -> some View {
        VStack(spacing: 6) {
            Text("New page").font(.caption.weight(.medium)).foregroundStyle(.secondary)
            Image(systemName: "plus")
                .font(.title3)
                .foregroundStyle(.secondary)
                .frame(width: 160, height: 120)
                .background {
                    RoundedRectangle(cornerRadius: 16)
                        .strokeBorder(style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                        .foregroundStyle(target == number ? .primary : .tertiary)
                }
                .dropDestination(for: String.self) { items, _ in move(items, page: number, before: nil) } isTargeted: { on in
                    target = on ? number : (target == number ? nil : target)
                }
        }
    }

    private func chip(_ module: String) -> some View {
        let (id, symbol) = Self.info[module] ?? (module, "square")
        let name = localized(id)
        return HStack(spacing: 8) {
            Image(systemName: symbol).frame(width: 18)
            Text(name).font(.callout).lineLimit(1)
            Spacer(minLength: 0)
            Button {
                withAnimation(.spring(duration: 0.3)) { Prefs.setModule(module, edge: edge, on: !isOn(module)) }
            } label: {
                Image(systemName: isOn(module) ? "eye" : "eye.slash").font(.caption).contentTransition(.symbolEffect(.replace))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(isOn(module) ? String(localized: "Turn off \(name)") : String(localized: "Turn on \(name)"))
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(.white.opacity(0.12), in: Capsule())
        .opacity(isOn(module) ? 1 : 0.4)
        .help(isOn(module) ? name : String(localized: "\(name) - turned off"))
        .contentShape(Capsule())
    }

    private func move(_ items: [String], page: Int, before: String?) -> Bool {
        guard let module = items.first, entries.contains(where: { $0.module == module }) else { return false }
        withAnimation(.spring(duration: 0.35, bounce: 0.2)) { text = layoutText(moveModule(entries, module, toPage: page, before: before)) }
        target = nil
        return true
    }

    private static let info: [String: (String, String)] = [
        "privacy": ("Camera & mic", "video.fill"), "mirror": ("Mirror", "person.crop.circle"), "awake": ("Keep awake", "cup.and.heat.waves.fill"),
        "output": ("Audio output", "hifispeaker.2.fill"), "silent": ("Silent", "speaker.slash.fill"),
        "mic": ("Mic mute", "mic.slash.fill"), "pomodoro": ("Pomodoro", "timer"), "music": ("Music", "playpause.fill"), "batteries": ("Batteries", "battery.75percent"),
        "agents": ("AI agents", "sparkles"), "tray": ("File tray", "tray.full.fill"), "cpu": ("Processor", "cpu"), "ram": ("Memory", "memorychip"),
        "net": ("Network", "arrow.up.arrow.down"), "picker": ("Color picker", "eyedropper"),
        "calendar": ("Calendar", "calendar"), "weather": ("Weather", "cloud.sun.fill"),
        "ghReviews": ("Review requests", "eye"), "ghPulls": ("My pull requests", "arrow.triangle.pull"),
        "ghCommits": ("Commits today", "smallcircle.filled.circle"), "ghContributions": ("Contributions", "square.grid.3x3.fill"),
    ]
}
