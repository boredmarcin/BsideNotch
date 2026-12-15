import Charts
import CoreBluetooth
import ServiceManagement
import SwiftUI
import UniformTypeIdentifiers

extension Notification.Name {
    static let previewAlert = Notification.Name("BsideNotchPreviewAlert")
}

private enum Pane: String, CaseIterable, Identifiable {
    case general = "General", leftEdge = "Left Edge", rightEdge = "Right Edge", clipboard = "Clipboard", snippets = "Snippets", agents = "AI Agents", statistics = "Statistics", alerts = "Alerts", about = "About"
    var id: Self { self }
    var symbol: String {
        switch self {
        case .agents: "circle.circle"
        case .statistics: "chart.xyaxis.line"
        case .alerts: "exclamationmark.triangle"
        case .leftEdge: "rectangle.lefthalf.inset.filled"
        case .rightEdge: "rectangle.righthalf.inset.filled"
        case .clipboard: "doc.on.clipboard"
        case .snippets: "text.cursor"
        case .general: "gearshape"
        case .about: "info.circle"
        }
    }
    var tint: Color {
        switch self {
        case .agents: .indigo
        case .statistics: .teal
        case .alerts: .red
        case .leftEdge: .orange
        case .rightEdge: .purple
        case .clipboard: .green
        case .snippets: .pink
        case .general: .gray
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
                ForEach(Pane.allCases) { pane in
                    Label { Text(localized(pane.rawValue)) } icon: { PaneIcon(symbol: pane.symbol, tint: pane.tint) }
                        .tag(pane)
                }
            }
            .safeAreaInset(edge: .top) { SidebarHeader() }
            .navigationSplitViewColumnWidth(210)
            .toolbar(removing: .sidebarToggle)
        } detail: {
            Group {
                switch pane ?? .agents {
                case .agents: AgentsPane()
                case .statistics: StatisticsPane()
                case .alerts: AlertsPane()
                case .leftEdge: LeftEdgePane()
                case .rightEdge: RightEdgePane()
                case .clipboard: ClipboardPane()
                case .snippets: SnippetsPane()
                case .general: GeneralPane()
                case .about: AboutPane()
                }
            }
            .formStyle(.grouped)
            .navigationTitle(localized((pane ?? .agents).rawValue))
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
    @AppStorage(Prefs.statusPalette) private var palette = "default"
    @AppStorage(Prefs.statusSymbols) private var symbols = false
    @AppStorage(Prefs.colorWaiting) private var waiting = ""
    @AppStorage(Prefs.colorDone) private var done = ""
    @AppStorage(Prefs.colorFailed) private var failed = ""
    @AppStorage(Prefs.colorRenewed) private var renewed = ""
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
        }
    }

    private func customColor(_ index: Int) -> Binding<Color> {
        let key = StatusColors.customKeys[index]
        return Binding { Color(hex: custom[index]) } set: { UserDefaults.standard.set($0.hex, forKey: key) }
    }

    private var custom: [String] { [waiting, done, failed, renewed] }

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

private struct AlertsPane: View {
    @AppStorage(Prefs.limit5h) private var limit5h = 90.0
    @AppStorage(Prefs.limitWeek) private var limitWeek = 90.0
    @AppStorage(Prefs.batteryLow) private var batteryLow = defaultLowBattery
    @AppStorage(Prefs.useDeviceLevel) private var useDeviceLevel = true
    @AppStorage(Prefs.alertWave) private var alertWave = true
    @AppStorage(Prefs.announceConnect) private var announceConnect = true
    @AppStorage(Prefs.announceDisconnect) private var announceDisconnect = true

