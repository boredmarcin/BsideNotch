import QuickLookThumbnailing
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
    var usage: [String: [UsageWindow]] = [:]   // ring items: id -> windows, the first one drives the ring
    var cards: [[BumpItem]] = [[]]
    var card = 0
    var cardStep = 1   // +1 when the last switch went forward, drives the slide direction
    var low: Set<String> = []   // ring items drawn in red
    var charging: Set<String> = []   // battery rings drawn in green with a green outline
    var alert = false           // red waves: low battery or an agent near its limit
    var event: BumpEvent?       // short announcement, e.g. a device that just connected
    var hovered: String?        // item under the cursor, set by EdgeController from mouse moves
    var greeting = false        // launch glow, shown once when the app starts
    var approach: CGFloat = 0   // 0...1 as the cursor nears the collapsed strip
    var waiting = false         // an agent waits for a decision: blue glow
    var flash: StripGlowStyle?  // one-off signal, e.g. an agent finished: green waves, then a green hairline
    var agentSessions: [String: String] = [:]   // agent -> "2 sessions: a, b" for the bubble
    var nowPlaying: String?   // "Artist - Title" under the music controls' labels
    var agentStatus: [String: AgentStatus] = [:]   // outline around an agent's logo on the open strip
    var drawer: [BumpItem] = []      // side drawer next to its owner icon (empty = closed)
    var drawerOwner: String?          // icon the drawer grows from (audio output, tray)
    var dropTargeted = false          // a file is dragged over the strip
    var drawerHovered: String?

    /// Red limit / battery alert first, then an agent waiting, then a finished signal.
    var steady: Color?   // calm hairline colour while something lasts (camera green, microphone orange)

    var glow: StripGlowStyle? {
        if alert { return StripGlowStyle(color: .red) }
        if waiting { return StripGlowStyle(color: .blue) }
        if let flash { return flash }
        return steady.map { StripGlowStyle(color: $0, start: .distantPast, waves: 0, base: 0.9) }
    }

    var items: [BumpItem] { cards[min(card, cards.count - 1)] }
}

enum AgentStatus: Equatable {
    case waiting, done, failed, renewed
    var color: Color { switch self { case .waiting: .blue; case .done: .green; case .failed: .red; case .renewed: .yellow } }
    var text: String {
        switch self {
        case .waiting: "Waiting for you"
        case .done: "Finished"
        case .failed: "Stopped on an error"
        case .renewed: "Limit renewed"
        }
    }
}

struct BumpEvent {
    let id = UUID()
    var item: BumpItem
    var text: String
    var leaving = false   // disconnect: dimmed icon spinning the other way
}

struct BumpItem: Identifiable {
    let id: String
    var symbol: String? = nil         // SF Symbol
    var activeSymbol: String? = nil   // set = toggle, shown when on
    var logo: String? = nil           // asset name, preferred over the symbol
    var logoStyle = AnyShapeStyle(.white)
    var ring = false                  // progress ring from `BumpState.usage`
    var title: String? = nil          // bubble text when the id is not readable
    var choice = false                // one of several (audio outputs): dimmed unless active
    var dot = false                   // small dot at the icon's corner (e.g. events left today)
    var file: URL? = nil              // file in the tray: its Finder icon, draggable out
}

