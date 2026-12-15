import AppKit

/// Hides menu bar icons. A separator item is made too wide to fit in the menu bar; the system then takes it
/// off the bar together with every icon to its left. The arrow item to its right folds and unfolds them;
/// icons are sorted by ⌘-dragging them across the separator.
@MainActor final class MenuBarHider: NSObject {
    static let shared = MenuBarHider()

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

    @objc private func screensChanged() { if folded { set(folded: true) } }

    private func set(folded: Bool) {
        guard let arrow, let separator else { return }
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

    /// A hidden item's window is no longer visible. When the separator still shows (it fitted, or the system ignored it)
    /// or the arrow went with it, the fold is undone, so no icon is lost and no empty gap stays in the bar.
    private func verify() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [self] in
            guard folded, let arrow, let separator else { return }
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
