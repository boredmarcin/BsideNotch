import AppKit
import SwiftUI

/// One borderless panel docked to a screen edge. Clicks pass through while collapsed.
@MainActor final class EdgeController {
    let edge: Edge
    private let items: [BumpItem]
    private let state = BumpState()
    private let panel: NSPanel

    init(edge: Edge) {
        self.edge = edge
        items = edge == .left ? BumpItem.controls : BumpItem.agents
        panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = .statusBar
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.ignoresMouseEvents = true
        panel.acceptsMouseMovedEvents = true
        let host = NSHostingView(rootView: BumpView(edge: edge, items: items, state: state, onTap: { [weak self] id in self?.tap(id) }))
        host.sizingOptions = []
        panel.contentView = host
        reposition()
        panel.orderFrontRegardless()
    }

    // shortcut: primary screen only, multi-monitor support later.
    private var screenFrame: CGRect? { NSScreen.screens.first?.frame }

    func reposition() {
        guard let screen = screenFrame else { return }
        panel.setFrame(panelFrame(edge: edge, size: BumpView.panelSize(count: items.count), screen: screen), display: true)
    }

    /// Visible glass strip in screen coordinates; hover is measured against it, not the wider panel.
    private func stripFrame(_ screen: CGRect) -> CGRect {
        panelFrame(edge: edge, size: BumpView.stripSize(count: items.count), screen: screen)
    }

    func mouseMoved(to point: CGPoint) {
        guard let screen = screenFrame else { return }
        let strip = stripFrame(screen)
        if !state.expanded, touchesEdge(point, edge: edge, panel: strip, screen: screen) {
            setExpanded(true)
        } else if state.expanded, !strip.insetBy(dx: -12, dy: -12).contains(point) {
            setExpanded(false)
        }
    }

    private func setExpanded(_ expanded: Bool) {
        panel.ignoresMouseEvents = !expanded
        withAnimation(.spring(duration: 0.3, bounce: 0.2)) {
            state.expanded = expanded
            if expanded { state.hud = nil }
        }
        if expanded { refreshToggles() }
    }

    private func refreshToggles() {
        state.active = Volume.muted ? [BumpItem.silent] : []
    }

    private func tap(_ id: String) {
        guard id == BumpItem.silent else { return }
        Volume.setMuted(!Volume.muted)
        refreshToggles()
    }

    private var hudHide: Task<Void, Never>?

    /// Slides the strip out with a level bar (no mouse interaction) and hides it after a moment.
    func showHUD(_ hud: HUD) {
        guard !state.expanded else { return refreshToggles() }
        withAnimation(.spring(duration: 0.25, bounce: 0.15)) { state.hud = hud }
        hudHide?.cancel()
        hudHide = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.5))
            guard !Task.isCancelled else { return }
            withAnimation(.spring(duration: 0.3)) { self?.state.hud = nil }
        }
    }
}