extension BumpItem {
    static let silent = "Silent"
    static let calendar = "Calendar"
    static let awake = "Keep awake"
    static let mirror = "Mirror"
    static let pomodoro = "Pomodoro"
    static let tray = "Tray"
    static let output = "Output"
    static let controls = [
        BumpItem(id: silent, symbol: "speaker.wave.2.fill", activeSymbol: "speaker.slash.fill"),
    ]
    static let music = [
        BumpItem(id: "Previous", symbol: "backward.fill"),
        BumpItem(id: "Play / Pause", symbol: "playpause.fill"),
        BumpItem(id: "Next", symbol: "forward.fill"),
    ]
    static let agents = [
        BumpItem(id: "Claude Code", logo: "logo-claude", logoStyle: AnyShapeStyle(Color(red: 0.85, green: 0.47, blue: 0.34)), ring: true),
        BumpItem(id: "Codex", logo: "logo-openai", ring: true),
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
    static let bubbleRoom: CGFloat = 420   // drawer + bubble; clicks outside the strip and drawer pass through
    static let drawerPad: CGFloat = 10
    static let previewSize: CGFloat = 64   // hovered tray file
    static let mirrorSize: CGFloat = 140
    static let fillet: CGFloat = 8
    static let minContentHeight: CGFloat = 120
    static let maxItems = 6
    static let dash = CGSize(width: 14, height: 3)

    static func stripSize(count: Int) -> CGSize {
        let n = CGFloat(count)
        let content = n * itemSize + (n - 1) * spacing
        return CGSize(width: stripWidth, height: max(content, minContentHeight) + 2 * (taper + 4))
    }
    static var panelSize: CGSize {
        CGSize(width: stripWidth + bubbleRoom, height: stripSize(count: maxItems).height)
    }

    static let spring = Animation.spring(duration: 0.35, bounce: 0.2)

    let edge: Edge
    let state: BumpState
    var onTap: (String) -> Void = { _ in }
    var onDrop: ([URL]) -> Void = { _ in }
    var onRemove: (String) -> Void = { _ in }

    private var alignment: Alignment { edge == .left ? .leading : .trailing }
    private var outward: HorizontalEdge { edge == .left ? .leading : .trailing }

    var body: some View {
        HStack(spacing: 0) {
            if edge == .right { bubble; drawer }
            strip
            if edge == .left { drawer; bubble }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: alignment)
        // One glow around the whole outline (strip + bubble + drawer), behind all of it: no seams, no glow inside a piece.
        .backgroundPreferenceValue(Silhouette.self) { pieces in
            if let glow = state.glow {
                GeometryReader { proxy in OutlineGlow(edge: edge, style: glow, pieces: pieces.map { ($0.strip, proxy[$0.bounds].offsetBy(dx: 0, dy: $0.dy)) }) }
            }
        }
    }

    private var strip: some View {
        let open = state.expanded || state.hud != nil || state.event != nil
        return ZStack {
            if state.dropTargeted {
                Image(systemName: edge == .left ? "dot.radiowaves.up.forward" : "tray.and.arrow.down.fill")
                    .font(.system(size: 15, weight: .medium))
                    .transition(.scale(scale: 0.5).combined(with: .opacity))
            } else if state.expanded {
                page.id(state.card)
                    .transition(.asymmetric(
                        insertion: .move(edge: state.cardStep > 0 ? .bottom : .top).combined(with: .opacity),
                        removal: .move(edge: state.cardStep > 0 ? .top : .bottom).combined(with: .opacity)))
            } else if let hud = state.hud {
                hudView(hud).transition(.opacity.combined(with: .scale(scale: 0.8)))
            } else if let event = state.event {
                icon(event.item)
                    .frame(width: Self.itemSize, height: Self.itemSize)
                    .opacity(event.leaving ? 0.5 : 1)
                    .modifier(Spin(turn: event.leaving ? -360 : 360))
                    .id(event.id)
                    .transition(.opacity.combined(with: .scale(scale: 0.5)))
            }
        }
        .frame(width: open ? Self.stripWidth : Self.collapsedWidth + 4 * state.approach,
               height: Self.stripSize(count: state.items.count).height)
        .overlay(alignment: .top) { scrollDash(visible: state.expanded && state.card > 0) }
        .overlay(alignment: .bottom) { scrollDash(visible: state.expanded && state.card < state.cards.count - 1) }
        .clipped()
        .foregroundStyle(.white)
        .background(.black, in: SideNotchShape(edge: edge, taper: Self.taper))
        .overlay { if let glow = state.glow, !open { StripGlow(edge: edge, core: true, style: glow) } }
        .anchorPreference(key: Silhouette.self, value: .bounds) { [SilhouettePiece(strip: true, bounds: $0)] }
        .background(alignment: alignment) { if state.greeting { LaunchGlow(edge: edge) } }
        .animation(.easeInOut(duration: 0.6), value: state.glow)
        .overlay { if let event = state.event { EventBlink(edge: edge, color: event.leaving ? .red : .green).id(event.id) } }
        .contextMenu { Button("Quit BsideNotch") { NSApp.terminate(nil) } }
        .dropDestination(for: URL.self) { urls, _ in
            let files = urls.filter(\.isFileURL)
            guard !files.isEmpty else { return false }
            onDrop(files)
            return true
        } isTargeted: { on in
            withAnimation(.spring(duration: 0.3, bounce: 0.3)) {
                state.dropTargeted = on
                if on { state.hovered = nil; state.drawer = []; state.drawerOwner = nil; state.drawerHovered = nil }
            }
        }
    }

    /// Current card: its icons.
    private var page: some View {
        VStack(spacing: Self.spacing) {
            ForEach(Array(state.items.enumerated()), id: \.element.id) { index, item in
                icon(item)
                    .frame(width: Self.itemSize, height: Self.itemSize)
                    .contentShape(Rectangle())
                    .scaleEffect(state.hovered == item.id ? 1.12 : 1)
                    .onTapGesture { onTap(item.id) }
                    .accessibilityLabel(label(item))
                    .accessibilityAddTraits(item.activeSymbol == nil ? [] : .isButton)
                    .modifier(Appear(delay: Double(index) * 0.035))
            }
        }
    }

    /// Row of choices growing sideways out of the strip at the audio output icon, joined to it by soft fillets.
    @ViewBuilder private var drawer: some View {
        if state.expanded, state.drawerOwner == BumpItem.mirror {
            // Centred on the strip, not on the icon: the circle is taller than a row.
            MirrorView(diameter: Self.mirrorSize)
                .padding(Self.drawerPad)
                .padding(.vertical, Self.fillet)
                .background(.black, in: DrawerShape(edge: edge, fillet: Self.fillet))
                .anchorPreference(key: Silhouette.self, value: .bounds) { [SilhouettePiece(strip: false, bounds: $0)] }
                .transition(.scale(scale: 0.2, anchor: edge == .left ? .leading : .trailing).combined(with: .opacity))
        } else if state.expanded, !state.drawer.isEmpty, let row = state.items.firstIndex(where: { $0.id == state.drawerOwner }) {
            let middle = CGFloat(state.items.count - 1) / 2
            let tall = state.drawer.contains { $0.id == state.drawerHovered && $0.file != nil } ? Self.previewSize : Self.itemSize
            let shift = -drawerShift(-(CGFloat(row) - middle) * (Self.itemSize + Self.spacing),
                                     half: tall / 2 + Self.drawerPad + Self.fillet,
                                     straight: Self.stripSize(count: state.items.count).height - 2 * Self.taper)
            HStack(spacing: Self.spacing) {
                ForEach(state.drawer) { item in
                    let hovered = state.drawerHovered == item.id
                    let big = hovered && item.file != nil
                    icon(item)
                        .frame(width: big ? Self.previewSize : Self.itemSize, height: big ? Self.previewSize : Self.itemSize)
                        .contentShape(Rectangle())
                        .background(Circle().fill(.white.opacity(hovered && item.file == nil ? 0.16 : 0)).padding(-1))
                        .scaleEffect(hovered && item.file == nil ? 1.12 : 1)
                        .animation(.spring(duration: 0.25), value: state.drawerHovered)
                        .onTapGesture { onTap(item.id) }
                        .modifier(FileDrag(url: item.file, remove: { onRemove(item.id) }))
                        .overlay(alignment: .topTrailing) {
                            if item.file != nil, state.drawerHovered == item.id {
                                RemoveBadge { onRemove(item.id) }
                                    .offset(x: 6, y: -6)
                                    .transition(.scale(scale: 0.4).combined(with: .opacity))
                            }
                        }
                        .accessibilityLabel(label(item))
                        .accessibilityAddTraits(.isButton)
                }
            }
            .padding(.horizontal, Self.drawerPad)
            .padding(.vertical, Self.drawerPad + Self.fillet)
            .foregroundStyle(.white)
            .background(.black, in: DrawerShape(edge: edge, fillet: Self.fillet))
            // Overlaps the strip a little: while the drawer resizes, the join never shows a hairline gap.
            .background(alignment: edge == .left ? .leading : .trailing) {
                Rectangle().fill(.black).frame(width: 8).padding(.vertical, Self.fillet).offset(x: edge == .left ? -4 : 4)
            }
            .offset(y: shift)
            .anchorPreference(key: Silhouette.self, value: .bounds) { [SilhouettePiece(strip: false, bounds: $0, dy: shift)] }
            .transition(.scale(scale: 0.2, anchor: edge == .left ? .leading : .trailing).combined(with: .opacity))
        }
    }

    /// Soft blurred dash at the very end of the strip (where the S-curve starts), shown when there is a card that way.
    private func scrollDash(visible: Bool) -> some View {
        Capsule()
            .fill(.white.opacity(visible ? 0.45 : 0))
            .frame(width: Self.dash.width, height: Self.dash.height)
            .blur(radius: 1.5)
            .padding(.vertical, Self.taper * 0.8)
            .animation(.easeInOut(duration: 0.3), value: visible)
            .accessibilityHidden(true)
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
                            .animation(.spring(duration: 0.25, bounce: 0.1), value: hud.level)
                    }
                }
                .frame(width: 4)
            Image(systemName: hud.symbol)
                .font(.system(size: 10, weight: .semibold))
                .contentTransition(.symbolEffect(.replace))
                .frame(height: 12)
        }
        .frame(height: Self.minContentHeight)
        .accessibilityElement()
        .accessibilityLabel("\(Int(hud.level * 100))%")
    }

    @ViewBuilder private func icon(_ item: BumpItem) -> some View {
        let symbol = state.active.contains(item.id) ? item.activeSymbol ?? item.symbol : item.symbol
        let glyph = Group {
            if let file = item.file {
                FileThumbnail(url: file)
            } else if let logo = item.logo {
                Image(logo).resizable().scaledToFit().frame(width: 13, height: 13).foregroundStyle(item.logoStyle)
            } else if let symbol {
                Image(systemName: symbol)
                    .font(.system(size: item.ring ? 11 : 13, weight: .medium))
                    .foregroundStyle(item.logoStyle)
                    .contentTransition(.symbolEffect(.replace))
            }
        }
        if item.ring {
            let percent = state.usage[item.id]?.first?.percent
            ZStack {
                Circle().stroke(.white.opacity(0.25), lineWidth: 2)
                Circle()
                    .trim(from: 0, to: min(1, (percent ?? 0) / 100))
                    .stroke(state.low.contains(item.id) ? .red : state.charging.contains(item.id) ? .green : .white,
                            style: StrokeStyle(lineWidth: 2, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(.easeInOut(duration: 0.8), value: percent)
                glyph
                if let color = state.agentStatus[item.id]?.color ?? (state.charging.contains(item.id) ? .green : nil) {
                    Circle()
                        .stroke(color, lineWidth: 2)
                        .padding(-3.5)
                        .shadow(color: color, radius: 5)
                        .transition(.scale(scale: 1.4).combined(with: .opacity))
                }
            }
            .padding(2)
            .opacity(percent == nil && state.agentStatus[item.id] == nil ? 0.4 : 1)
        } else {
            glyph.opacity(item.choice && !state.active.contains(item.id) && state.drawerHovered != item.id ? 0.4 : 1)
                .overlay(alignment: .topTrailing) {
                    if item.dot {
                        Circle().fill(.white).frame(width: 5, height: 5).offset(x: 3, y: -2)
                            .transition(.scale.combined(with: .opacity))
                    }
                }
        }
    }

    private func label(_ item: BumpItem) -> String {
        if item.id == BumpItem.pomodoro {
            guard let end = state.usage[item.id]?.first?.resetsAt else { return "Pomodoro\nClick to start \(Int(Prefs.double(Prefs.pomodoroMinutes))) min" }
            return "Pomodoro\n\(max(1, Int((end.timeIntervalSinceNow / 60).rounded(.up)))) min left · click to stop"
        }
        if item.ring {
            let title = state.agentStatus[item.id].map { "\(item.id) · \($0.text)" } ?? item.id
            let head = [title] + [state.agentSessions[item.id]].compactMap { $0 }
            guard let windows = state.usage[item.id] else { return (head + ["No data"]).joined(separator: "\n") }
            return (head + windows.map { w in
                let pct = "\(Int(w.percent.rounded()))%"
                guard !w.label.isEmpty else { return pct }
                return "\(w.label)  \(pct)" + (w.resetsAt.map { " · resets \(resetText($0))" } ?? "")
            }).joined(separator: "\n")
        }
        if BumpItem.music.contains(where: { $0.id == item.id }), let track = state.nowPlaying { return "\(item.id)\n\(track)" }
        if item.choice { return (item.title ?? item.id) + (state.active.contains(item.id) ? "\nCurrent output" : "") }
        guard item.activeSymbol != nil else { return item.title ?? item.id }
        return "\(item.id) \(state.active.contains(item.id) ? "on" : "off")"
    }

    private func resetText(_ date: Date) -> String {
        date.timeIntervalSinceNow < 86_400
            ? date.formatted(.dateTime.hour().minute())
            : date.formatted(.dateTime.weekday(.abbreviated).hour().minute())
    }

    /// Label next to the hovered icon, shifted to that icon's row; grows out of the strip.
    @ViewBuilder private var bubble: some View {
        let items = state.items
        if  state.drawerOwner == nil, let index = items.firstIndex(where: { $0.id == state.hovered }) {
            // An open drawer speaks for itself: the item under the cursor lights up, no label.
            let middle = CGFloat(items.count - 1) / 2
            StraightSide(wanted: (CGFloat(index) - middle) * (Self.itemSize + Self.spacing),
                         straight: Self.stripSize(count: items.count).height - 2 * Self.taper) {
                bubbleText(label(items[index]))
            }
            .id(items[index].id)
        }
    }

    /// Bubble text grown out of the strip like a drawer (soft fillets where it meets the strip).
    private func bubbleText(_ text: String) -> some View {
        Text(text)
            .font(.callout.monospacedDigit())
            .fixedSize()
            .padding(.horizontal, 12)
            .padding(.vertical, 6 + Self.fillet)
            .foregroundStyle(.white)
            .background(.black, in: DrawerShape(edge: edge, fillet: Self.fillet))
            .transition(.scale(scale: 0.6, anchor: edge == .left ? .leading : .trailing).combined(with: .opacity))
    }
}

/// Moves a piece grown out of the strip (a bubble) up or down by `wanted`, but no further than the strip's
/// straight side allows: its fillets must meet a straight edge, not the S-curves at the strip's ends.
private struct StraightSide<Content: View>: View {
    let wanted: CGFloat
    let straight: CGFloat
    @ViewBuilder let content: Content
    @State private var height: CGFloat = 0

    var body: some View {
        content
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
            .offset(y: shift)
            .anchorPreference(key: Silhouette.self, value: .bounds) { [SilhouettePiece(strip: false, bounds: $0, dy: shift)] }
    }

    private var shift: CGFloat { -drawerShift(-wanted, half: height / 2, straight: straight) }
}

/// One full turn around the icon's vertical axis when it appears.
private struct Spin: ViewModifier {
    let turn: Double
    @State private var angle = 0.0

    func body(content: Content) -> some View {
        content
            .rotation3DEffect(.degrees(angle), axis: (x: 0, y: 1, z: 0), perspective: 0.6)
            .onAppear { withAnimation(.spring(duration: 1.1, bounce: 0.15).delay(0.15)) { angle = turn } }
    }
}

/// Light that blooms out of the middle of the strip when the app starts, then fades to nothing.
private struct LaunchGlow: View {
    let edge: Edge
    @State private var lit = false
    @State private var gone = false

    var body: some View {
        SideNotchShape(edge: edge, taper: BumpView.taper)
            .fill(.white)
            .frame(width: 5)
            .scaleEffect(x: 1, y: lit ? 1 : 0.1)
            .blur(radius: 2)
            .opacity(gone ? 0 : lit ? 0.9 : 0)
            .allowsHitTesting(false)
            .task {
                withAnimation(.spring(duration: 0.9, bounce: 0.1)) { lit = true }
                try? await Task.sleep(for: .seconds(0.8))
                withAnimation(.easeOut(duration: 1.8)) { gone = true }
            }
    }
}

/// Connect / disconnect: the strip's outline blinks twice in green / red.
private struct EventBlink: View {
    let edge: Edge
    let color: Color
    @State private var start = Date()

    var body: some View {
        TimelineView(.animation) { context in
            let t = context.date.timeIntervalSince(start)
            // Two blinks of 0.45 s each, starting once the strip is out.
            let p = (t - 0.2) / 0.45
            let on = p >= 0 && p < 2 ? sin(p.truncatingRemainder(dividingBy: 1) * .pi) : 0
            // Only the curved inner edge: the side lying on the screen border stays dark.
            SideNotchShape(edge: edge, taper: BumpView.taper)
                .stroke(color, lineWidth: 2)
                .shadow(color: color, radius: 6)
                .mask {
                    LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .clear, location: 0.08),
                                           .init(color: .black, location: 0.2)],
                                   startPoint: edge == .left ? .leading : .trailing, endPoint: edge == .left ? .trailing : .leading)
                }
                .opacity(on)
        }
        .allowsHitTesting(false)
    }
}

