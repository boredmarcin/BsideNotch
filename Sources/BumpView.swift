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
    var calendar: CalendarSummary?   // today's events for the calendar bubble; nil = no access yet
    var nowPlaying: String?   // "Artist - Title" under the music controls' labels
    var agentStatus: [String: AgentStatus] = [:]   // outline around an agent's logo on the open strip
    var working: Set<String> = []     // agents in the middle of a turn: their ring breathes
    var drawer: [BumpItem] = []      // side drawer next to its owner icon (empty = closed)
    var drawerOwner: String?          // icon the drawer grows from (audio output, tray)
    var dropTargeted = false          // a file is dragged over the strip
    var drawerHovered: String?
    var drawerOlder = false           // a long tray has files beyond the drawer's far / near end
    var drawerNewer = false

    /// Red limit / battery alert first, then an agent waiting, then a finished signal.
    var steady: Color?   // calm hairline colour while something lasts (camera green, microphone orange)

    var glow: StripGlowStyle? {
        if alert { return StripGlowStyle(color: StatusColors.failed) }
        if waiting { return StripGlowStyle(color: StatusColors.waiting) }
        if let flash { return flash }
        return steady.map { StripGlowStyle(color: $0, start: .distantPast, waves: 0, base: 0.9) }
    }

    var items: [BumpItem] { cards[min(card, cards.count - 1)] }
}

