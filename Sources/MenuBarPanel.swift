import AppKit
import SwiftUI

/// Menu bar icon and its window: a glass panel that hangs straight off the menu bar, under the icon.
@MainActor final class MenuBarPanel: NSObject {
    private final class Panel: NSPanel {
        override var canBecomeKey: Bool { true }
    }

    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private var panel: Panel?
    private var clickMonitor: Any?
    private var closedAt = Date.distantPast

    override init() {
        super.init()
        item.button?.target = self
        item.button?.action = #selector(toggle)
        item.button?.setAccessibilityLabel("BsideNotch")
        MenuBarHider.shared.ownIcon = item
        trackIcon()
    }

    /// The icon gets a dot while an update is available.
    private func trackIcon() {
        withObservationTracking {
            item.button?.image = AppModel.shared.update == nil ? menuBarIcon : menuBarIconUpdate
        } onChange: { [weak self] in
            Task { @MainActor in self?.trackIcon() }
        }
    }

    @objc func toggle() {
        if panel != nil { close(); return }
        // A click on the icon first takes key from the open panel (closing it); that same click must not reopen it.
        guard Date().timeIntervalSince(closedAt) > 0.25, let anchor = item.button?.window?.frame else { return }
        let display = item.button?.window?.screen ?? NSScreen.main
        let screen = display?.frame ?? .zero
        let top = display.map { $0.visibleFrame.maxY } ?? anchor.minY   // bottom edge of the menu bar
        let host = NSHostingView(rootView: MenuBarView(close: { [weak self] in self?.close() }))
        // The window's content is cut to the glass's rounded shape, so nothing of it shows in the square corners.
        host.wantsLayer = true
        host.layer?.cornerRadius = 16
        host.layer?.cornerCurve = .continuous
        host.layer?.masksToBounds = true
        host.safeAreaRegions = []   // no inset for the menu bar: the glass starts at the panel's top edge
        let size = host.fittingSize
        let x = min(max(anchor.midX - size.width / 2, screen.minX + 8), screen.maxX - size.width - 8)
        let panel = Panel(contentRect: NSRect(x: x, y: top - size.height, width: size.width, height: size.height),
                          styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .popUpMenu
        panel.contentView = host
        // Fades in while dropping the last few points from under the menu bar.
        let rest = panel.frame
        panel.alphaValue = 0
        panel.setFrame(rest.offsetBy(dx: 0, dy: 8), display: false)
        panel.makeKeyAndOrderFront(nil)
        NSAnimationContext.runAnimationGroup {
            $0.duration = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : 0.18
            $0.timingFunction = CAMediaTimingFunction(name: .easeOut)
            panel.animator().alphaValue = 1
            panel.animator().setFrame(rest, display: true)
        }
        DispatchQueue.main.async { panel.invalidateShadow() }   // the shadow follows the rounded content once it is drawn
        log.info("menu panel: top \(top) anchor \(anchor.minY) frame \(panel.frame.debugDescription, privacy: .public)")
        self.panel = panel
        item.button?.highlight(true)
        NotificationCenter.default.addObserver(self, selector: #selector(resigned), name: NSWindow.didResignKeyNotification, object: panel)
        clickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            MainActor.assumeIsolated { self?.close() }
        }
        Task { await AppModel.shared.refreshTokens() }
    }

    @objc private func resigned() { close() }

    func close() {
        guard let panel else { return }
        NotificationCenter.default.removeObserver(self, name: NSWindow.didResignKeyNotification, object: panel)
        if let clickMonitor { NSEvent.removeMonitor(clickMonitor) }
        clickMonitor = nil
        NSAnimationContext.runAnimationGroup({ $0.duration = 0.12; panel.animator().alphaValue = 0 },
                                             completionHandler: { MainActor.assumeIsolated { panel.orderOut(nil) } })
        self.panel = nil
        closedAt = Date()
        item.button?.highlight(false)
    }
}