/// What the strip glows with: colour, waves (nil = endless) counted from `start`, hairline strength between waves.
struct StripGlowStyle: Equatable {
    var color: Color
    var start: Date? = nil
    var waves: Int? = nil
    var base = 0.35
}

/// Light waving from the middle of the strip out to its ends, then fading; its own layer driven by time
/// so it never animates the strip itself. `core` = the collapsed hairline; otherwise the glow behind the strip.
private struct StripGlow: View {
    let edge: Edge
    let core: Bool
    let style: StripGlowStyle
    static let period = 3.6   // seconds per wave

    var body: some View {
        TimelineView(.animation) { context in
            let (waving, spread, fade) = Self.wave(style, at: context.date)
            let shape = SideNotchShape(edge: edge, taper: BumpView.taper)
            ZStack {
                // Dimmed while the waves run (so they show), then the style's own strength.
                if core { shape.fill(style.color).opacity(waving ? 0.35 : style.base) }
                if waving {
                    shape.fill(style.color)
                        .mask { Self.band(spread) }
                        .opacity(fade)
                }
            }
            .frame(width: core ? BumpView.collapsedWidth + 1 : nil)
            .frame(maxWidth: .infinity, alignment: edge == .left ? .leading : .trailing)
            .blur(radius: core ? 0 : 7)
        }
        .allowsHitTesting(false)
    }