enum AgentStatus: Equatable {
    case waiting, done, failed, renewed
    var color: Color { switch self { case .waiting: StatusColors.waiting; case .done: StatusColors.done; case .failed: StatusColors.failed; case .renewed: StatusColors.renewed } }
    var symbol: String { switch self { case .waiting: "questionmark"; case .done: "checkmark"; case .failed: "xmark"; case .renewed: "arrow.clockwise" } }
    var text: String {
        switch self {
        case .waiting: String(localized: "Waiting for you")
        case .done: String(localized: "Finished")
        case .failed: String(localized: "Stopped on an error")
        case .renewed: String(localized: "Limit renewed")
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
    var count: Int? = nil             // number in a badge at the icon's corner
    var hot = false                   // the badge takes the "waiting for you" colour
    var caption: String? = nil        // short text under a smaller symbol (the temperature)
    var file: URL? = nil              // file in the tray: its Finder icon, draggable out
    var swatch: String? = nil         // "#RRGGBB": drawn as a dot of that colour (recent picked colours)
}

extension BumpItem {
    static let silent = "Silent"
    static let calendar = "Calendar"
    static let weather = "Weather"
    static let cpu = "Processor"
    static let ram = "Memory"
    static let net = "Network"
    static let picker = "Color picker"
    static let ghReviews = "GitHub reviews"
    static let ghPulls = "GitHub pull requests"
    static let ghCommits = "GitHub commits"
    static let ghContributions = "GitHub contributions"
    static let awake = "Keep awake"
    static let mic = "Mic mute"
    static let mirror = "Mirror"
    static let pomodoro = "Pomodoro"
    static let tray = "Tray"
    static let output = "Output"
    static let airPlay = "AirPlay"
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
    @AppStorage(Prefs.controlLabels) private var controlLabels = true
    static let stripWidth: CGFloat = 38
    static let collapsedWidth: CGFloat = 1
    static let itemSize: CGFloat = 28
    static let spacing: CGFloat = 10
    static let taper: CGFloat = 64
    static let bubbleRoom: CGFloat = 420   // drawer + bubble; clicks outside the strip and drawer pass through
    static let drawerPad: CGFloat = 10
    static let previewSize: CGFloat = 64   // side tray thumbnails are rendered at
    static let traySize: CGFloat = 44      // tray file in its drawer
    static let mirrorSize: CGFloat = 140

    /// Size of a drawer's icons, the gap between them, room above them and the narrowest the drawer gets, by the icon it grows from.
    static func drawerLook(_ owner: String?) -> (item: CGFloat, spacing: CGFloat, header: CGFloat, minWidth: CGFloat) {
        switch owner {
        case BumpItem.tray: (traySize, spacing, 0, 0)
        case BumpItem.picker: (20, 6, 40, 120)
        default: (itemSize, spacing, 0, 0)
        }
    }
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
    static let slide = Animation.spring(duration: 0.32, bounce: 0.12)

    let edge: Edge
    let state: BumpState
    var onTap: (String) -> Void = { _ in }
    var onDrop: ([URL]) -> Void = { _ in }
    var onRemove: (String) -> Void = { _ in }

    @AppStorage(Prefs.stripStyle) private var stripStyle = "black"
    @State private var shown = NotchExt(mid: 0, height: 0, length: 0)   // drawn extension, animated towards `ext`
    @State private var target: NotchExt?
    @State private var bubbleSize = CGSize.zero
    @State private var lastLabel = ""
    @State private var lastHovered: String?
    @State private var lastDrawer: [BumpItem] = []
    @State private var lastKind = Grown.bubble
    @State private var pressed: String?   // icon squeezed for a moment after a click

    private var alignment: Alignment { edge == .left ? .leading : .trailing }
    private var outward: HorizontalEdge { edge == .left ? .leading : .trailing }

    var body: some View {
        HStack(spacing: 0) {
            if edge == .right { grown }
            strip
            if edge == .left { grown }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: alignment)
        // The strip and whatever grows out of it are one outline; the alert glow follows that same outline.
        // On glass the collapsed hairline stays black, or it would vanish over most backgrounds.
        .background { if stripStyle != "black" { outline.fill(.black).opacity(stripOpen ? 0 : 1) } }
        .background { StripSurface(shape: outline) }
        .background { if let glow = state.glow { OutlineGlow(style: glow, outline: outline) } }
        .onChange(of: ext) { old, new in grow(from: old, to: new) }
        .modifier(CalmMotion())
    }

    private enum Grown { case bubble, drawer, mirror }

    private var hoveredLabel: String? {
        // An open drawer speaks for itself: the item under the cursor lights up, no label.
        guard state.drawerOwner == nil, let item = state.items.first(where: { $0.id == state.hovered }) else { return nil }
        let text = label(item)
        // A plain control's label is only its name and state; it can be turned off in the settings.
        let plain = !item.ring && item.title == nil && !text.contains("\n")
        return plain && !controlLabels ? nil : text
    }
    private var drawerOpen: Bool {
        state.expanded && !state.drawer.isEmpty && state.items.contains { $0.id == state.drawerOwner }
    }
    private var live: Grown? {
        if state.expanded, state.drawerOwner == BumpItem.mirror { return .mirror }
        if drawerOpen { return .drawer }
        return hoveredLabel == nil ? nil : .bubble
    }

    /// Bubble and drawer content, both kept in place and cut to the outline by `Revealed`. The last one shown stays
    /// until the outline is back in the strip, so it slides away with it; nothing is inserted or removed mid-animation.
    private var grown: some View {
        let active = live ?? lastKind
        return ZStack(alignment: alignment) {
            // One replaces the other at once (no cross-fade of two contents); only the mask around them animates.
            bubble.opacity(active == .bubble ? 1 : 0).animation(nil, value: active)
                .modifier(Revealed(edge: edge, shown: shown))
            drawer.opacity(active == .drawer ? 1 : 0).animation(nil, value: active)
                .modifier(Revealed(edge: edge, shown: shown))
                .allowsHitTesting(live == .drawer)
            if live == .mirror { mirror }
        }
        .onChange(of: live) { _, new in if let new { lastKind = new } }
        .onChange(of: state.drawer.map(\.id), initial: true) { _, ids in if !ids.isEmpty { lastDrawer = state.drawer } }
    }

    private var stripOpen: Bool { state.expanded || state.hud != nil || state.event != nil }

    private var outline: NotchOutline {
        NotchOutline(edge: edge, taper: Self.taper, fillet: Self.fillet,
                     stripWidth: stripOpen ? Self.stripWidth : Self.collapsedWidth + 4 * state.approach,
                     stripHeight: Self.stripSize(count: state.items.count).height,
                     ext: shown, openWidth: Self.stripWidth)
    }

    /// What grows out of the strip right now (bubble, drawer or mirror), sized like its content; nil = nothing.
    private var ext: NotchExt? {
        let straight = Self.stripSize(count: state.items.count).height - 2 * Self.taper
        let pitch = Self.itemSize + Self.spacing
        let middle = CGFloat(state.items.count - 1) / 2
        if state.expanded, state.drawerOwner == BumpItem.mirror {
            let side = Self.mirrorSize + 2 * Self.drawerPad
            return NotchExt(mid: 0, height: side + 2 * Self.fillet, length: side)
        }
        if state.expanded, !state.drawer.isEmpty, let row = state.items.firstIndex(where: { $0.id == state.drawerOwner }) {
            let look = Self.drawerLook(state.drawerOwner)
            let height = look.item + look.header + 2 * (Self.drawerPad + Self.fillet)
            let length = max(CGFloat(state.drawer.count) * (look.item + look.spacing) - look.spacing + 2 * Self.drawerPad, look.minWidth)
            return NotchExt(mid: -drawerShift(-(CGFloat(row) - middle) * pitch, half: height / 2, straight: straight),
                            height: height, length: length)
        }
        if hoveredLabel != nil, bubbleSize.width > 0, let index = state.items.firstIndex(where: { $0.id == state.hovered }) {
            return NotchExt(mid: -drawerShift(-(CGFloat(index) - middle) * pitch, half: bubbleSize.height / 2, straight: straight),
                            height: bubbleSize.height, length: bubbleSize.width)
        }
        return nil
    }

    /// Out of nothing: starts flat at its own row, then slides out. Between two: morphs. Gone: slides back in place.
    private func grow(from old: NotchExt?, to new: NotchExt?) {
        target = new
        guard let new else { return withAnimation(Self.slide) { shown.length = 0 } }
        guard old == nil else { return withAnimation(Self.slide) { shown = new } }
        var flat = new
        flat.length = 0
        var still = Transaction()
        still.disablesAnimations = true
        withTransaction(still) { shown = flat }
        Task { @MainActor in
            if target == new { withAnimation(Self.slide) { shown = new } }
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
        .foregroundStyle(stripStyle == "glass" ? AnyShapeStyle(.primary) : AnyShapeStyle(.white))
        .background(stripStyle == "black" ? Color.black : .clear, in: SideNotchShape(edge: edge, taper: Self.taper))
        .overlay { if let glow = state.glow, !open { StripGlow(edge: edge, core: true, style: glow) } }
        .background(alignment: alignment) {
            if state.greeting {
                // On glass the strip's own shape is cut out of the glow, so it only shines beside the strip.
                ZStack(alignment: alignment) {
                    LaunchGlow(edge: edge)
                    if stripStyle != "black" {
                        SideNotchShape(edge: edge, taper: Self.taper).fill(.black).blendMode(.destinationOut)
                    }
                }
                .compositingGroup()
            }
        }
        .animation(.easeInOut(duration: 0.6), value: state.glow)
        .overlay { if let event = state.event { EventBlink(edge: edge, color: event.leaving ? StatusColors.failed : StatusColors.done).id(event.id) } }
        .contextMenu { Button("Quit BsideNotch") { NSApp.terminate(nil) } }
        .dropDestination(for: URL.self) { urls, _ in
            let files = urls.filter(\.isFileURL)
            guard !files.isEmpty else { return false }
            onDrop(files)
            return true
        } isTargeted: { on in
            if on { Haptics.tick() }
            withAnimation(.spring(duration: 0.3, bounce: 0.3)) {
                state.dropTargeted = on
                if on { state.hovered = nil; state.drawer = []; state.drawerOwner = nil; state.drawerHovered = nil }
            }
        }
    }

    /// A click squeezes the icon and lets it spring back, then does its job.
    private func press(_ id: String) {
        withAnimation(.easeOut(duration: 0.08)) { pressed = id }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.09) {
            withAnimation(.spring(duration: 0.35, bounce: 0.5)) { pressed = nil }
        }
        onTap(id)
    }

    /// Current card: its icons.
    private var page: some View {
        VStack(spacing: Self.spacing) {
            ForEach(Array(state.items.enumerated()), id: \.element.id) { index, item in
                icon(item)
                    .frame(width: Self.itemSize, height: Self.itemSize)
                    .contentShape(Rectangle())
                    .scaleEffect(pressed == item.id ? 0.84 : state.hovered == item.id ? 1.12 : 1)
                    .onTapGesture { press(item.id) }
                    .accessibilityLabel(label(item))
                    .accessibilityAddTraits(item.activeSymbol == nil ? [] : .isButton)
                    .modifier(Appear(delay: Double(index) * 0.035))
            }
        }
    }

    /// Row of choices growing sideways out of the strip at the audio output icon, joined to it by soft fillets.
    private var mirror: some View {
        // Centred on the strip, not on the icon: the circle is taller than a row.
        MirrorView(diameter: Self.mirrorSize)
            .padding(Self.drawerPad)
            .padding(.vertical, Self.fillet)
            .modifier(Revealed(edge: edge, shown: shown))
    }

    // Older tray files sit at the drawer's leading end, newer at its trailing end.
    private var fadeLeading: Bool { state.drawerOwner == BumpItem.tray && state.drawerOlder }
    private var fadeTrailing: Bool { state.drawerOwner == BumpItem.tray && state.drawerNewer }

    @ViewBuilder private var drawer: some View {
        let items = drawerOpen ? state.drawer : lastDrawer
        let picker = items.first?.swatch
        let look = Self.drawerLook(picker != nil ? BumpItem.picker : items.first?.file != nil ? BumpItem.tray : nil)
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
            if let picker {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Color picker").font(.callout.weight(.semibold))
                    Text(picker).font(.system(size: 13, weight: .semibold).monospaced())
                }
                .frame(height: look.header, alignment: .topLeading)
            }
            HStack(spacing: look.spacing) {
                ForEach(items) { item in
                    let hovered = state.drawerHovered == item.id
                    let side = look.item
                    icon(item)
                        .frame(width: side, height: side)
                        .contentShape(Rectangle())
                        .background(Circle().fill(.white.opacity(hovered && item.file == nil ? 0.16 : 0)).padding(-1))
                        .scaleEffect(pressed == item.id ? 0.84 : hovered && item.file == nil ? 1.12 : 1)
                        .onTapGesture { press(item.id) }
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
            }
            .frame(minWidth: look.minWidth - 2 * Self.drawerPad, alignment: .leading)
            .padding(.horizontal, Self.drawerPad)
            .padding(.vertical, Self.drawerPad + Self.fillet)
            .foregroundStyle(.white)
            .mask(LinearGradient(stops: [.init(color: .black.opacity(fadeLeading ? 0 : 1), location: 0), .init(color: .black, location: 0.16),
                                         .init(color: .black, location: 0.84), .init(color: .black.opacity(fadeTrailing ? 0 : 1), location: 1)],
                                 startPoint: .leading, endPoint: .trailing))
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
            } else if let swatch = item.swatch {
                let newest = (drawerOpen ? state.drawer : lastDrawer).first?.id == item.id
                Circle().fill(Color(hex: swatch)).overlay(Circle().stroke(.white.opacity(newest ? 1 : 0.4), lineWidth: newest ? 2 : 1))
                    .frame(width: newest ? 20 : 16, height: newest ? 20 : 16)
            } else if Prefs.bool(Prefs.statusSymbols), let status = state.agentStatus[item.id] {
                Image(systemName: status.symbol).font(.system(size: 11, weight: .bold)).transition(.scale.combined(with: .opacity))
            } else if let logo = item.logo {
                Image(logo).resizable().scaledToFit().frame(width: 13, height: 13).foregroundStyle(item.logoStyle)
            } else if let symbol, let caption = item.caption {
                VStack(spacing: 0) {
                    Image(systemName: symbol).font(.system(size: 10, weight: .medium)).contentTransition(.symbolEffect(.replace))
                    Text(caption).font(.system(size: 9.5, weight: .bold).monospacedDigit()).fixedSize()
                }
                .foregroundStyle(item.logoStyle)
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
                    .stroke(state.low.contains(item.id) ? StatusColors.failed : state.charging.contains(item.id) ? StatusColors.done : .white,
                            style: StrokeStyle(lineWidth: 2, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(.easeInOut(duration: 0.8), value: percent)
                // Where the window's time has got to: the arc short of the dot has room, past it runs ahead of the clock.
                if let elapsed = state.usage[item.id]?.first.flatMap({ windowElapsed($0) }) {
                    Circle().fill(.yellow)
                        .frame(width: 3, height: 3)
                        .padding(0.8)
                        .background(Circle().fill(.black))
                        .offset(y: -(Self.itemSize - 4) / 2)
                        .rotationEffect(.degrees(elapsed * 360))
                        .accessibilityHidden(true)
                }
                glyph
                if let color = state.agentStatus[item.id]?.color ?? (state.charging.contains(item.id) ? StatusColors.done : nil) {
                    Circle()
                        .stroke(color, lineWidth: 2)
                        .padding(-3.5)
                        .shadow(color: color, radius: 5)
                        .transition(.scale(scale: 1.4).combined(with: .opacity))
                }
            }
            .padding(2)
            .opacity(percent == nil && state.agentStatus[item.id] == nil ? 0.4 : 1)
            .modifier(Breathing(on: state.working.contains(item.id)))
        } else {
            glyph.opacity(item.choice && !state.active.contains(item.id) && state.drawerHovered != item.id ? 0.4 : 1)
                .overlay(alignment: .topTrailing) {
                    if item.dot {
                        Circle().fill(.white).frame(width: 5, height: 5).offset(x: 3, y: -2)
                            .transition(.scale.combined(with: .opacity))
                    }
                    if let count = item.count, count > 0 {
                        Text(count > 99 ? "99+" : "\(count)")
                            .font(.system(size: 8.5, weight: .heavy).monospacedDigit())
                            .foregroundStyle(item.hot ? .white : .black)
                            .fixedSize()   // the overlay offers only the icon's width, too little for two digits
                            .padding(.horizontal, 3).frame(minWidth: 12, minHeight: 12)
                            .background(item.hot ? StatusColors.waiting : .white, in: Capsule())
                            .contentTransition(.numericText(value: Double(count)))
                            .offset(x: 7, y: -6)
                            .transition(.scale.combined(with: .opacity))
                    }
                }
        }
    }

    private func label(_ item: BumpItem) -> String {
        if item.id == BumpItem.pomodoro {
            guard let end = state.usage[item.id]?.first?.resetsAt else { return String(localized: "Pomodoro\nClick to start \(Int(Prefs.double(Prefs.pomodoroMinutes))) min") }
            return String(localized: "Pomodoro\n\(max(1, Int((end.timeIntervalSinceNow / 60).rounded(.up)))) min left · click to stop")
        }
        if item.ring {
            let title = state.agentStatus[item.id].map { "\(item.id) · \($0.text)" } ?? item.id
            let head = [title] + [state.agentSessions[item.id]].compactMap { $0 }
            guard let windows = state.usage[item.id] else { return (head + [String(localized: "No data")]).joined(separator: "\n") }
            return (head + windows.map { w in
                let pct = "\(Int(w.percent.rounded()))%"
                guard !w.label.isEmpty else { return pct }
                return "\(localized(w.label))  \(pct)" + (w.resetsAt.map { String(localized: " · resets \(resetText($0))") } ?? "")
            }).joined(separator: "\n")
        }
        if BumpItem.music.contains(where: { $0.id == item.id }), let track = state.nowPlaying { return "\(localized(item.id))\n\(track)" }
        if item.choice { return (item.title ?? item.id) + (state.active.contains(item.id) ? (item.id.hasPrefix("airplay-") ? String(localized: "\nPlaying here") : String(localized: "\nCurrent output")) : "") }
        guard item.activeSymbol != nil else { return item.title ?? localized(item.id) }
        return localized("\(item.id) \(state.active.contains(item.id) ? "on" : "off")")
    }

    private func resetText(_ date: Date) -> String {
        date.timeIntervalSinceNow < 86_400
            ? date.formatted(.dateTime.hour().minute())
            : date.formatted(.dateTime.weekday(.abbreviated).hour().minute())
    }

    /// Label next to the hovered icon, shifted to that icon's row; grows out of the strip.
    @ViewBuilder private var bubble: some View {
        let text = hoveredLabel ?? lastLabel
        if !text.isEmpty {
            bubbleBody(text)
                // Applied on the next turn of the run loop: set during layout, it would chain several layout passes into one.
                .onGeometryChange(for: CGSize.self) { $0.size } action: { size in DispatchQueue.main.async { bubbleSize = size } }
                .onChange(of: hoveredLabel, initial: true) { _, new in if let new { lastLabel = new } }
                .accessibilityHidden(hoveredLabel == nil)
        }
    }

    private func windowCaption(_ window: UsageWindow) -> String {
        let reset = window.resetsAt.map { " · ↻ \(resetText($0))" } ?? ""
        return localized(window.label).lowercased() + reset
    }

    /// One model's limit in a line: name and percent, then when it resets, dimmed.
    private func modelLine(_ window: UsageWindow, near: Bool) -> Text {
        let figure = Text("\(window.label) \(Int(window.percent.rounded()))%").foregroundStyle(near ? StatusColors.failed : .white)
        let reset = Text(window.resetsAt.map { " · ↻ \(resetText($0))" } ?? "").foregroundStyle(.white.opacity(0.55))
        return Text("\(figure)\(reset)")
    }

    /// Bubble text grown out of the strip like a drawer (soft fillets where it meets the strip).
    /// Agents get their limits as large figures; everything else is plain text. `text` is the spoken / fallback form.
    private func bubbleBody(_ text: String) -> some View {
        let id = (state.drawerOwner == nil ? state.hovered : nil) ?? lastHovered
        let item = state.items.first { $0.id == id && $0.ring }
        let windows = item.flatMap { state.usage[$0.id] }?.filter { !$0.label.isEmpty } ?? []
        // Nothing in the bubble may be wider than the room the panel has for it.
        let room = Self.bubbleRoom - 40
        return Group {
            if let id, id.hasPrefix("GitHub "), let summary = GitHubMonitor.shared.summary {
                GitHubBubble(widget: id, summary: summary, room: room)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(text)
            } else if id == BumpItem.weather, let now = WeatherMonitor.shared.now {
                WeatherBubble(now: now)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(text)
            } else if id == BumpItem.calendar, let summary = state.calendar {
                CalendarBubble(summary: summary, room: room)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(text)
            } else if let item, !windows.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(state.agentStatus[item.id].map { "\(item.id) · \($0.text)" } ?? item.id)
                            .font(.callout.weight(.semibold))
                        if let sessions = state.agentSessions[item.id] {
                            Text(sessions).font(.caption).foregroundStyle(.white.opacity(0.55))
                                .lineLimit(1).truncationMode(.tail).frame(maxWidth: room, alignment: .leading)
                        }
                    }
                    HStack(alignment: .top, spacing: 22) {
                        ForEach(windows.filter { !$0.model }.prefix(2), id: \.label) { window in
                            VStack(alignment: .leading, spacing: 0) {
                                Text("\(Int(window.percent.rounded()))%")
                                    .font(.system(size: 26, weight: .semibold).monospacedDigit())
                                    .contentTransition(.numericText(value: window.percent))
                                    .animation(.spring(duration: 0.45), value: window.percent)
                                    .foregroundStyle(nearLimit([window], limit5h: Prefs.double(Prefs.limit5h), limitWeek: Prefs.double(Prefs.limitWeek)) ? StatusColors.failed : .white)
                                Text(windowCaption(window))
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.white.opacity(0.55))
                            }
                        }
                    }
                    // Limits of single models: one compact line each under the two main figures.
                    ForEach(windows.filter(\.model), id: \.label) { window in
                        let near = nearLimit([window], limit5h: Prefs.double(Prefs.limit5h), limitWeek: Prefs.double(Prefs.limitWeek))
                        modelLine(window, near: near)
                            .font(.caption.monospacedDigit())
                            .lineLimit(1).frame(maxWidth: room, alignment: .leading)
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(text)
            } else {
                Text(text).font(.callout.monospacedDigit()).frame(maxWidth: room, alignment: .leading)
            }
        }
        .fixedSize()
        // Moving to another icon blurs the old content out and the new one in, while the outline morphs around them.
        .id(id ?? "")
        .transition(.blurReplace)
        .animation(.easeOut(duration: 0.25), value: text)
        .onChange(of: state.hovered, initial: true) { _, new in if let new { lastHovered = new } }
        .padding(.horizontal, 12)
            .padding(.vertical, 6 + Self.fillet)
            .foregroundStyle(.white)
    }
}

