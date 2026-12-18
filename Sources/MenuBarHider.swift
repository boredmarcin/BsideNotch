import AppKit

/// Hides menu bar icons. The arrow item folds and unfolds the icons left of the separator item; icons are sorted
/// by ⌘-dragging them across the separator. Where MenuBarRestriction works, the apps owning those icons are taken
/// off the bar on every display. Elsewhere the separator is made too wide to fit, and the system takes it off the bar
/// together with every icon to its left (on a display without a camera housing they may land under the system's «).
@MainActor final class MenuBarHider: NSObject {
    static let shared = MenuBarHider()

    /// The app's own icon (MenuBarPanel); folded away with the others when it sits left of the separator.
    var ownIcon: NSStatusItem?
    private var arrow: NSStatusItem?
    private var separator: NSStatusItem?
    private var timer: Timer?
    private var folded = false

    /// Adds or removes the two items to match the setting; a new pair starts folded.
    func apply() {
        guard Prefs.bool(Prefs.menuHide), !Demo.on else {
            timer?.invalidate()
            [arrow, separator].compactMap { $0 }.forEach(NSStatusBar.system.removeStatusItem)
            arrow = nil
            separator = nil
            NotificationCenter.default.removeObserver(self)
            return
        }
        if arrow == nil {
            // A new item lands to the left of the ones before it, so the arrow is made first.
            let arrow = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
            arrow.autosaveName = "BsideNotchHiderArrow"
            arrow.button?.target = self
            arrow.button?.action = #selector(toggle)
            arrow.button?.setAccessibilityLabel(String(localized: "Show or hide menu bar icons"))
            let separator = NSStatusBar.system.statusItem(withLength: shownLength)
            separator.autosaveName = "BsideNotchHiderSeparator"
            separator.button?.alphaValue = 0.45   // a quiet line next to the icons
            separator.button?.setAccessibilityLabel(String(localized: "Menu bar icons separator"))
            self.arrow = arrow
            self.separator = separator
            set(folded: false)
            foldWhenPlaced(tries: 20)
        } else if !folded {
            schedule()   // the delay may have changed
        }
    }

    private let shownLength: CGFloat = 8

    /// A width the system hides rather than shows. An item wider than half the screen is ignored and hides nothing;
    /// a narrower one that still cannot fit beside the system's own icons goes off the bar with everything to its left.
    /// The system adds 16 pt around an item; 14 pt more is spare.
    /// shortcut: one separator sized for the narrowest display; on a wide display without a camera housing it may fit
    /// and hide nothing (the fold is then undone) - upgrade to several separators when that is tested on such a display.
    private var foldedLength: CGFloat {
        (NSScreen.screens.map(\.frame.width).min() ?? 1440) / 2 - 30
    }