    /// Where the current wave is: running at all, how far it spread (0...1) and how bright it still is.
    static func wave(_ style: StripGlowStyle, at date: Date) -> (waving: Bool, spread: Double, fade: Double) {
        let elapsed = date.timeIntervalSince(style.start ?? .distantPast)
        let waving = style.waves.map { elapsed < Double($0) * period } ?? true
        let t = style.start == nil ? date.timeIntervalSinceReferenceDate : elapsed
        let p = t.truncatingRemainder(dividingBy: period) / period
        return (waving, 1 - pow(1 - p, 3), 1 - p * p)   // fast out of the middle, slowing towards the ends
    }

    /// Vertical band centred on the strip, `spread` = 0...1 of its height, with soft ends.
    static func band(_ spread: Double) -> LinearGradient {
        let lo = 0.5 - spread / 2, hi = 0.5 + spread / 2, soft = 0.12
        return LinearGradient(stops: [
            .init(color: .clear, location: max(0, lo - soft)), .init(color: .white, location: lo),
            .init(color: .white, location: hi), .init(color: .clear, location: min(1, hi + soft)),
        ], startPoint: .top, endPoint: .bottom)
    }
}

/// Frames of everything the black outline is made of, collected so the glow can be drawn once around all of it.
struct SilhouettePiece {
    let strip: Bool          // the strip itself (S-curved ends) or a piece grown out of it (fillets where it joins)
    let bounds: Anchor<CGRect>
    var dy: CGFloat = 0      // `.offset` moves the drawing but not the layout the anchor reports
}