/// Bubble of one GitHub widget: pull requests as a list, commits as a large figure, contributions as a grid of days.
private struct GitHubBubble: View {
    let widget: String
    let summary: GitHubSummary
    let room: CGFloat

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            switch widget {
            case BumpItem.ghReviews:
                Text("\(summary.reviewCount) to review").font(.callout.weight(.semibold))
                pulls(summary.reviews, more: summary.reviewCount - summary.reviews.count)
            case BumpItem.ghPulls:
                Text("\(summary.mineCount) open").font(.callout.weight(.semibold))
                pulls(summary.mine, more: summary.mineCount - summary.mine.count)
            case BumpItem.ghCommits:
                HStack(spacing: 12) {
                    Text("\(summary.commitsToday)").font(.system(size: 28, weight: .bold).monospacedDigit())
                    VStack(alignment: .leading, spacing: 1) {
                        Text("commits today").font(.callout.weight(.semibold))
                        if !summary.commitRepos.isEmpty {
                            Text(summary.commitRepos.joined(separator: " · ")).font(.caption).foregroundStyle(.white.opacity(0.55)).lineLimit(1)
                        }
                    }
                }
            default:
                HStack(alignment: .firstTextBaseline) {
                    Text("\(summary.yearTotal) in the last year").font(.callout.weight(.semibold))
                    Spacer(minLength: 12)
                    Text("\(summary.streak)-day streak").font(.caption).foregroundStyle(.white.opacity(0.55))
                }
                grid
            }
        }
        .frame(maxWidth: room, alignment: .leading)
        .fixedSize()
    }

    @ViewBuilder private func pulls(_ list: [GitHubPull], more: Int) -> some View {
        ForEach(list, id: \.number) { pull in
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Circle().fill(colour(pull)).frame(width: 7, height: 7)
                VStack(alignment: .leading, spacing: 0) {
                    Text(pull.title).font(.callout).lineLimit(1)
                    Text("\(pull.repo) #\(String(pull.number))\(note(pull))").font(.caption).foregroundStyle(.white.opacity(0.55)).lineLimit(1)
                }
            }
        }
        if more > 0 { Text("+\(more) more").font(.caption).foregroundStyle(.white.opacity(0.55)) }
    }

    /// Checks failed = the error colour, passed or approved = the finished colour, anything still open = the renewed colour.
    private func colour(_ pull: GitHubPull) -> Color {
        switch pull.checks {
        case "FAILURE", "ERROR": StatusColors.failed
        case "SUCCESS": pull.review == "CHANGES_REQUESTED" ? StatusColors.failed : StatusColors.done
        case nil: pull.review == "APPROVED" ? StatusColors.done : .white.opacity(0.4)
        default: StatusColors.renewed
        }
    }

    private func note(_ pull: GitHubPull) -> String {
        let review: String? = switch pull.review {
        case "APPROVED": String(localized: "approved")
        case "CHANGES_REQUESTED": String(localized: "changes requested")
        case "REVIEW_REQUIRED": String(localized: "waits for review")
        default: nil
        }
        let checks: String? = switch pull.checks {
        case "SUCCESS": String(localized: "checks ✓")
        case "FAILURE", "ERROR": String(localized: "checks ✕")
        case nil: nil
        default: String(localized: "checks running")
        }
        return [review, checks].compactMap { $0 }.map { " · " + $0 }.joined()
    }

    /// The last 15 weeks, a column per week, brighter with more contributions.
    private var grid: some View {
        let days = Array(summary.days.suffix(15 * 7))
        let top = max(days.max() ?? 1, 1)
        return LazyHGrid(rows: Array(repeating: GridItem(.fixed(8), spacing: 3), count: 7), spacing: 3) {
            ForEach(Array(days.enumerated()), id: \.offset) { _, count in
                RoundedRectangle(cornerRadius: 2)
                    .fill(count == 0 ? AnyShapeStyle(.white.opacity(0.12)) : AnyShapeStyle(StatusColors.done.opacity(0.35 + 0.65 * Double(count) / Double(top))))
                    .frame(width: 8, height: 8)
            }
        }
    }
}