    /// The system gives new items their place in the bar a moment after they are made; until then both sit at the same spot.
    private func foldWhenPlaced(tries: Int) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [self] in
            guard let arrow, let separator else { return }
            let placed = separator.button?.window?.frame.minX != arrow.button?.window?.frame.minX
            if placed || tries == 0 { set(folded: true) } else { foldWhenPlaced(tries: tries - 1) }
        }
    }

    @objc private func toggle() { set(folded: !folded) }

    /// Folding takes apps off the bar instead of pushing the separator out; needs Accessibility to find the icons.
    private var byApp: Bool { MenuBarRestriction.usable && AXIsProcessTrusted() }

    private func set(folded: Bool) {
        guard let arrow, let separator else { return }
        if byApp { return setByApp(folded: folded, arrow: arrow, separator: separator) }
        // With the separator dragged to the arrow's right, folding would take the arrow off the bar too.
        // Positions are only known while the separator is shown.
        let ordered = self.folded || (separator.button?.window?.frame.minX ?? 0) < (arrow.button?.window?.frame.minX ?? 0)
        self.folded = folded && ordered
        separator.length = self.folded ? foldedLength : shownLength
        separator.button?.image = self.folded ? nil : NSImage(systemSymbolName: "poweron", accessibilityDescription: nil)
        arrow.button?.image = NSImage(systemSymbolName: self.folded ? "chevron.left" : "chevron.right", accessibilityDescription: nil)
        log.info("menu bar icons: folded \(self.folded), separator left of arrow \(ordered), width \(separator.length)")
        if self.folded { verify() }
        schedule()
    }

    private func setByApp(folded: Bool, arrow: NSStatusItem, separator: NSStatusItem) {
        self.folded = folded
        arrow.button?.image = NSImage(systemSymbolName: folded ? "chevron.left" : "chevron.right", accessibilityDescription: nil)
        schedule()
        guard folded else {
            separator.length = shownLength
            separator.button?.image = NSImage(systemSymbolName: "poweron", accessibilityDescription: nil)
            ownIcon?.length = NSStatusItem.variableLength
            return MenuBarRestriction.shared.fold(apps: [], items: [])
        }
        findLeft { [self] left in
            guard self.folded else { return }
            // Positions are not known yet (just after launch) or the separator sits right of the arrow: stay unfolded.
            guard let left else {
                self.folded = false
                if let arrow = self.arrow, let separator = self.separator { setByApp(folded: false, arrow: arrow, separator: separator) }
                return
            }
            log.info("menu bar icons: folded by app, \(left.apps.count) apps, \(left.items.count) system items, own icon \(left.own)")
            self.separator?.length = 0
            self.separator?.button?.image = nil   // a zero-length item still draws its image
            if left.own { ownIcon?.length = 0 }
            MenuBarRestriction.shared.fold(apps: left.apps, items: left.items)
        }
    }

    /// An app started while icons are folded: once its icon has a place in the bar, it is folded too if it sits left of the separator.
    func appStarted() {
        guard folded, byApp else { return }
        // Twice, for apps that put up their icon a while after they start.
        for delay in [2.0, 6.0] { DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [self] in
            guard folded else { return }
            findLeft { [self] left in
                guard self.folded, let left, !left.apps.isEmpty || !left.items.isEmpty else { return }
                log.info("menu bar icons: refolded after an app started, \(left.apps.count) apps left of the separator")
                MenuBarRestriction.shared.foldMore(apps: left.apps, items: left.items)
            }
        } }
    }

    /// Reads the icons left of the separator off the main thread (Accessibility calls may wait on other apps).
    private func findLeft(_ done: @escaping @MainActor ((apps: Set<String>, items: Set<Int>, own: Bool)?) -> Void) {
        let labels = (separator?.button?.accessibilityLabel() ?? "", arrow?.button?.accessibilityLabel() ?? "", ownIcon?.button?.accessibilityLabel() ?? "")
        DispatchQueue.global(qos: .userInitiated).async {
            let left = MenuBarIcons.left(of: labels.0, rightmost: labels.1, own: labels.2)
            DispatchQueue.main.async { done(left) }
        }
    }

    /// A hidden item's window is no longer visible. When the separator still shows (it fitted, or the system ignored it)
    /// or the arrow went with it, the fold is undone, so no icon is lost and no empty gap stays in the bar.
    private func verify() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [self] in
            guard folded, !byApp, let arrow, let separator else { return }
            let hidden = { (item: NSStatusItem) in !(item.button?.window?.occlusionState.contains(.visible) ?? true) }
            log.info("menu bar icons: separator hidden \(hidden(separator)), arrow hidden \(hidden(arrow))")
            if !hidden(separator) || hidden(arrow) { folded = false; set(folded: false) }
        }
    }

    /// Another app has a menu open (a window at the menu level).
    private var menuOpen: Bool {
        let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[CFString: Any]] ?? []
        return windows.contains {
            ($0[kCGWindowLayer] as? Int) == Int(CGWindowLevelForKey(.popUpMenuWindow)) && ($0[kCGWindowOwnerPID] as? pid_t) != getpid()
        }
    }

    /// Folds the icons again after the chosen delay; waits on while the pointer is still in the menu bar, a menu is open,
    /// a mouse button is down or ⌘ is held, so an icon being dragged across the separator is never folded away.
    private func schedule() {
        timer?.invalidate()
        let seconds = Prefs.double(Prefs.menuHideSeconds)
        guard !folded, seconds > 0 else { return }
        timer = Timer.scheduledTimer(withTimeInterval: seconds, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                let inMenuBar = NSScreen.screens.contains { $0.frame.contains(NSEvent.mouseLocation) && NSEvent.mouseLocation.y >= $0.visibleFrame.maxY }
                let busy = inMenuBar || self.menuOpen || NSEvent.pressedMouseButtons != 0 || NSEvent.modifierFlags.contains(.command)
                if busy { self.schedule() } else { self.set(folded: true) }
            }
        }
    }
}

