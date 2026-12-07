import SwiftUI

@Observable final class BumpState {
    var expanded = false
}

struct BumpItem: Identifiable {
    let id: String
    let symbol: String?   // SF Symbol; nil = agent ring with initials
    let initials: String
}

extension BumpItem {
    // shortcut: placeholder items, real controls in stage 2 and real agents in stage 5.
    static let controls = [
        BumpItem(id: "Volume", symbol: "speaker.wave.2.fill", initials: ""),
        BumpItem(id: "Brightness", symbol: "sun.max.fill", initials: ""),
        BumpItem(id: "Now Playing", symbol: "play.fill", initials: ""),
        BumpItem(id: "Focus", symbol: "moon.fill", initials: ""),
    ]
    static let agents = [
        BumpItem(id: "Claude Code", symbol: nil, initials: "Cl"),
        BumpItem(id: "Codex", symbol: nil, initials: "Cx"),
        BumpItem(id: "Gemini CLI", symbol: nil, initials: "Ge"),
        BumpItem(id: "Cursor", symbol: nil, initials: "Cu"),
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

    static func stripSize(count: Int) -> CGSize {
        let n = CGFloat(count)
        return CGSize(width: stripWidth, height: n * itemSize + (n - 1) * spacing + 2 * (taper + 4))
    }
    static func panelSize(count: Int) -> CGSize {
        CGSize(width: stripWidth + bubbleRoom, height: stripSize(count: count).height)
    }

    let edge: Edge
    let items: [BumpItem]
    let state: BumpState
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
                    .accessibilityLabel(item.id)
            }
        }
        .opacity(state.expanded ? 1 : 0)
        .frame(width: state.expanded ? Self.stripWidth : Self.collapsedWidth,
               height: Self.stripSize(count: items.count).height)
        .clipped()
        .foregroundStyle(.white)
        .background(.black, in: SideNotchShape(edge: edge, taper: Self.taper))
        .contextMenu { Button("Quit BsideNotch") { NSApp.terminate(nil) } }
    }

    @ViewBuilder private func icon(_ item: BumpItem) -> some View {
        if let symbol = item.symbol {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .medium))
        } else {
            ZStack {
                Circle().stroke(.white.opacity(0.3), lineWidth: 2)
                Text(item.initials).font(.system(size: 10, weight: .semibold))
            }
            .padding(2)
        }
    }

    /// Label next to the hovered icon, shifted to that icon's row.
    @ViewBuilder private var bubble: some View {
        if let index = items.firstIndex(where: { $0.id == hovered }) {
            let middle = CGFloat(items.count - 1) / 2
            Text(items[index].id)
                .font(.callout)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .foregroundStyle(.white)
                .background(.black, in: Capsule())
                .offset(y: (CGFloat(index) - middle) * (Self.itemSize + Self.spacing))
                .transition(.opacity)
        }
    }
}