/// Weather bubble: the sky and temperature now, the city, and today's high and low.
private struct WeatherBubble: View {
    let now: WeatherNow

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: now.symbol).symbolRenderingMode(.multicolor).font(.system(size: 24))
            Text("\(Int(now.temperature.rounded()))°").font(.system(size: 28, weight: .bold).monospacedDigit())
                .contentTransition(.numericText(value: now.temperature))
            VStack(alignment: .leading, spacing: 1) {
                Text(Prefs.string(Prefs.weatherCity).trimmingCharacters(in: .whitespaces)).font(.callout.weight(.semibold)).lineLimit(1)
                if let high = now.high, let low = now.low {
                    Text("↑ \(Int(high.rounded()))°  ↓ \(Int(low.rounded()))°").font(.caption.monospacedDigit()).foregroundStyle(.white.opacity(0.55))
                }
            }
        }
        .fixedSize()
    }
}

/// Calendar bubble: the day as a calendar leaf, the next event with the time left to it, the rest as a list.
private struct CalendarBubble: View {
    let summary: CalendarSummary
    let room: CGFloat

    var body: some View {
        TimelineView(.everyMinute) { context in
            VStack(alignment: .leading, spacing: 7) {
                HStack(alignment: .center, spacing: 12) {
                    VStack(spacing: 0) {
                        Text(context.date.formatted(.dateTime.weekday(.abbreviated)).uppercased())
                            .font(.system(size: 10, weight: .bold)).foregroundStyle(.red)
                        Text(context.date.formatted(.dateTime.day()))
                            .font(.system(size: 28, weight: .bold).monospacedDigit())
                    }
                    if let next = summary.events.first {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(calendarUntil(next, now: context.date))
                                .font(.caption.weight(.semibold)).foregroundStyle(StatusColors.waiting)
                            Text(next.title).font(.callout.weight(.semibold)).lineLimit(1)
                            if !next.allDay {
                                Text("\(next.start.formatted(date: .omitted, time: .shortened)) - \(next.end.formatted(date: .omitted, time: .shortened))")
                                    .font(.caption.monospacedDigit()).foregroundStyle(.white.opacity(0.55))
                            }
                        }
                    } else {
                        Text(summary.lines.first ?? "").font(.callout).foregroundStyle(.white.opacity(0.55))
                    }
                }
                if let call = joinableEvent(summary.events, now: context.date) {
                    Label("Click to join \(call.title)", systemImage: "video.fill")
                        .font(.caption.weight(.semibold)).foregroundStyle(StatusColors.done).lineLimit(1)
                }
                if summary.events.count > 1 {
                    Rectangle().fill(.white.opacity(0.12)).frame(height: 1)
                    ForEach(Array(summary.events.dropFirst().enumerated()), id: \.offset) { _, event in
                        HStack(spacing: 10) {
                            Text(event.allDay ? String(localized: "All day") : event.start.formatted(date: .omitted, time: .shortened))
                                .font(.caption.monospacedDigit()).foregroundStyle(.white.opacity(0.55))
                            Text(event.title).font(.callout).lineLimit(1)
                        }
                    }
                    if summary.more > 0 {
                        Text("+\(summary.more) more").font(.caption).foregroundStyle(.white.opacity(0.55))
                    }
                }
            }
            .frame(maxWidth: room, alignment: .leading)
        }
    }
}

