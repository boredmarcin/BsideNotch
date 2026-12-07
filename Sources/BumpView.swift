import SwiftUI

/// Level shown by the hardware-key HUD.
struct HUD: Equatable {
    var symbol: String
    var level: Float
}

@Observable final class BumpState {
    var expanded = false
    var hud: HUD?
    var active: Set<String> = []   // ids of toggles that are on
    var usage: [String: [UsageWindow]] = [:]   // agent id -> windows, first one drives the ring
}

struct BumpItem: Identifiable {
    let id: String
    var symbol: String?   // SF Symbol; nil = agent ring with initials
    var activeSymbol: String? = nil   // set = toggle, shown when on
    var initials = ""
    var logo: String? = nil   // asset name, drawn inside the agent ring instead of initials
    var logoStyle: AnyShapeStyle = AnyShapeStyle(.white)
}

extension BumpItem {
    static let silent = "Silent"
    static let controls = [
        BumpItem(id: silent, symbol: "speaker.wave.2.fill", activeSymbol: "speaker.slash.fill"),
    ]
    // shortcut: Gemini CLI and Cursor have no usage source yet (stage 6), they stay dimmed.
    static let agents = [
        BumpItem(id: "Claude Code", symbol: nil, initials: "Cl", logo: "logo-claude",
                 logoStyle: AnyShapeStyle(Color(red: 0.85, green: 0.47, blue: 0.34))),
        BumpItem(id: "Codex", symbol: nil, initials: "Cx", logo: "logo-openai"),
        BumpItem(id: "Gemini CLI", symbol: nil, initials: "Ge", logo: "logo-googlegemini",
                 logoStyle: AnyShapeStyle(LinearGradient(colors: [Color(red: 0.26, green: 0.52, blue: 0.96), Color(red: 0.61, green: 0.45, blue: 0.80), Color(red: 0.85, green: 0.40, blue: 0.47)],
                                                         startPoint: .bottomLeading, endPoint: .topTrailing))),
        BumpItem(id: "Cursor", symbol: nil, initials: "Cu", logo: "logo-cursor"),
    ]
}

/// Strip glued to a screen edge whose ends blend into the edge with S-curves (no corners).
struct SideNotchShape: Shape {
    let edge: Edge
    let taper: CGFloat

    func path(in rect: CGRect) -> Path {
        let w = rect.width, h = rect.height, t = min(taper, h / 2)
        var p = Path()
        p.move(to: CGPoint(x: 0, y: 0))
        p.addCurve(to: CGPoint(x: w, y: t), control1: CGPoint(x: 0, y: t / 2), control2: CGPoint(x: w, y: t / 2))
        p.addLine(to: CGPoint(x: w, y: h - t))
        p.addCurve(to: CGPoint(x: 0, y: h), control1: CGPoint(x: w, y: h - t / 2), control2: CGPoint(x: 0, y: h - t / 2))
        p.closeSubpath()
        // Drawn for the left edge; mirrored for the right one.
        let flip = edge == .left ? CGAffineTransform.identity : CGAffineTransform(a: -1, b: 0, c: 0, d: 1, tx: w, ty: 0)
        return p.applying(flip).offsetBy(dx: rect.minX, dy: rect.minY)
    }
}

struct BumpView: View {
    static let stripWidth: CGFloat = 38
    static let collapsedWidth: CGFloat = 1
    static let itemSize: CGFloat = 28
    static let spacing: CGFloat = 10
    static let taper: CGFloat = 64
    static let bubbleRoom: CGFloat = 220
    static let minContentHeight: CGFloat = 120

    static func stripSize(count: Int) -> CGSize {
        let n = CGFloat(count)
        let content = max(n * itemSize + (n - 1) * spacing, minContentHeight)
        return CGSize(width: stripWidth, height: content + 2 * (taper + 4))
    }
    static func panelSize(count: Int) -> CGSize {
        CGSize(width: stripWidth + bubbleRoom, height: stripSize(count: count).height)
    }

    let edge: Edge
    let items: [BumpItem]
    let state: BumpState
    var onTap: (String) -> Void = { _ in }
    @State private var hovered: String?

    private var alignment: Alignment { edge == .left ? .leading : .trailing }