struct Silhouette: PreferenceKey {
    static let defaultValue: [SilhouettePiece] = []
    static func reduce(value: inout [SilhouettePiece], nextValue: () -> [SilhouettePiece]) { value += nextValue() }
}

/// The alert wave as one blurred layer around the whole outline: up and down the strip from its middle,
/// and out along each bubble or drawer from the strip.
private struct OutlineGlow: View {
    let edge: Edge
    let style: StripGlowStyle
    let pieces: [(strip: Bool, frame: CGRect)]

    var body: some View {
        TimelineView(.animation) { context in
            let (waving, spread, fade) = StripGlow.wave(style, at: context.date)
            if waving {
                ZStack(alignment: .topLeading) {
                    ForEach(pieces.indices, id: \.self) { i in
                        let piece = pieces[i]
                        glowShape(strip: piece.strip, spread: spread)
                            .frame(width: piece.frame.width, height: piece.frame.height)
                            .offset(x: piece.frame.minX, y: piece.frame.minY)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .compositingGroup()   // overlapping pieces do not add up
                .opacity(fade)
                .blur(radius: 7)
            }
        }
        .allowsHitTesting(false)
    }

    @ViewBuilder private func glowShape(strip: Bool, spread: Double) -> some View {
        if strip {
            SideNotchShape(edge: edge, taper: BumpView.taper).fill(style.color)
                .mask { StripGlow.band(spread) }
        } else {
            DrawerShape(edge: edge, fillet: BumpView.fillet).fill(style.color)
                .mask {
                    LinearGradient(stops: [.init(color: .white, location: 0), .init(color: .white, location: spread),
                                           .init(color: .clear, location: min(1, spread + 0.2))],
                                   startPoint: edge == .left ? .leading : .trailing, endPoint: edge == .left ? .trailing : .leading)
                }
        }
    }
}

/// Icons pop in one after another when the strip opens.
private struct Appear: ViewModifier {
    let delay: Double
    @State private var shown = false

    func body(content: Content) -> some View {
        content
            .opacity(shown ? 1 : 0)
            .scaleEffect(shown ? 1 : 0.5)
            .onAppear { withAnimation(.spring(duration: 0.4, bounce: 0.35).delay(delay)) { shown = true } }
    }
}

/// Drawer body growing out of the strip: concave fillets where it meets the strip, rounded outer end.
struct DrawerShape: Shape {
    let edge: Edge
    let fillet: CGFloat

    func path(in r: CGRect) -> Path {
        let top = r.minY + fillet, bottom = r.maxY - fillet
        let radius = min(14, (bottom - top) / 2)
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.minY))
        p.addQuadCurve(to: CGPoint(x: r.minX + fillet, y: top), control: CGPoint(x: r.minX, y: top))
        p.addLine(to: CGPoint(x: r.maxX - radius, y: top))
        p.addArc(center: CGPoint(x: r.maxX - radius, y: top + radius), radius: radius, startAngle: .degrees(-90), endAngle: .degrees(0), clockwise: false)
        p.addLine(to: CGPoint(x: r.maxX, y: bottom - radius))
        p.addArc(center: CGPoint(x: r.maxX - radius, y: bottom - radius), radius: radius, startAngle: .degrees(0), endAngle: .degrees(90), clockwise: false)
        p.addLine(to: CGPoint(x: r.minX + fillet, y: bottom))
        p.addQuadCurve(to: CGPoint(x: r.minX, y: r.maxY), control: CGPoint(x: r.minX, y: bottom))
        p.closeSubpath()
        guard edge == .right else { return p }
        return p.applying(CGAffineTransform(scaleX: -1, y: 1).translatedBy(x: -(2 * r.minX + r.width), y: 0))
    }
}