/// With Reduce Motion on in macOS, every animation below becomes a short ease without bounce.
struct CalmMotion: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduce

    func body(content: Content) -> some View {
        content.transaction { if reduce, $0.animation != nil { $0.animation = .easeOut(duration: 0.15) } }
    }
}

/// Content of an extension rides on the outline (same row, same animation) and shows only where the outline already is.
private struct Revealed: ViewModifier {
    let edge: Edge
    let shown: NotchExt

    func body(content: Content) -> some View {
        content
            .mask { RevealShape(edge: edge, length: shown.length, height: shown.height) }
            .offset(y: shown.mid)
    }
}

/// The part of the content's frame the outline covers, counted from the strip's side.
/// A shape with animatable measures, like the outline itself, so both are redrawn from the same values each frame.
private struct RevealShape: Shape {
    let edge: Edge
    var length: CGFloat
    var height: CGFloat

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { .init(length, height) }
        set { length = newValue.first; height = newValue.second }
    }

    func path(in r: CGRect) -> Path {
        let width = max(0, length)
        return Path(CGRect(x: edge == .left ? r.minX : r.maxX - width, y: r.midY - max(0, height) / 2, width: width, height: max(0, height)))
    }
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

/// Something grown out of the strip's inner side: centre offset from the strip's middle, height (fillets included), length.
struct NotchExt: Equatable {
    var mid: CGFloat
    var height: CGFloat
    var length: CGFloat
}

