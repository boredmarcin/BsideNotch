import SwiftUI

/// Window shown from the menu bar icon: agent usage, device batteries, Settings and Quit.
struct MenuBarView: View {
    @Environment(\.openSettings) private var openSettings
    private var model: AppModel { .shared }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                MascotImage().frame(width: 26, height: 26)
                Text("BsideNotch").font(.headline)
            }
            VStack(spacing: 8) {
                ForEach(Prefs.agentOrderList.filter { !Prefs.list(Prefs.hiddenAgents).contains($0) }, id: \.self) { id in
                    if let item = BumpItem.agents.first(where: { $0.id == id }) {
                        HStack(spacing: 10) {
                            AgentLogo(item: item, percent: model.usage[id]?.first?.percent, size: 26)
                            Text(id)
                            Spacer()
                            Text(summary(model.usage[id])).monospacedDigit().foregroundStyle(.secondary)
                        }
                    }
                }
            }
            if !model.batteries.isEmpty {
                Divider()
                VStack(spacing: 6) {
                    ForEach(model.batteries, id: \.name) { b in
                        HStack(spacing: 10) {
                            Image(systemName: b.symbol).frame(width: 26)
                            Text(b.name).lineLimit(1)
                            Spacer()
                            if b.charging { Image(systemName: "bolt.fill").foregroundStyle(.green).font(.caption) }
                            Text("\(Int(b.percent))%").monospacedDigit().foregroundStyle(b.low ? .red : .secondary)
                        }
                    }
                }
            }
            Divider()
            HStack {
                Button("Settings…") {
                    NSApp.activate()
                    openSettings()
                }
                .keyboardShortcut(",")
                Spacer()
                Button("Quit") { NSApp.terminate(nil) }.keyboardShortcut("q")
            }
        }
        .padding(14)
        .frame(width: 300)
    }

    private func summary(_ windows: [UsageWindow]?) -> String {
        guard let windows, !windows.isEmpty else { return "-" }
        return windows.map { "\($0.label == "Week" ? "W" : $0.label) \(Int($0.percent.rounded()))%" }.joined(separator: "  ")
    }
}

/// Template menu bar icon: a screen outline with the side strip and its two rings.
let menuBarIcon: NSImage = {
    let image = NSImage(size: NSSize(width: 20, height: 16), flipped: false) { rect in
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
        return true
    }
    image.isTemplate = true
    return image
}()