/// Quick Look preview of a tray file (image, PDF, video frame...), the Finder icon until it is ready or when there is none.
private struct FileThumbnail: View {
    let url: URL
    @State private var preview: NSImage?

    var body: some View {
        Group {
            if let preview {
                GeometryReader { g in
                    let corner = g.size.width * 0.16
                    Image(nsImage: preview).resizable().scaledToFill()
                        .frame(width: g.size.width, height: g.size.height)
                        .clipShape(RoundedRectangle(cornerRadius: corner))
                        .overlay(RoundedRectangle(cornerRadius: corner).stroke(.white.opacity(0.25), lineWidth: 0.5))
                }
                .transition(.opacity)
            } else {
                Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable().scaledToFit()
            }
        }
        .animation(.easeOut(duration: 0.2), value: preview != nil)
        .task(id: url) {
            let scale = NSScreen.main?.backingScaleFactor ?? 2
            let side = BumpView.previewSize   // rendered for the large hover size, scaled down otherwise
            let request = QLThumbnailGenerator.Request(fileAt: url, size: CGSize(width: side, height: side), scale: scale,
                                                       representationTypes: .thumbnail)
            preview = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request).nsImage
        }
    }
}

/// Small x on a hovered tray file: takes it out of the tray (the file itself stays where it is).
private struct RemoveBadge: View {
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: "xmark")
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(.white.opacity(hovering ? 1 : 0.85))
                .shadow(color: .black.opacity(0.8), radius: 2)
                .frame(width: 16, height: 16)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help("Remove from tray")
        .accessibilityLabel("Remove from tray")
    }
}

/// Tray files: drag one out to drop it anywhere, right-click to take it out of the tray.
private struct FileDrag: ViewModifier {
    let url: URL?
    let remove: () -> Void

    func body(content: Content) -> some View {
        if let url {
            content
                .onDrag { NSItemProvider(contentsOf: url) ?? NSItemProvider() }
                .contextMenu {
                    Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
                    Button("Remove from Tray", action: remove)
                }
        } else {
            content
        }
    }
}