/// Colours of Semi Glass.
enum StripTint: String, CaseIterable, Identifiable {
    case black, graphite, navy, babyBlue, plum, forest, wine
    var id: Self { self }

    var name: String {
        switch self {
        case .black: String(localized: "Black")
        case .graphite: String(localized: "Graphite")
        case .navy: String(localized: "Navy")
        case .babyBlue: String(localized: "Baby Blue")
        case .plum: String(localized: "Plum")
        case .forest: String(localized: "Forest")
        case .wine: String(localized: "Wine")
        }
    }

    /// A light wash painted over the glass; nil = the glass's own dark look. The system drops a glass tint in windows that are not key, as the strips never are.
    var layer: Color? { self == .black ? nil : swatch.opacity(0.22) }

    /// The full colour, as the circle in Settings shows it.
    var swatch: Color {
        let hex = switch self {
        case .black: "#101012"
        case .graphite: "#4A4F58"
        case .navy: "#1F3F8A"
        case .babyBlue: "#89CFF0"
        case .plum: "#6B2A80"
        case .forest: "#1F6B49"
        case .wine: "#8A2440"
        }
        return Color(hex: hex)
    }
}

/// The strip's surface in the look chosen in Settings: solid black, dark tinted glass or the system's plain glass.
struct StripSurface<S: Shape>: View {
    let shape: S
    @AppStorage(Prefs.stripStyle) private var style = "black"
    @AppStorage(Prefs.stripTint) private var tint = StripTint.black