/// Reads the menu bar icons through Accessibility: each app reports its own status items with their positions.
enum MenuBarIcons {
    /// Numbers the menu bar uses for its own items, by their Accessibility identifier.
    static let systemItems = ["battery": 0, "bluetooth": 1, "clock": 2, "display": 3, "textinput": 4,
                              "sound": 5, "wifi": 6, "controlcenter": 8, "screen-mirroring": 9]

    /// Apps (by bundle identifier, BsideNotch excluded) and numbered system items with an icon left of this app's item
    /// labelled `separator`, and whether this app's item labelled `own` is too; nil when the separator is not found
    /// or is not left of the item labelled `rightmost`.
    nonisolated static func left(of separator: String, rightmost: String, own: String) -> (apps: Set<String>, items: Set<Int>, own: Bool)? {
        let edges = DispatchQueue.main.sync { NSScreen.screens.map { $0.frame.minX..<$0.frame.maxX } }
        let x = { (e: AXUIElement) in Self.x(e, edges) }
        let mine = statusItems(of: getpid())
        let position = { (label: String) in mine.first(where: { string($0, kAXDescriptionAttribute) == label }).flatMap(x) }
        guard let edge = position(separator), let end = position(rightmost), edge < end else { return nil }
        var apps: Set<String> = []
        var items: Set<Int> = []
        for app in NSWorkspace.shared.runningApplications where app.processIdentifier != getpid() {
            guard let id = app.bundleIdentifier else { continue }
            if id == "com.apple.MenuBarAgent" {
                for item in systemItemElements(of: app.processIdentifier) where (x(item) ?? edge) < edge {
                    let name = string(item, kAXIdentifierAttribute)?.replacingOccurrences(of: "com.apple.menuextra.", with: "") ?? ""
                    if let number = systemItems[name] { items.insert(number) }
                }
            } else if statusItems(of: app.processIdentifier).contains(where: { (x($0) ?? edge) < edge }) {
                apps.insert(id)
            }
        }
        return (apps, items, (position(own) ?? edge) < edge)
    }

    private nonisolated static func element(_ pid: pid_t) -> AXUIElement {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.25)   // an app that hangs must not stall the fold
        return app
    }

    private nonisolated static func value(_ e: AXUIElement, _ name: String) -> CFTypeRef? {
        var v: CFTypeRef?
        return AXUIElementCopyAttributeValue(e, name as CFString, &v) == .success ? v : nil
    }

    private nonisolated static func string(_ e: AXUIElement, _ name: String) -> String? { value(e, name) as? String }

    private nonisolated static func children(_ e: AXUIElement) -> [AXUIElement] {
        value(e, kAXChildrenAttribute) as? [AXUIElement] ?? []
    }

    /// How far left of its display's right edge an item sits. Items are reported on different displays (the menu bar's
    /// own items on one, apps' on another), and the bar is laid out the same on each, so this compares across them.
    private nonisolated static func x(_ e: AXUIElement, _ edges: [Range<CGFloat>]) -> CGFloat? {
        guard let v = value(e, kAXPositionAttribute), CFGetTypeID(v) == AXValueGetTypeID() else { return nil }
        var p = CGPoint.zero
        AXValueGetValue(v as! AXValue, .cgPoint, &p)
        let right = edges.first { p.x >= $0.lowerBound && p.x < $0.upperBound }?.upperBound ?? 0
        return p.x - right
    }


    private nonisolated static func statusItems(of pid: pid_t) -> [AXUIElement] {
        guard let bar = value(element(pid), kAXExtrasMenuBarAttribute), CFGetTypeID(bar) == AXUIElementGetTypeID() else { return [] }
        return children(bar as! AXUIElement)
    }

    /// The menu bar's own items (battery, clock...) carry an identifier; they sit a few levels down its tree.
    private nonisolated static func systemItemElements(of pid: pid_t) -> [AXUIElement] {
        var found: [AXUIElement] = []
        func walk(_ e: AXUIElement, _ depth: Int) {
            if string(e, kAXIdentifierAttribute)?.hasPrefix("com.apple.menuextra.") == true { found.append(e); return }
            if depth < 4 { children(e).forEach { walk($0, depth + 1) } }
        }
        walk(element(pid), 0)
        return found
    }
}