    var body: some View {
        Form {
            Section("AI agents") {
                PercentSlider(title: "5-hour limit alert at", value: $limit5h, range: 50...100)
                PercentSlider(title: "Weekly limit alert at", value: $limitWeek, range: 50...100)
            }
            Section("Batteries") {
                PercentSlider(title: "Low battery at", value: $batteryLow, range: 5...50)
                Toggle("Use the device's own warning level when it reports one", isOn: $useDeviceLevel)
            }
            Section {
                Toggle("Red wave on the strip", isOn: $alertWave)
                Toggle("Show when a device connects", isOn: $announceConnect)
                Toggle("Show when a device disconnects", isOn: $announceDisconnect)
            } header: {
                Text("Effects")
            } footer: {
                HStack {
                    Spacer()
                    Button("Preview Alert", systemImage: "play.fill") { NotificationCenter.default.post(name: .previewAlert, object: nil) }
                        .disabled(!alertWave)
                }
            }
        }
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
    @AppStorage(Prefs.replaceHUD) private var replaceHUD = true
    @AppStorage(Prefs.batteryCard) private var batteryCard = true
    @AppStorage(Prefs.musicCard) private var musicCard = true
    @AppStorage(Prefs.audioCard) private var audioCard = true
    @AppStorage(Prefs.hiddenDevices) private var hiddenDevices = ""
    @AppStorage(Prefs.leftEnabled) private var leftEnabled = true
    @AppStorage(Prefs.airDrop) private var airDrop = true
    @AppStorage(Prefs.pomodoroEdge) private var pomodoroEdge = "left"
    @AppStorage(Prefs.privacyGlow) private var privacyGlow = true
    @AppStorage(Prefs.mirror) private var mirror = true
    @State private var trusted = AXIsProcessTrusted()
    @State private var bluetooth = CBManager.authorization
    private var model: AppModel { .shared }

    var body: some View {
        Form {
            Section {
                Toggle("Show the left strip", isOn: $leftEnabled)
            }
            Section {
                LayoutEditor(key: Prefs.leftLayout, defaults: Layouts.left) { module in
                    switch module {
                    case "output": audioCard
                    case "music": musicCard
                    case "batteries": batteryCard
                    case "pomodoro": pomodoroEdge == "left"
                    case "privacy": privacyGlow
                    case "mirror": mirror
                    default: true
                    }
                }
            } header: {
                Text("Pages")
            } footer: {
                Text(LayoutEditor.hint).foregroundStyle(.secondary)
            }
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
            Section {
                Toggle("Show when the camera or a microphone is on", isOn: $privacyGlow)
                Toggle("Camera mirror", isOn: $mirror)
            } header: {
                Text("Camera")
            } footer: {
                Text("The left strip turns green while a camera is in use and orange for a microphone, like the dots in the menu bar. The mirror shows your camera while you hover its icon; the camera is off otherwise.").foregroundStyle(.secondary)
            }
            Section {
                Toggle("AirDrop", isOn: $airDrop)
            } header: {
                Text("Files")
            } footer: {
                Text("Drag files to the left edge and drop them on the strip to send them with AirDrop.").foregroundStyle(.secondary)
            }
            PomodoroSection(edge: "left")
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
        }
        .task {
            while !Task.isCancelled {
                trusted = AXIsProcessTrusted()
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
    @AppStorage(Prefs.stripPosition) private var position = "center"
    @AppStorage(Prefs.stripDisplay) private var display = "outer"
    @AppStorage(Prefs.checkUpdates) private var checkUpdates = true
    @AppStorage(Prefs.controlLabels) private var controlLabels = true
    @AppStorage(Prefs.excludedApps) private var excludedApps = ""
    @AppStorage(Prefs.stripStyle) private var stripStyle = "black"
    @AppStorage(Prefs.haptics) private var haptics = true
    @AppStorage(Prefs.agentHaptics) private var agentHaptics = true
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?

    var body: some View {
        Form {
            Section {
                Toggle("Open at login", isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { _, on in
                        do {
                            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                            loginError = nil
                        } catch {
                            loginError = error.localizedDescription
                            launchAtLogin = SMAppService.mainApp.status == .enabled
                        }
                    }
                if let loginError { Text(loginError).font(.caption).foregroundStyle(.red) }
            }
            Section {
                Toggle("Show labels of simple controls", isOn: $controlLabels)
            } footer: {
                Text("The name next to a control you point at, such as \"Silent off\" or \"Keep awake on\". Labels with information - agent limits, batteries, the calendar, the playing track - always show.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section {
                Toggle("Haptic feedback", isOn: $haptics)
                Toggle("Tap when an agent asks, finishes or fails", isOn: $agentHaptics).disabled(!haptics)
            } footer: {
                Text("A light tap on a Force Touch trackpad when a strip opens, the pointer moves to another icon, a card changes or a file lands. Agents: two taps when one asks, one when it finishes, three when it stops on an error - felt only if a finger rests on the trackpad at that moment. Mice feel nothing.")
                    .font(.caption).foregroundStyle(.secondary)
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
                ForEach(excluded, id: \.self) { id in
                    let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id)
                    LabeledContent {
                        Button("Remove") { excludedApps = excluded.filter { $0 != id }.joined(separator: "\n") }
                    } label: {
                        Label {
                            Text(url.map { FileManager.default.displayName(atPath: $0.path) } ?? id)
                        } icon: {
                            if let url { Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable().frame(width: 20, height: 20) }
                        }
                    }
                }
                Button("Add App…") { addExcludedApps() }
            } header: {
                Text("Hidden in apps")
            } footer: {
                Text("While one of these apps is in front, both strips stay hidden and the volume and brightness keys show the system display.")
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var excluded: [String] { Demo.on ? [] : excludedApps.split(separator: "\n").map(String.init) }

    private func addExcludedApps() {
        guard !Demo.on else { return }
        let open = NSOpenPanel()
        open.directoryURL = URL(fileURLWithPath: "/Applications")
        open.allowedContentTypes = [.application]
        open.allowsMultipleSelection = true
        open.prompt = String(localized: "Add")
        guard open.runModal() == .OK else { return }
        var list = excluded
        for id in open.urls.compactMap({ Bundle(url: $0)?.bundleIdentifier }) where !list.contains(id) { list.append(id) }
        excludedApps = list.joined(separator: "\n")
    }
}

// MARK: - About

private struct ClipboardPane: View {
    @AppStorage(Prefs.clipboard) private var clipboard = false
    @State private var query = ""
    private let history = ClipboardHistory.shared

    var body: some View {
        Form {
            Section {
                Toggle("Clipboard history with ⌘⇧V", isOn: $clipboard)
                    .onChange(of: clipboard) { history.apply() }
            } footer: {
                Text("Keeps the text and images you copy for 7 days, on this Mac only. ⌘⇧V shows the last 15: arrows pick, Return pastes, ⌘1-9 paste at once. Copies that password managers mark as secret are skipped. Pasting needs Accessibility; without it the item is only copied.").foregroundStyle(.secondary)
            }
            Section {
                TextField("Search", text: $query)
                let found = clipMatches(history.entries, query: query, limit: 200)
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
                    Button("Clear History") { history.clear() }.disabled(history.entries.isEmpty)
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
    @AppStorage(Prefs.calendar) private var calendar = true
    @AppStorage(Prefs.fileTray) private var fileTray = true
    @AppStorage(Prefs.trayMinutes) private var trayMinutes = 30.0
    @AppStorage(Prefs.pomodoroEdge) private var pomodoroEdge = "left"
    @AppStorage(Prefs.screenshots) private var screenshots = false
    @AppStorage(Prefs.screenshotFolder) private var screenshotFolder = ""
    @AppStorage(Prefs.screenshotFreeze) private var screenshotFreeze = false
    @AppStorage(Prefs.screenshotMarks) private var screenshotMarks = true

    var body: some View {
        Form {
            Section {
                Toggle("Show the right strip", isOn: $rightEnabled)
            } footer: {
                Text("AI agents and their limits are set up in AI Agents.").foregroundStyle(.secondary)
            }
            Section {
                LayoutEditor(key: Prefs.rightLayout, defaults: Layouts.right) { module in
                    switch module {
                    case "tray": fileTray
                    case "calendar": calendar
                    case "pomodoro": pomodoroEdge == "right"
                    default: true
                    }
                }
            } header: {
                Text("Pages")
            } footer: {
                Text(LayoutEditor.hint).foregroundStyle(.secondary)
            }
            Section {
                Toggle("Calendar card", isOn: $calendar)
            } header: {
                Text("Calendar")
            } footer: {
                Text("One scroll below the agents. A dot while you have events left today; hover it for the list. Click it to allow access or to open Calendar.")
                    .foregroundStyle(.secondary)
            }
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
                Text("Files")
            } footer: {
                Text("Drag files to the right edge and drop them on the strip: they wait in a tray until you drag them out.").foregroundStyle(.secondary)
            }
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
                Text("Select an area, then pick Copy or Save in the drawer at the right edge, or drag the shot out. Left alone, it is copied when the bar runs out; the x throws it away. Shots also wait in the tray. With the screen frozen, whatever is open - a slid-out strip, a menu - stays in the shot; Esc cancels.")
                    .foregroundStyle(.secondary)
            }
            PomodoroSection(edge: "right")
        }
    }
}

/// Pomodoro lives on one edge: turning it on here moves it from the other one.
private struct PomodoroSection: View {
    let edge: String
    @AppStorage(Prefs.pomodoroEdge) private var pomodoroEdge = "left"
    @AppStorage(Prefs.pomodoroMinutes) private var pomodoroMinutes = 25.0

    var body: some View {
        Section {
            Toggle("Pomodoro on this edge", isOn: Binding { pomodoroEdge == edge } set: { pomodoroEdge = $0 ? edge : "off" })
            if pomodoroEdge == edge {
                Stepper("Session: \(Int(pomodoroMinutes)) min", value: $pomodoroMinutes, in: 5...90, step: 5)
            }
        } header: {
            Text("Pomodoro")
        } footer: {
            Text(pomodoroEdge != edge && pomodoroEdge != "off"
                 ? "Now on the other edge - turning it on here moves it."
                 : "Click the timer to start or stop. The ring fills as the session runs; at the end the strip waves orange.")
                .foregroundStyle(.secondary)
        }
    }
}

/// The strip's pages side by side, like the strip itself: drag a module up or down, onto another page,
/// or onto "New page". Pages left empty disappear.
private struct LayoutEditor: View {
    static let hint: LocalizedStringKey = "Drag to change the order or move something to another page - on the strip you scroll between pages. Faded items are turned off below."
    let defaults: [LayoutEntry]
    let isOn: (String) -> Bool
    @AppStorage private var text: String
    @State private var target: Int?

    init(key: String, defaults: [LayoutEntry], isOn: @escaping (String) -> Bool) {
        self.defaults = defaults
        self.isOn = isOn
        _text = AppStorage(wrappedValue: "", key)
    }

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
        "agents": ("AI agents", "sparkles"), "tray": ("File tray", "tray.full.fill"), "calendar": ("Calendar", "calendar"),
    ]
}