    var body: some View {
        switch style {
        case "semi":
            Color.clear.glassEffect(tint.layer == nil ? .regular.tint(.black.opacity(0.45)) : .regular, in: shape)
                .overlay { if let layer = tint.layer { shape.fill(layer) } }
                .environment(\.colorScheme, .dark)
        case "glass": Color.clear.glassEffect(.regular, in: shape)
        default: shape.fill(.black)
        }
    }
}

/// The whole outline as one path: the strip glued to the screen edge plus the extension grown out of it.
/// Every measure animates, so the extension slides out of the strip and morphs between bubbles and drawers.
struct NotchOutline: Shape {
    let edge: Edge
    let taper: CGFloat
    let fillet: CGFloat
    var stripWidth: CGFloat
    var stripHeight: CGFloat
    var ext: NotchExt
    var openWidth: CGFloat = 0   // the strip stays this wide while something still reaches out of it

    var animatableData: AnimatablePair<AnimatablePair<CGFloat, CGFloat>, AnimatablePair<CGFloat, AnimatablePair<CGFloat, CGFloat>>> {
        get { .init(.init(stripWidth, stripHeight), .init(ext.mid, .init(ext.height, ext.length))) }
        set {
            stripWidth = newValue.first.first
            stripHeight = newValue.first.second
            ext = NotchExt(mid: newValue.second.first, height: newValue.second.second.first, length: newValue.second.second.second)
        }
    }

