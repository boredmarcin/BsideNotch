import AppKit
import OSLog
import SwiftUI

let log = Logger(subsystem: "com.boredmarcin.BsideNotch", category: "app")

extension NSPanel {
    /// Shows a SwiftUI view in a panel of a set size. The view sits in a plain container, so its size never drives the panel's:
    /// as the content view, it could send the window into an endless constraint pass (a crash).
    func setFixedContent(_ host: NSHostingView<some View>) {
        host.sizingOptions = []
        let container = NSView(frame: NSRect(origin: .zero, size: frame.size))
        host.frame = container.bounds
        host.autoresizingMask = [.width, .height]
        container.addSubview(host)
        contentView = container
    }
}

/// One borderless panel docked to a screen edge. Clicks pass through while collapsed.
@MainActor final class EdgeController {
    let edge: Edge
    let state = BumpState()
    private let panel: NSPanel

    init(edge: Edge) {
        self.edge = edge
        panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = .statusBar
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.ignoresMouseEvents = true
        panel.acceptsMouseMovedEvents = true
        let host = NSHostingView(rootView: BumpView(edge: edge, state: state,
                                                    onTap: { [weak self] id in self?.tap(id) },
                                                    onDrop: { [weak self] urls in self?.drop(urls) },
                                                    onRemove: { [weak self] id in self?.removeFile(id) }))
        panel.setFixedContent(host)
        state.cards = edge == .left ? leftCards() : rightCards()
        reposition()
        if enabled {
            panel.orderFrontRegardless()
            greet()
        }
        if edge == .right {
            Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in Task { @MainActor in self?.pruneTray() } }
        }
    }

    /// Launch glow: shows that the app has started.
    private func greet() {
        state.greeting = true
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(3))
            self?.state.greeting = false
        }
    }

    private var enabled: Bool { Prefs.bool(edge == .left ? Prefs.leftEnabled : Prefs.rightEnabled) && !Prefs.frontExcluded }

    private var calendar: CalendarSummary?   // nil = no calendar access yet

    /// Right strip cards: AI agents (with the tray and pomodoro), then the calendar one scroll down.
    private func rightCards() -> [[BumpItem]] { cards(Prefs.rightLayout, defaults: Layouts.right) }

    /// Pages from the layout set in Settings; modules that are off or have nothing to show leave no gap,
    /// and what does not fit on a page goes on to an extra one right after it.
    private func cards(_ key: String, defaults: [LayoutEntry]) -> [[BumpItem]] {
        let cards = layoutPages(parseLayout(Prefs.string(key), defaults: defaults))
            .flatMap { splitPage($0.filter { Prefs.moduleOn($0, edge: edge == .left ? "left" : "right") }.map(moduleItems), max: BumpView.maxItems) }
        return cards.isEmpty ? [[]] : cards
    }

    private func moduleItems(_ module: String) -> [BumpItem] {
        switch module {
        case "agents":
            let hidden = Prefs.list(Prefs.hiddenAgents)
            return Prefs.agentOrderList.filter { !hidden.contains($0) }.compactMap { id in BumpItem.agents.first { $0.id == id } }
        case "tray" where Prefs.bool(Prefs.fileTray) && !trayFiles.isEmpty:
            return [BumpItem(id: BumpItem.tray, symbol: "tray.full.fill", title: trayFiles.count == 1 ? String(localized: "Tray\n1 file") : String(localized: "Tray\n\(trayFiles.count) files"))]
        case "pomodoro" where showsPomodoro:
            return [BumpItem(id: BumpItem.pomodoro, symbol: "timer", ring: true)]
        case "calendar" where Prefs.bool(Prefs.calendar):
            let lines = calendar?.lines ?? [String(localized: "Click to allow calendar access")]
            return [BumpItem(id: BumpItem.calendar, symbol: "calendar", title: ([String(localized: "Today") + " · " + Date().formatted(.dateTime.weekday(.wide).day().month(.wide))] + lines).joined(separator: "\n"), dot: calendar?.dot ?? false)]
        case "cpu":
            let text = cpu.map { "\(Int($0.rounded()))%" }
            return [BumpItem(id: BumpItem.cpu, symbol: "cpu", title: String(localized: "Processor") + "\n" + (text ?? "…"), caption: text ?? "…")]
        case "ram":
            let percent = memory.map { "\(Int((Double($0.used) / Double($0.total) * 100).rounded()))%" }
            let detail = memory.map { m in
                let size = { (bytes: UInt64) in bytes.formatted(.byteCount(style: .memory)) }
                return String(localized: "\(percent ?? "") · \(size(m.used)) of \(size(m.total))")
            }
            return [BumpItem(id: BumpItem.ram, symbol: "memorychip", title: String(localized: "Memory") + "\n" + (detail ?? "…"), caption: percent ?? "…")]
        case "net":
            let rate = { (bytes: Double) in Int64(bytes).formatted(.byteCount(style: .decimal)) + "/s" }
            let detail = net.map { "↓ \(rate($0.down))  ↑ \(rate($0.up))" }
            return [BumpItem(id: BumpItem.net, symbol: "arrow.up.arrow.down", title: String(localized: "Network") + "\n" + (detail ?? "…"), caption: net.map { shortRate($0.down) } ?? "…")]
        case "picker":
            return [BumpItem(id: BumpItem.picker, symbol: "eyedropper", title: String(localized: "Color picker") + "\n" + String(localized: "Click, then pick a colour on screen"))]
        case "weather":
            let now = WeatherMonitor.shared.now
            let city = Prefs.string(Prefs.weatherCity).trimmingCharacters(in: .whitespaces)
            let lines = now.map { ["\(city)", "\(Int($0.temperature.rounded()))°"] } ?? [String(localized: "Weather"), city.isEmpty ? String(localized: "Type a city in Settings > Calendar & Weather")
                : WeatherMonitor.shared.missing ? String(localized: "City not found") : String(localized: "Checking…")]
            return [BumpItem(id: BumpItem.weather, symbol: now?.symbol ?? "cloud.sun.fill", title: lines.joined(separator: "\n"), caption: now.map { "\(Int($0.temperature.rounded()))°" })]
        case "ghReviews", "ghPulls", "ghCommits", "ghContributions":
            guard Prefs.bool(Prefs.github) || Demo.on else { return [] }
            return [gitHubItem(module)]
        case "output" where outputs.count > 1:
            let device = outputs.first { $0.id == AudioOutputs.current }
            return [BumpItem(id: BumpItem.output, symbol: device?.symbol ?? "speaker.wave.2", title: device.map { String(localized: "Output\n\($0.name)") } ?? String(localized: "Output"))]
        case "silent": return BumpItem.controls
        case "mic": return [BumpItem(id: BumpItem.mic, symbol: "mic.fill", activeSymbol: "mic.slash.fill")]
        case "mirror" where Prefs.bool(Prefs.mirror): return [BumpItem(id: BumpItem.mirror, symbol: "person.crop.circle")]
        case "awake": return [BumpItem(id: BumpItem.awake, symbol: "cup.and.saucer", activeSymbol: "cup.and.heat.waves.fill")]
        case "privacy" where Prefs.bool(Prefs.privacyGlow):
            return (camera ? [BumpItem(id: "Camera in use", symbol: "video.fill", logoStyle: AnyShapeStyle(Color.green))] : [])
                + (mic ? [BumpItem(id: "Microphone in use", symbol: "mic.fill", logoStyle: AnyShapeStyle(Color.orange))] : [])
        case "music" where Prefs.bool(Prefs.musicCard):
            let playing = airPlay.filter(\.selected).map(\.name).joined(separator: ", ")
            return BumpItem.music + (airPlay.count > 1 ? [BumpItem(id: BumpItem.airPlay, symbol: "airplayaudio", title: "AirPlay\n\(playing)")] : [])
        case "batteries" where Prefs.bool(Prefs.batteryCard): return batteryItems
        default: return []
        }
    }

    /// One widget of the GitHub page; until an account answers, its bubble says where to set it up.
    private func gitHubItem(_ module: String) -> BumpItem {
        let summary = GitHubMonitor.shared.summary
        let setUp = String(localized: "Set up in Settings > GitHub")
        switch module {
        case "ghReviews":
            let lines = summary.map { s in [String(localized: "\(s.reviewCount) to review")] + s.reviews.map { "\($0.title) (\($0.repo))" } } ?? [String(localized: "Review requests"), setUp]
            return BumpItem(id: BumpItem.ghReviews, symbol: "eye", title: lines.joined(separator: "\n"), count: summary?.reviewCount, hot: true)
        case "ghPulls":
            let lines = summary.map { s in [String(localized: "\(s.mineCount) open")] + s.mine.map { "\($0.title) (\($0.repo))" } } ?? [String(localized: "My pull requests"), setUp]
            return BumpItem(id: BumpItem.ghPulls, symbol: "arrow.triangle.pull", title: lines.joined(separator: "\n"), count: summary?.mineCount)
        case "ghCommits":
            let line = summary.map { String(localized: "\($0.commitsToday) commits today") } ?? [String(localized: "Commits today"), setUp].joined(separator: "\n")
            return BumpItem(id: BumpItem.ghCommits, symbol: "smallcircle.filled.circle", title: line, count: summary?.commitsToday)
        default:
            let line = summary.map { String(localized: "\($0.yearTotal) in the last year") } ?? [String(localized: "Contributions"), setUp].joined(separator: "\n")
            return BumpItem(id: BumpItem.ghContributions, symbol: "square.grid.3x3.fill", title: line)
        }
    }

    func refreshCards() { updateRightCards() }

    private func updateRightCards() {
        let cards = rightCards()
        let look = { (cards: [[BumpItem]]) in cards.map { $0.map { "\($0.id)|\($0.dot)|\($0.count ?? -1)|\($0.symbol ?? "")|\($0.title ?? "")" } } }
        guard look(cards) != look(state.cards) else { return }
        withAnimation(BumpView.spring) {
            state.cards = cards
            state.card = min(state.card, cards.count - 1)
        }
    }

    func setCalendar(_ summary: CalendarSummary?) {
        calendar = summary
        state.calendar = summary
        updateRightCards()
    }

    var onCalendarTap: () -> Void = {}
    var onAgentTap: (String) -> Void = { _ in }
    var onPomodoroTap: () -> Void = {}

    /// Pomodoro ring: elapsed share of the session; nil = not running.
    func setPomodoro(progress: Double?, endsAt: Date?) {
        if let progress { state.usage[BumpItem.pomodoro] = [UsageWindow(label: "", percent: progress * 100, resetsAt: endsAt)] }
        else { state.usage[BumpItem.pomodoro] = nil }
    }

    var showsPomodoro: Bool { Prefs.string(Prefs.pomodoroEdge) == (edge == .left ? "left" : "right") }

    func applyPrefs() {
        if edge == .right {
            updateRightCards()
            publishStatus()   // an agent hidden while it waits stops glowing
        } else {
            updateLeftCards()
        }
        if enabled {
            reposition()
            if !panel.isVisible { panel.orderFrontRegardless() }
        } else if panel.isVisible {
            log.notice("close: strip turned off or app excluded")
            setExpanded(false)
            panel.orderOut(nil)
        }
        updateAlert()
    }

    /// Outer edge of the whole desktop, or the menu bar display when the user prefers it.
    private var screenFrame: CGRect? {
        let frames = NSScreen.screens.map(\.frame)
        return Prefs.string(Prefs.stripDisplay) == "main" ? frames.first : outerScreen(frames, edge: edge)
    }

    /// New place (display change, position setting): close first, the pointer is reconciled on its next move.
    func reposition() {
        guard let screen = screenFrame else { return }
        let frame = panelFrame(edge: edge, size: BumpView.panelSize, screen: screen, position: Prefs.string(Prefs.stripPosition))
        // Any setting change lands here, and the camera turning on reports new screen parameters that shift
        // the frame by half a point; only a real move closes the strip.
        let old = panel.frame
        guard abs(frame.minX - old.minX) >= 2 || abs(frame.minY - old.minY) >= 2
              || abs(frame.width - old.width) >= 2 || abs(frame.height - old.height) >= 2 else { return }
        if state.expanded { log.notice("close: panel moved \(self.panel.frame.debugDescription, privacy: .public) -> \(frame.debugDescription, privacy: .public)"); setExpanded(false) }
        state.approach = 0
        panel.setFrame(frame, display: true)
    }

    /// Visible strip in screen coordinates; hover is measured against it, not the wider panel.
    private func stripFrame(_ screen: CGRect) -> CGRect {
        panelFrame(edge: edge, size: BumpView.stripSize(count: state.items.count), screen: screen, position: Prefs.string(Prefs.stripPosition))
    }

    /// Where an open strip stays open: the tallest card's strip plus a margin, at least as large as the area
    /// that opens it (otherwise a move there opens and the next one closes), and stable across card changes.
    private func keepOpenFrame(_ screen: CGRect) -> CGRect {
        let tallest = state.cards.map(\.count).max() ?? state.items.count
        return panelFrame(edge: edge, size: BumpView.stripSize(count: tallest), screen: screen, position: Prefs.string(Prefs.stripPosition))
            .insetBy(dx: -12, dy: -40)
    }

    func mouseMoved(to point: CGPoint) {
        guard enabled, let screen = screenFrame else { return }
        let strip = stripFrame(screen)
        // The screenshot drawer sits over this edge: the pointer on it belongs to the drawer, not the strip.
        if ScreenshotTool.shared.covers(point) {
            if state.expanded { setExpanded(false) }
            return
        }
        if !state.expanded, touchesEdge(point, edge: edge, panel: strip, screen: screen) {
            setExpanded(true)
        } else if state.expanded, NSEvent.pressedMouseButtons & 1 == 0, !keepOpenFrame(screen).contains(point),   // not mid-drag (a file going out of the tray)
                  !(drawerFrame(strip)?.insetBy(dx: -12, dy: -12).contains(point) ?? false) {
            log.notice("close: pointer \(point.debugDescription, privacy: .public) left keep \(self.keepOpenFrame(screen).debugDescription, privacy: .public) drawer \((self.drawerFrame(strip)?.debugDescription ?? "-"), privacy: .public) owner \(self.state.drawerOwner ?? "-", privacy: .public)")
            setExpanded(false)
        }
        // Clicks next to the open strip (the bubble's room) go to the windows below.
        let overStrip = state.expanded && (strip.insetBy(dx: -2, dy: -2).contains(point)
            || (drawerFrame(strip)?.insetBy(dx: 0, dy: -4).contains(point) ?? false))
        if panel.ignoresMouseEvents == overStrip { panel.ignoresMouseEvents = !overStrip }
        // The hairline swells as the cursor nears it, so the strip is easy to find.
        let near = state.expanded ? 0 : (approach(point, edge: edge, strip: strip, screen: screen) * 20).rounded() / 20
        if near != state.approach { withAnimation(.spring(duration: 0.25)) { state.approach = near } }
        updateHover(point, strip: strip)
    }

    /// Hover from our own mouse tracking: SwiftUI onHover in this non-activating panel fired late or not at all.
    private func updateHover(_ point: CGPoint, strip: CGRect) {
        let index = state.expanded && !state.dropTargeted   // no bubbles while a file is dragged over the strip
            ? itemIndex(at: point, strip: strip, count: state.items.count, item: BumpView.itemSize, spacing: BumpView.spacing)
            : nil
        var id = index.map { state.items[$0].id }
        // The mirror stays open in the gaps between icons; on another icon it gives way to that icon's label.
        if id == nil, state.drawerOwner == BumpItem.mirror, state.expanded, strip.insetBy(dx: -2, dy: 0).contains(point) { id = BumpItem.mirror }
        var inDrawer: String?
        if let drawer = drawerFrame(strip), drawer.insetBy(dx: 0, dy: -4).contains(point) {
            id = state.drawerOwner   // the drawer stays open while the pointer is in it
            var icons = drawer.insetBy(dx: 0, dy: -4)
            if drawerLook.header > 0 { icons.size.height -= drawerLook.header + BumpView.drawerPad }   // the header on top is no icon
            if state.drawerOwner != BumpItem.mirror { inDrawer = drawerIndex(at: point, drawer: icons, count: state.drawer.count,
                                   item: drawerLook.item, spacing: drawerLook.spacing, pad: BumpView.drawerPad).map { state.drawer[$0].id } }
        }
        let drawer = id.map(drawerItems) ?? []
        guard id != state.hovered || inDrawer != state.drawerHovered || drawer.map(\.id) != state.drawer.map(\.id) else { return }
        if (id != nil && id != state.hovered && id != state.drawerOwner) || (inDrawer != nil && inDrawer != state.drawerHovered) { Haptics.tick() }
        // No bounce while a drawer resizes: an overshoot would pull it away from the strip.
        withAnimation(.spring(duration: 0.25, bounce: state.drawerOwner == nil ? 0.3 : 0)) {
            state.hovered = id
            state.drawerHovered = inDrawer
            state.drawer = drawer
            state.drawerOwner = drawer.isEmpty ? nil : id
        }
    }

    /// Icons that open a side drawer, and what is in it.
    private func drawerItems(for id: String) -> [BumpItem] {
        switch id {
        case BumpItem.output: outputItems()
        case BumpItem.airPlay: airPlayItems()
        case BumpItem.mirror: [BumpItem(id: "mirror-view")]
        case BumpItem.tray: trayItems()
        case BumpItem.picker: Prefs.list(Prefs.pickedColors).map { BumpItem(id: "colour-\($0)", title: $0, swatch: $0) }
        default: []
        }
    }

    private var trayFiles: [URL] = []
    private var trayAdded: [URL: Date] = [:]
    private var trayOffset = 0   // files hidden on the newest side when a long tray is scrolled back
    static let trayVisible = 5

    /// The tray's drawer: the files that fit; the fades tell that more wait on that side (scroll to reach them).
    private func trayItems() -> [BumpItem] {
        let window = trayWindow(count: trayFiles.count, offset: trayOffset, visible: Self.trayVisible)
        trayOffset = window.offset
        state.drawerOlder = window.range.lowerBound > 0
        state.drawerNewer = window.offset > 0
        return trayFiles[window.range].map { BumpItem(id: "file-\($0.path)", title: $0.lastPathComponent, file: $0) }
    }

    private func scrollTray(older: Bool) {
        let before = trayOffset
        trayOffset += older ? 1 : -1
        withAnimation(BumpView.spring) { state.drawer = trayItems() }
        if trayOffset != before { Haptics.step() }   // trayItems clamps the offset at both ends
    }

    private func addFiles(_ urls: [URL]) {
        for url in urls where !trayFiles.contains(url) { trayFiles.append(url); trayAdded[url] = Date() }
        updateRightCards()
    }

    /// Drops the files that have waited longer than the tray keeps them.
    private func pruneTray() {
        let minutes = Prefs.double(Prefs.trayMinutes), now = Date()
        let old = trayFiles.filter { trayExpired(added: trayAdded[$0] ?? now, now: now, minutes: minutes) }
        guard !old.isEmpty else { return }
        old.forEach(forget)
        if state.drawerOwner == BumpItem.tray {
            if trayFiles.isEmpty { state.drawer = []; state.drawerOwner = nil } else { state.drawer = trayItems() }
        }
        updateRightCards()
    }

    /// Takes a file out of the tray. Shots live in our own folder only for the tray, so leaving it deletes them.
    private func forget(_ url: URL) {
        if url.deletingLastPathComponent() == ScreenshotTool.folder { try? FileManager.default.removeItem(at: url) }
        trayFiles.removeAll { $0 == url }
        trayAdded[url] = nil
    }

    private func drop(_ urls: [URL]) {
        Haptics.bump()
        log.notice("drop \(urls.count) file(s) on \(self.edge == .left ? "left" : "right", privacy: .public)")
        if edge == .left {
            guard Prefs.bool(Prefs.airDrop), let airDrop = NSSharingService(named: .sendViaAirDrop) else { return }
            NSApp.activate()
            airDrop.perform(withItems: urls)
        } else {
            guard Prefs.bool(Prefs.fileTray) else { return }
            addFiles(urls)
        }
    }

    /// A screenshot taken with the shortcut: waits in the tray like a dropped file.
    func addToTray(_ url: URL) {
        guard edge == .right, Prefs.bool(Prefs.fileTray) else { return }
        addFiles([url])
    }

    private func removeFile(_ id: String) {
        trayFiles.filter { "file-\($0.path)" == id }.forEach(forget)
        if trayFiles.isEmpty { state.drawer = []; state.drawerOwner = nil } else { state.drawer = drawerItems(for: BumpItem.tray) }
        updateRightCards()
    }

    private var outputs: [AudioOutputs.Device] = []
    private var airPlay: [AirPlayDevice] = []   // speakers of the Music app; empty while it is not running

    private func airPlayItems() -> [BumpItem] {
        airPlay.map { BumpItem(id: "airplay-\($0.name)", symbol: $0.symbol, title: $0.name, choice: true) }
    }

    private func refreshAirPlay() {
        NowPlaying.airPlay { [weak self] devices in
            guard let self, devices != self.airPlay else { return }
            self.airPlay = devices
            if self.edge == .left { self.updateLeftCards() } else { self.updateRightCards() }
            if self.state.drawerOwner == BumpItem.airPlay { self.state.drawer = self.airPlayItems() }
            self.state.active = self.state.active.filter { !$0.hasPrefix("airplay-") }.union(devices.filter(\.selected).map { "airplay-\($0.name)" })
        }
    }

    private func outputItems() -> [BumpItem] {
        outputs.map { BumpItem(id: "output-\($0.id)", symbol: $0.symbol, title: $0.name, choice: true) }
    }

    /// Screen frame of the open output drawer, nil when closed.
    private func drawerFrame(_ strip: CGRect) -> CGRect? {
        if state.drawerOwner == BumpItem.mirror {
            let side = BumpView.mirrorSize + 2 * BumpView.drawerPad
            return CGRect(x: edge == .left ? strip.maxX : strip.minX - side, y: strip.midY - side / 2, width: side, height: side)
        }
        guard !state.drawer.isEmpty, let row = state.items.firstIndex(where: { $0.id == state.drawerOwner }) else { return nil }
        return sideDrawerFrame(strip: strip, edge: edge, row: row, rows: state.items.count, count: state.drawer.count,
                               item: drawerLook.item, spacing: drawerLook.spacing, pad: BumpView.drawerPad,
                               straight: strip.height - 2 * BumpView.taper, fillet: BumpView.fillet, header: drawerLook.header, minWidth: drawerLook.minWidth,
                               rowPitch: BumpView.itemSize + BumpView.spacing)
    }

    /// Tray thumbnails are larger than other drawers' icons; the colour picker's are smaller, under a header.
    private var drawerLook: (item: CGFloat, spacing: CGFloat, header: CGFloat, minWidth: CGFloat) { BumpView.drawerLook(state.drawerOwner) }

    private var cpu: Double?
    private var memory: (used: UInt64, total: UInt64)?
    private var cpuTicks: [UInt32]?
    private var net: (down: Double, up: Double)?
    private var netBytes: (at: Date, bytes: [String: NetBytes])?
    private var loadTimer: Timer?

    /// Processor and memory are read only while the strip is open and one of them is on it: every two seconds, nothing in the background.
    private func watchLoad(_ on: Bool) {
        loadTimer?.invalidate()
        loadTimer = nil
        guard on, edge == .left, ["cpu", "ram", "net"].contains(where: { Prefs.moduleOn($0, edge: "left") }) else { return }
        cpuTicks = SystemLoad.cpuTicks()   // the first reading only sets the starting point
        net = nil   // the speed from the last time the strip was open says nothing about now
        netBytes = (Date(), SystemLoad.networkBytes())
        readLoad()
        loadTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.readLoad() }
        }
    }

    private func readLoad() {
        if let old = cpuTicks, let new = SystemLoad.cpuTicks() {
            cpu = cpuLoad(from: old, to: new) ?? cpu
            cpuTicks = new
        }
        memory = SystemLoad.memory()
        if Prefs.moduleOn("net", edge: "left"), let old = netBytes {
            let now = (at: Date(), bytes: SystemLoad.networkBytes())
            if let rate = networkRate(from: old.bytes, to: now.bytes, seconds: now.at.timeIntervalSince(old.at)) { net = rate; netBytes = now }
        }
        updateLeftCards()
    }

    /// Puts a picked (or recent) colour on the clipboard, moves it to the front of the recent ones and confirms it at the pointer.
    private func copyColour(_ hex: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(hex, forType: .string)
        UserDefaults.standard.set(recentColors(Prefs.list(Prefs.pickedColors), adding: hex).joined(separator: "\n"), forKey: Prefs.pickedColors)
        if state.drawerOwner == BumpItem.picker { withAnimation(BumpView.spring) { state.drawer = drawerItems(for: BumpItem.picker) } }
        Haptics.bump()
        log.info("colour copied \(hex, privacy: .public)")
        showPickedBadge(hex: hex)
    }

    /// A badge by the pointer, where the colour was picked: the colour, a check and its code; gone after a moment.
    private func showPickedBadge(hex: String) {
        let host = NSHostingView(rootView: PickedBadge(color: Color(hex: hex), hex: hex))
        let size = host.fittingSize
        let at = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(at, $0.frame, false) } ?? NSScreen.main
        let frame = badgeFrame(at: at, size: size, screen: screen?.frame ?? .infinite)
        let panel = NSPanel(contentRect: frame,
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .popUpMenu
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.ignoresMouseEvents = true
        panel.setFixedContent(host)
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { $0.duration = 0.12; panel.animator().alphaValue = 1 }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.3) {
            NSAnimationContext.runAnimationGroup({ $0.duration = 0.3; panel.animator().alphaValue = 0 }) { panel.orderOut(nil) }
        }
    }

    private func setExpanded(_ expanded: Bool) {
        if expanded != state.expanded { watchLoad(expanded) }
        if expanded && !state.expanded { Haptics.bump() }
        if !expanded {
            panel.ignoresMouseEvents = true
            scrollGate.reset()
        }
        withAnimation(BumpView.spring) {
            state.expanded = expanded
            if expanded { state.hud = nil; state.event = nil } else { trayOffset = 0; state.card = 0; state.hovered = nil; state.drawer = []; state.drawerHovered = nil; state.drawerOwner = nil }
        }
        if expanded { refreshToggles() }
    }

    private func refreshToggles() {
        if edge == .left {   // outputs come and go (headphones, displays)
            outputs = Prefs.bool(Prefs.audioCard) ? AudioOutputs.list() : []
            updateLeftCards()
            if state.drawerOwner == BumpItem.output { state.drawer = outputItems() }
        }
        if state.cards.joined().contains(where: { $0.id == BumpItem.music[0].id }) { refreshTrack(after: 0); refreshAirPlay() }
        var active: Set<String> = Volume.muted ? [BumpItem.silent] : []
        if KeepAwake.on { active.insert(BumpItem.awake) }
        if Microphone.muted { active.insert(BumpItem.mic) }
        if let current = AudioOutputs.current { active.insert("output-\(current)") }
        active.formUnion(airPlay.filter(\.selected).map { "airplay-\($0.name)" })
        state.active = active
    }

    /// Players switch tracks a moment after the key, so the title is read a little later.
    private func refreshTrack(after delay: Double) {
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            NowPlaying.fetch { track in
                guard let self, track != self.state.nowPlaying else { return }
                withAnimation(.spring(duration: 0.25)) { self.state.nowPlaying = track }
            }
        }
    }

    private func tap(_ id: String) {
        switch id {
        case BumpItem.silent:
            Volume.setMuted(!Volume.muted)
            refreshToggles()
        case "Previous": NowPlaying.control(.previous); refreshTrack(after: 0.6)
        case "Play / Pause": NowPlaying.control(.play); refreshTrack(after: 0.6)
        case "Next": NowPlaying.control(.next); refreshTrack(after: 0.6)
        case BumpItem.calendar:
            if let link = state.calendar.flatMap({ joinableEvent($0.events, now: Date()) })?.link { NSWorkspace.shared.open(link) } else { onCalendarTap() }
        case BumpItem.weather:
            if let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.weather") { NSWorkspace.shared.open(app) }
        case BumpItem.ghReviews: NSWorkspace.shared.open(URL(string: "https://github.com/pulls/review-requested")!)
        case BumpItem.ghPulls: NSWorkspace.shared.open(URL(string: "https://github.com/pulls")!)
        case BumpItem.ghCommits, BumpItem.ghContributions:
            if let login = GitHubMonitor.shared.summary?.login, let url = URL(string: "https://github.com/\(login)") { NSWorkspace.shared.open(url) }
        case BumpItem.awake:
            KeepAwake.set(!KeepAwake.on)
            refreshToggles()
        case BumpItem.mic:
            Microphone.setMuted(!Microphone.muted)
            refreshToggles()
        case BumpItem.pomodoro: onPomodoroTap()
        case BumpItem.picker:
            NSColorSampler().show { [weak self] color in
                guard let self, let rgb = color?.usingColorSpace(.sRGB) else { return }
                copyColour(rgbHex(rgb.redComponent, rgb.greenComponent, rgb.blueComponent))
            }
        case let id where id.hasPrefix("colour-"): copyColour(String(id.dropFirst("colour-".count)))
        case let id where AgentActivityMonitor.agents.contains(id): onAgentTap(id)
        case let id where id.hasPrefix("file-"):
            if let file = trayFiles.first(where: { "file-\($0.path)" == id }) { NSWorkspace.shared.open(file) }
        case let id where id.hasPrefix("airplay-"):
            let name = String(id.dropFirst("airplay-".count))
            NowPlaying.setAirPlay(name, selected: !state.active.contains(id)) { [weak self] in self?.refreshAirPlay() }
        case let id where id.hasPrefix("output-"):
            if let device = UInt32(id.dropFirst("output-".count)) { AudioOutputs.select(device) }
            refreshToggles()
        default: break
        }
    }

    private var batteryItems: [BumpItem] = []
    private var camera = false
    private var mic = false

    /// Left strip: the hairline turns green while a camera is on, orange while a microphone is (like the menu bar dots),
    /// and the open strip shows which.
    func setSensors(camera: Bool, mic: Bool) {
        self.camera = camera
        self.mic = mic
        let on = Prefs.bool(Prefs.privacyGlow)   // read on every poll, so turning it off in Settings clears the colour
        let colour: Color? = !on ? nil : camera ? .green : mic ? .orange : nil
        if colour != state.steady { withAnimation(.easeInOut(duration: 0.6)) { state.steady = colour } }
        updateLeftCards()
    }

    /// Left strip cards from the layout set in Settings.
    private func leftCards() -> [[BumpItem]] { cards(Prefs.leftLayout, defaults: Layouts.left) }

    private func updateLeftCards() {
        let cards = leftCards()
        let look = { (cards: [[BumpItem]]) in cards.map { $0.map { "\($0.id)|\($0.symbol ?? "")|\($0.title ?? "")" } } }
        guard look(cards) != look(state.cards) else { return }
        withAnimation(BumpView.spring) {
            state.cards = cards
            state.card = min(state.card, cards.count - 1)
        }
    }

    private var scrollGate = ScrollGate()
    private var swipeGate = ScrollGate()

    /// Wheel or two-finger scroll over the open strip moves between cards, one card per gesture.
    func scroll(_ event: NSEvent, at point: CGPoint) {
        // Gesture boundaries reset the gate wherever the pointer is, so a gesture begun beside the strip cannot block the next.
        if !event.phase.isDisjoint(with: [.began, .ended, .cancelled]) { scrollGate.reset(); swipeGate.reset() }
        // On the music card a sideways two-finger swipe changes the track: left = next, right = previous.
        if state.expanded, event.hasPreciseScrollingDeltas, abs(event.scrollingDeltaX) > abs(event.scrollingDeltaY),
           state.items.contains(where: { $0.id == "Next" }), let screen = screenFrame, keepOpenFrame(screen).contains(point) {
            guard let delta = swipeGate.feed(delta: event.scrollingDeltaX, inGesture: !event.phase.isEmpty,
                                             momentum: !event.momentumPhase.isEmpty, now: Date()) else { return }
            Haptics.step()
            return tap(delta < 0 ? "Next" : "Previous")
        }
        // Over an open tray that does not fit, scrolling moves through its files instead of the cards.
        let longTray = state.drawerOwner == BumpItem.tray && trayFiles.count > Self.trayVisible
        guard state.expanded, state.cards.count > 1 || longTray, let screen = screenFrame, keepOpenFrame(screen).contains(point),
              let delta = scrollGate.feed(delta: event.scrollingDeltaY, precise: event.hasPreciseScrollingDeltas,
                                          inGesture: !event.phase.isEmpty, momentum: !event.momentumPhase.isEmpty, now: Date())
        else { return }
        if longTray { return scrollTray(older: delta < 0) }
        let next = nextCard(state.card, count: state.cards.count, delta: delta)
        guard next != state.card else { return }
        Haptics.step()
        withAnimation(BumpView.spring) {
            state.cardStep = next > state.card ? 1 : -1
            state.card = next
        }
        updateHover(point, strip: stripFrame(screen))
    }

    /// Right strip: agent usage; an agent near a limit gets a red ring and the strip the red alert wave.
    func setUsage(_ agent: String, _ windows: [UsageWindow]) {
        if let old = state.usage[agent], limitRenewed(old: old, new: windows) { mark(agent, .renewed) }
        state.usage[agent] = ringOrder(windows, mode: Prefs.string(Prefs.ringWindow))
        let near = nearLimit(windows, limit5h: Prefs.double(Prefs.limit5h), limitWeek: Prefs.double(Prefs.limitWeek))
        if near && state.cards.joined().contains(where: { $0.id == agent }) { state.low.insert(agent) } else { state.low.remove(agent) }
        updateAlert()
    }

    private var previewing = false
    private var flashClear: Task<Void, Never>?

    private var recentStatus: [String: AgentStatus] = [:]   // finished / failed, kept 15 s per agent
    private var statusClear: [String: Task<Void, Never>] = [:]
    private var waitingAgents: Set<String> = []

    /// Right strip: blue glow while an agent waits; green / red waves when one finishes / fails.
    /// The open strip marks which agent it was with a coloured outline around its logo.
    func setActivity(waiting: Set<String>, signal: AgentActivityMonitor.Signal?, sessions: [String: String], working: Set<String>) {
        let hidden = Set(Prefs.list(Prefs.hiddenAgents))
        if !waiting.subtracting(waitingAgents).subtracting(hidden).isEmpty { Haptics.agent(.waiting) }
        waitingAgents = waiting
        state.working = working
        state.agentSessions = sessions
        AppModel.shared.agentSessions = sessions
        if let signal, !hidden.contains(signal.agent) { mark(signal.agent, signal.signal == .done ? .done : .failed) }
        publishStatus()
    }

    /// Waves in the status colour, then the hairline and the agent's logo outline keep it for 15 s.
    private func mark(_ agent: String, _ status: AgentStatus) {
        recentStatus[agent] = status
        Haptics.agent(status)
        flash(status.color)
        statusClear[agent]?.cancel()
        statusClear[agent] = Task { [weak self] in
            try? await Task.sleep(for: .seconds(15))
            guard !Task.isCancelled else { return }
            self?.recentStatus[agent] = nil
            self?.publishStatus()
        }
        publishStatus()
    }

    private func publishStatus() {
        let hidden = Prefs.list(Prefs.hiddenAgents)
        var status = recentStatus
        for agent in waitingAgents { status[agent] = .waiting }
        status = status.filter { !hidden.contains($0.key) }
        withAnimation(.easeInOut(duration: 0.6)) {
            state.waiting = status.values.contains(.waiting)
            state.agentStatus = status
        }
        AppModel.shared.agentStatus = status
        WidgetFeed.publish()
    }

    /// Right strip: an agent finished (green) or failed (red) - waves from the middle, then a coloured hairline for 15 s.
    func flash(_ color: Color) {
        guard enabled else { return }
        state.flash = StripGlowStyle(color: color, start: Date(), waves: 3, base: 1)
        flashClear?.cancel()
        flashClear = Task { [weak self] in
            try? await Task.sleep(for: .seconds(15))
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 1)) { self?.state.flash = nil }
        }
    }

    private func updateAlert() {
        let on = previewing || (enabled && Prefs.bool(Prefs.alertWave) && !state.low.isEmpty)
        if state.alert != on { state.alert = on }
    }

    /// Settings "Preview Alert": the red wave for a few seconds.
    func previewAlert() {
        guard enabled else { return }
        previewing = true
        updateAlert()
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(6))
            self?.previewing = false
            self?.updateAlert()
        }
    }

    private var announcedAt: [String: Date] = [:]   // device name -> last notice, so the battery diff does not repeat it
    private var lastNotice: (name: String, connected: Bool, at: Date)?

    /// Connect/disconnect notice; the ring shows only once a battery level for the device is known.
    func announceDevice(name: String, symbol: String, connected: Bool) {
        guard !Demo.on, name != "Mac", enabled, Prefs.bool(connected ? Prefs.announceConnect : Prefs.announceDisconnect),
              !Prefs.list(Prefs.hiddenDevices).contains(name) else { return }
        if let last = announcedAt[name], Date().timeIntervalSince(last) < 15, state.event?.item.id == name,
           state.event?.leaving == !connected { return }
        // The same event comes from several sources (Bluetooth link, battery list, audio output), and they name
        // the device a little differently ("AirPods Max" / "AirPods Max (Marcin)").
        if let last = lastNotice, last.connected == connected, Date().timeIntervalSince(last.at) < 8,
           sameDevice(last.name, name) { return }
        lastNotice = (name, connected, Date())
        announcedAt[name] = Date()
        log.notice("announce \(connected ? "connected" : "disconnected", privacy: .public) \(name)")
        let item = BumpItem(id: name, symbol: symbol, ring: state.usage[name] != nil)
        showEvent(BumpEvent(item: item, text: connected ? String(localized: "\(name) connected") : String(localized: "\(name) disconnected"), leaving: !connected))
    }

    private func announcedRecently(_ name: String) -> Bool {
        announcedAt[name].map { Date().timeIntervalSince($0) < 15 } ?? false
    }

    private var lowLastRead: Set<String> = []
    private var knownDevices: Set<String>?   // connection keys; nil until the first read, so startup announces nothing
    private var lastBatteries: [DeviceBattery] = []

    /// Second card of the left strip: one ring per device battery. Also raises the low-battery glow
    /// and announces devices that appeared since the last read.
    func setBatteries(_ batteries: [DeviceBattery]) {
        let items = batteries.map { BumpItem(id: $0.name, symbol: $0.symbol, ring: true) }
        // A device counts as low only on two reads in a row: one odd reading (e.g. right after it wakes) is ignored.
        let lowNow = Set(batteries.filter(\.low).map(\.name))
        let low = lowNow.intersection(lowLastRead)
        lowLastRead = lowNow
        if !low.subtracting(state.low).isEmpty {
            log.notice("low battery: \(batteries.filter { low.contains($0.name) }.map { "\($0.name) \(Int($0.percent))%" }.joined(separator: ", "))")
        }
        state.low = low
        state.charging = Set(batteries.filter(\.charging).map(\.name))
        updateAlert()
        // A reconnect gets a new power source id, so it is announced even if no read saw the device gone.
        let key = { (b: DeviceBattery) in "\(b.name)#\(b.connection ?? "")" }
        // Fallback for devices Bluetooth notifications miss (BLE); skipped when already announced from there.
        if let known = knownDevices, let added = batteries.first(where: { !known.contains(key($0)) && !announcedRecently($0.name) }) {
            announceDevice(name: added.name, symbol: added.symbol, connected: true)
        } else if knownDevices != nil,
                  let gone = lastBatteries.first(where: { old in !batteries.contains { $0.name == old.name } && !announcedRecently(old.name) }) {
            announceDevice(name: gone.name, symbol: gone.symbol, connected: false)
        }
        knownDevices = Set(batteries.map(key))
        lastBatteries = batteries
        for b in batteries { state.usage[b.name] = [UsageWindow(label: b.charging ? "Charging" : "", percent: b.percent, resetsAt: nil)] }
        if let event = state.event, !event.item.ring, state.usage[event.item.id] != nil, !event.leaving {
            state.event?.item.ring = true   // battery level arrived while the notice is still showing
        }
        batteryItems = items
        updateLeftCards()
    }

    private var eventHide: Task<Void, Never>?

    /// Slides the strip out with one announced item (no mouse interaction) for a moment.
    func showEvent(_ event: BumpEvent) {
        guard !state.expanded else { return }
        withAnimation(.spring(duration: 0.4, bounce: 0.25)) { state.event = event }
        eventHide?.cancel()
        eventHide = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.4))
            guard !Task.isCancelled else { return }
            withAnimation(BumpView.spring) { self?.state.event = nil }
        }
    }

    private var hudHide: Task<Void, Never>?

    /// Slides the strip out with a level bar (no mouse interaction) and hides it after a moment.
    func showHUD(_ hud: HUD) {
        guard !state.expanded else { return refreshToggles() }
        withAnimation(.spring(duration: 0.3, bounce: 0.25)) { state.hud = hud }
        hudHide?.cancel()
        hudHide = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.5))
            guard !Task.isCancelled else { return }
            withAnimation(.spring(duration: 0.3)) { self?.state.hud = nil }
        }
    }
}

/// What the colour picker shows where the colour was picked.
private struct PickedBadge: View {
    let color: Color
    let hex: String
    @State private var shown = false

    var body: some View {
        HStack(spacing: 8) {
            Circle().fill(color).frame(width: 18, height: 18).overlay(Circle().stroke(.white.opacity(0.5), lineWidth: 1))
            Text(hex).font(.system(size: 13, weight: .semibold).monospaced())
            Image(systemName: "checkmark.circle.fill").foregroundStyle(StatusColors.done)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 12).frame(height: 34)
        .background(StripSurface(shape: Capsule()))
        .environment(\.colorScheme, .dark)
        .scaleEffect(shown ? 1 : 0.6)
        .onAppear { withAnimation(.spring(duration: 0.35, bounce: 0.45)) { shown = true } }
    }
}
