import SwiftUI

/// Window shown from the menu bar icon: agent limits as progress bars with status, sessions and today's tokens,
/// device batteries as rings, Settings and Quit.
struct MenuBarView: View {
    var close: () -> Void = {}
    var arrowX: CGFloat = 160   // where the arrow on the top edge points, from the leading edge
    @Environment(\.openSettings) private var openSettings
    @AppStorage(Prefs.hiddenAgents) private var hiddenAgents = ""
    @AppStorage(Prefs.limit5h) private var limit5h = 90.0
    @AppStorage(Prefs.limitWeek) private var limitWeek = 90.0
    private var model: AppModel { .shared }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            TimelineView(.periodic(from: .now, by: 30)) { context in
                VStack(alignment: .leading, spacing: 16) {
                    ForEach(agents) { item in
                        AgentLimits(item: item, windows: model.usage[item.id] ?? [], now: context.date,
                                    limit5h: limit5h, limitWeek: limitWeek,
                                    status: model.agentStatus[item.id], sessions: model.agentSessions[item.id],
                                    today: model.tokens.map { all in
                                        let key = dayKey(context.date)
                                        return all.filter { $0.agent == item.id && $0.day == key }
                                    })
                    }
                }
            }
            if !model.batteries.isEmpty {
                Divider()
                HStack(alignment: .top, spacing: 6) {
                    ForEach(model.batteries, id: \.name) { BatteryRing(battery: $0) }
                }
                .frame(maxWidth: .infinity)
            }
            if let update = model.update {
                Divider()
                HStack {
                    Label("Update available - \(update.version)", systemImage: "arrow.down.circle.fill")
                        .foregroundStyle(.tint)
                    Spacer()
                    Button("Download") {
                        close()
                        NSWorkspace.shared.open(update.page)
                    }
                    .buttonStyle(MenuRowButtonStyle())
                }
            }
            Divider()
            HStack {
                Button("Settings…", systemImage: "gearshape") {
                    close()
                    NSApp.activate()
                    openSettings()
                }
                .keyboardShortcut(",")
                Spacer()
                Button("Quit", systemImage: "power") { NSApp.terminate(nil) }.keyboardShortcut("q")
            }
            .buttonStyle(MenuRowButtonStyle())
        }
        .padding(16)
        .frame(width: 320)
        .padding(.top, MenuBarShape.arrow)
        .glassEffect(.regular, in: MenuBarShape(arrowX: arrowX))
    }

    private var agents: [BumpItem] {
        let hidden = hiddenAgents.split(separator: "\n").map(String.init)
        return Prefs.agentOrderList.filter { !hidden.contains($0) }
            .compactMap { id in BumpItem.agents.first { $0.id == id } }
    }
}

/// Rounded panel with a small arrow on its top edge, pointing at the menu bar icon.
struct MenuBarShape: Shape {
    static let arrow: CGFloat = 8
    var arrowX: CGFloat

    func path(in rect: CGRect) -> Path {
        let radius: CGFloat = 16, half: CGFloat = 9
        let top = rect.minY + Self.arrow
        let x = min(max(arrowX, rect.minX + radius + half), rect.maxX - radius - half)
        var path = Path(roundedRect: CGRect(x: rect.minX, y: top, width: rect.width, height: rect.height - Self.arrow),
                        cornerRadius: radius, style: .continuous)
        var tip = Path()
        tip.move(to: CGPoint(x: x - half, y: top + 0.5))
        tip.addLine(to: CGPoint(x: x - 1.5, y: rect.minY + 1.5))
        tip.addQuadCurve(to: CGPoint(x: x + 1.5, y: rect.minY + 1.5), control: CGPoint(x: x, y: rect.minY))
        tip.addLine(to: CGPoint(x: x + half, y: top + 0.5))
        tip.closeSubpath()
        path = path.union(tip)
        return path
    }
}