    func path(in r: CGRect) -> Path {
        // A retracting bubble takes the strip with it: the strip narrows only over the bubble's last points,
        // so no piece is left hanging next to a strip that is already a line.
        let stripWidth = max(stripWidth, min(openWidth, ext.length))
        let strip = CGRect(x: edge == .left ? r.minX : r.maxX - stripWidth, y: r.midY - stripHeight / 2, width: stripWidth, height: stripHeight)
        let path = SideNotchShape(edge: edge, taper: taper).path(in: strip)
        guard ext.length > fillet + 1, ext.height > 2 * fillet + 2 else { return path }
        let top = r.midY + ext.mid - ext.height / 2
        let body = CGRect(x: edge == .left ? strip.maxX : strip.minX - ext.length, y: top, width: ext.length, height: ext.height)
        // Reaches a little into the strip between the fillets, so the two never show a hairline between them.
        let join = CGRect(x: edge == .left ? strip.maxX - 3 : strip.minX - 1, y: top + fillet, width: 4, height: ext.height - 2 * fillet)
        return path.union(DrawerShape(edge: edge, fillet: fillet).path(in: body)).union(Path(join))
    }
}

/// The alert wave as one blurred layer under the whole outline, spreading up and down from its middle.
/// Under a glass surface the outline itself is cut out of the glow, leaving only the halo around the edge.
private struct OutlineGlow: View {
    let style: StripGlowStyle
    let outline: NotchOutline
    @AppStorage(Prefs.stripStyle) private var stripStyle = "black"

    var body: some View {
        TimelineView(.animation) { context in
            let (waving, spread, fade) = StripGlow.wave(style, at: context.date)
            if waving {
                outline.fill(style.color)
                    .mask { StripGlow.band(spread).frame(height: outline.stripHeight) }
                    .opacity(fade)
                    .blur(radius: 7)
            }
        }
        .overlay { if stripStyle != "black" { outline.fill(.black).blendMode(.destinationOut) } }
        .compositingGroup()
        .allowsHitTesting(false)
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
        let radius = min(14, (bottom - top) / 2, max(0, r.width - fillet))   // short while it slides out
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
            let side = BumpView.previewSize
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

/// Slow pulse of an agent's ring while the agent is in the middle of a turn.
private struct Breathing: ViewModifier {
    let on: Bool
    @Environment(\.accessibilityReduceMotion) private var still

    func body(content: Content) -> some View {
        content.phaseAnimator(on && !still ? [1.0, 1.14] : [1.0]) { view, scale in
            view.scaleEffect(scale)
        } animation: { _ in .easeInOut(duration: 0.9) }
    }
}