    var body: some View {
        HStack(spacing: 8) {
            if edge == .right { bubble }
            strip
            if edge == .left { bubble }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: alignment)
        .onChange(of: state.expanded) { if !state.expanded { hovered = nil } }
    }

    private var strip: some View {
        let open = state.expanded || state.hud != nil
        return ZStack {
            if state.expanded { icons } else if let hud = state.hud { hudView(hud) }
        }
        .frame(width: open ? Self.stripWidth : Self.collapsedWidth,
               height: Self.stripSize(count: items.count).height)
        .clipped()
        .foregroundStyle(.white)
        .background(.black, in: SideNotchShape(edge: edge, taper: Self.taper))
        .contextMenu { Button("Quit BsideNotch") { NSApp.terminate(nil) } }
    }

    /// Vertical level bar filled from the bottom, symbol underneath.
    private func hudView(_ hud: HUD) -> some View {
        VStack(spacing: 8) {
            Capsule()
                .fill(.white.opacity(0.2))
                .overlay(alignment: .bottom) {
                    GeometryReader { g in
                        Capsule().fill(.white)
                            .frame(height: g.size.height * CGFloat(hud.level))
                            .frame(maxHeight: .infinity, alignment: .bottom)
                    }
                }
                .frame(width: 4)
            Image(systemName: hud.symbol)
                .font(.system(size: 10, weight: .semibold))
                .frame(height: 12)
        }
        .frame(height: Self.minContentHeight)
        .accessibilityElement()
        .accessibilityLabel("\(Int(hud.level * 100))%")
    }

    private var icons: some View {
        VStack(spacing: Self.spacing) {
            ForEach(items) { item in
                icon(item)
                    .frame(width: Self.itemSize, height: Self.itemSize)
                    .contentShape(Rectangle())
                    .onHover { inside in
                        withAnimation(.easeOut(duration: 0.15)) {
                            if inside { hovered = item.id } else if hovered == item.id { hovered = nil }
                        }
                    }
                    .onTapGesture { onTap(item.id) }
                    .accessibilityLabel(label(item))
                    .accessibilityAddTraits(item.activeSymbol == nil ? [] : .isButton)
            }
        }
    }

    @ViewBuilder private func icon(_ item: BumpItem) -> some View {
        if let symbol = item.symbol {
            Image(systemName: state.active.contains(item.id) ? item.activeSymbol ?? symbol : symbol)
                .font(.system(size: 13, weight: .medium))
        } else {
            let ring = state.usage[item.id]?.first
            ZStack {
                Circle().stroke(.white.opacity(0.25), lineWidth: 2)
                Circle()
                    .trim(from: 0, to: min(1, (ring?.percent ?? 0) / 100))
                    .stroke(.white, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                if let logo = item.logo {
                    Image(logo)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 13, height: 13)
                        .foregroundStyle(item.logoStyle)
                } else {
                    Text(item.initials).font(.system(size: 10, weight: .semibold))
                }
            }
            .padding(2)
            .opacity(ring == nil ? 0.4 : 1)
        }
    }

    private func label(_ item: BumpItem) -> String {
        if item.symbol == nil {
            guard let windows = state.usage[item.id] else { return "\(item.id)\nNo data" }
            return ([item.id] + windows.map { w in
                "\(w.label)  \(Int(w.percent.rounded()))%" + (w.resetsAt.map { " · resets \(resetText($0))" } ?? "")
            }).joined(separator: "\n")
        }
        guard item.activeSymbol != nil else { return item.id }
        return "\(item.id) \(state.active.contains(item.id) ? "on" : "off")"
    }

    private func resetText(_ date: Date) -> String {
        date.timeIntervalSinceNow < 86_400
            ? date.formatted(.dateTime.hour().minute())
            : date.formatted(.dateTime.weekday(.abbreviated).hour().minute())
    }

    /// Label next to the hovered icon, shifted to that icon's row.
    @ViewBuilder private var bubble: some View {
        if let index = items.firstIndex(where: { $0.id == hovered }) {
            let middle = CGFloat(items.count - 1) / 2
            Text(label(items[index]))
                .font(.callout.monospacedDigit())
                .fixedSize()
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .foregroundStyle(.white)
                .background(.black, in: RoundedRectangle(cornerRadius: 14))
                .offset(y: (CGFloat(index) - middle) * (Self.itemSize + Self.spacing))
                .transition(.opacity)
        }
    }
}