/// Agent logo and name, then one bar per limit window with its share and time to reset.
private struct AgentLimits: View {
    let item: BumpItem
    let windows: [UsageWindow]
    let now: Date
    let limit5h: Double
    let limitWeek: Double
    var status: AgentStatus? = nil
    var sessions: String? = nil
    var today: [TokenEntry]? = nil   // nil while the logs are still being counted

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 8) {
                if let logo = item.logo {
                    Image(logo).resizable().renderingMode(.template).scaledToFit()
                        .foregroundStyle(tint).frame(width: 16, height: 16)
                }
                Text(item.id).font(.headline)
                if let status {
                    Spacer()
                    HStack(spacing: 5) {
                        Circle().fill(status.color).frame(width: 7, height: 7)
                        Text(status.text).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            if let sessions {
                Text(sessions).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.tail).padding(.leading, 24)
            }
            if windows.isEmpty {
                Text("No data yet").font(.caption).foregroundStyle(.secondary).padding(.leading, 24)
            }
            ForEach(windows, id: \.label) { w in
                let near = w.percent >= (w.label == "Week" ? limitWeek : limit5h)
                HStack(spacing: 10) {
                    Text(w.label == "Week" ? "W" : w.label)
                        .font(.caption.weight(.medium)).foregroundStyle(.secondary)
                        .frame(width: 18, alignment: .leading)
                    LimitBar(percent: w.percent, style: near ? AnyShapeStyle(.red) : tint)
                    Text("\(Int(w.percent.rounded()))%")
                        .font(.callout.monospacedDigit().weight(.medium))
                        .foregroundStyle(near ? AnyShapeStyle(.red) : AnyShapeStyle(.primary))
                        .frame(width: 38, alignment: .trailing)
                        .contentTransition(.numericText(value: w.percent))
                    Label(resetText(w.resetsAt), systemImage: "arrow.clockwise")
                        .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                        .labelStyle(.titleAndIcon)
                        .frame(width: 78, alignment: .leading)
                }
                .padding(.leading, 24)
            }
            if let today, !today.isEmpty {
                let total = today.reduce(into: TokenCount()) { $0.add($1.count) }
                let count = Set(today.map(\.session)).count
                Text("Today  \(total.cost.formatted(.currency(code: "USD").precision(.fractionLength(total.cost < 10 ? 2 : 0)))) · \(total.total.formatted(.number.notation(.compactName))) tokens · \(count) \(count == 1 ? "session" : "sessions")")
                    .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    .padding(.leading, 24)
            }
        }
        .animation(.spring(duration: 0.5), value: windows)
    }

    /// Codex's brand colour is black, so it follows the text colour instead.
    private var tint: AnyShapeStyle { item.id == "Codex" ? AnyShapeStyle(.primary) : item.logoStyle }

    private func resetText(_ date: Date?) -> String {
        guard let date else { return "-" }
        let left = date.timeIntervalSince(now)
        if left <= 0 { return "now" }
        if left < 3600 { return "\(Int(left / 60))m" }
        if left < 86400 { return "\(Int(left / 3600))h \(Int(left.truncatingRemainder(dividingBy: 3600) / 60))m" }
        return date.formatted(.dateTime.weekday(.abbreviated).hour().minute())
    }
}

private struct LimitBar: View {
    let percent: Double
    let style: AnyShapeStyle

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(.quaternary)
                Capsule().fill(style).frame(width: max(5, geo.size.width * min(percent, 100) / 100))
            }
        }
        .frame(height: 5)
    }
}

/// Battery as a ring with the device symbol inside, like the battery widget.
private struct BatteryRing: View {
    let battery: DeviceBattery

    var body: some View {
        VStack(spacing: 5) {
            ZStack {
                Circle().stroke(.quaternary, lineWidth: 3)
                Circle()
                    .trim(from: 0, to: battery.percent / 100)
                    .stroke(battery.low ? Color.red : battery.charging ? Color.green : Color.primary,
                            style: StrokeStyle(lineWidth: 3, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Image(systemName: battery.symbol).font(.system(size: 15))
                if battery.charging {
                    Image(systemName: "bolt.fill").font(.system(size: 9)).foregroundStyle(.green)
                        .offset(y: 17)
                }
            }
            .frame(width: 42, height: 42)
            Text("\(Int(battery.percent))%").font(.caption.monospacedDigit().weight(.medium))
            Text(shortName).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
        }
        .frame(width: 66)
        .help(battery.name)
    }

    /// "Magic Trackpad (Marcin)" -> "Trackpad", "AirPods Max (Marcin)" -> "AirPods Max".
    private var shortName: String {
        let base = battery.name.components(separatedBy: " (").first ?? battery.name
        return base.replacingOccurrences(of: "Magic ", with: "")
    }
}

let menuBarIcon = makeMenuBarIcon(dot: false)
let menuBarIconUpdate = makeMenuBarIcon(dot: true)

/// Template menu bar icon: a screen outline with the side strip and its two rings; `dot` marks an update.
private func makeMenuBarIcon(dot: Bool) -> NSImage {
    let image = NSImage(size: NSSize(width: dot ? 24 : 20, height: 16), flipped: false) { _ in
        let rect = CGRect(x: 0, y: 0, width: 20, height: 16)
        NSColor.black.set()
        let screen = NSBezierPath(roundedRect: rect.insetBy(dx: 1, dy: 1.5), xRadius: 3, yRadius: 3)
        screen.lineWidth = 1.4
        screen.stroke()
        let strip = SideNotchShape(edge: .right, taper: 4).path(in: CGRect(x: 12, y: 1.5, width: 6.5, height: 13))
        NSBezierPath(cgPath: strip.cgPath).fill()
        NSGraphicsContext.current?.compositingOperation = .clear
        for y in [5.2, 10.8] {
            let ring = NSBezierPath(ovalIn: CGRect(x: 13.3, y: y - 1.9, width: 3.8, height: 3.8))
            ring.lineWidth = 1.1
            ring.stroke()
        }
        NSGraphicsContext.current?.compositingOperation = .sourceOver
        if dot { NSBezierPath(ovalIn: CGRect(x: 19.5, y: 11, width: 4.5, height: 4.5)).fill() }
        return true
    }
    image.isTemplate = true
    return image
}

/// Footer button: secondary text, a soft highlight and full colour under the pointer, like menu items.
struct MenuRowButtonStyle: ButtonStyle {
    @State private var hovering = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(hovering ? .primary : .secondary)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(.primary.opacity(configuration.isPressed ? 0.15 : hovering ? 0.08 : 0), in: .rect(cornerRadius: 6))
            .contentShape(.rect)
            .onHover { hovering = $0 }
            .animation(.easeOut(duration: 0.15), value: hovering)
    }
}
