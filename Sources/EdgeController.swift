import AppKit
import SwiftUI

/// One borderless panel docked to a screen edge. Clicks pass through while collapsed.
@MainActor final class EdgeController {
    let edge: Edge
    private let state = BumpState()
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
        let host = NSHostingView(rootView: BumpView(edge: edge, state: state))
        host.sizingOptions = []
        panel.contentView = host
        reposition()
        panel.orderFrontRegardless()
    }

    // shortcut: primary screen only, multi-monitor support later.
    private var screenFrame: CGRect? { NSScreen.screens.first?.frame }

    func reposition() {
        guard let screen = screenFrame else { return }
        panel.setFrame(panelFrame(edge: edge, size: BumpView.expandedSize, screen: screen), display: true)
    }

    func mouseMoved(to point: CGPoint) {
        guard let screen = screenFrame else { return }
        if !state.expanded, touchesEdge(point, edge: edge, panel: panel.frame, screen: screen) {
            setExpanded(true)
        } else if state.expanded, !panel.frame.insetBy(dx: -8, dy: -8).contains(point) {
            setExpanded(false)
        }
    }

    private func setExpanded(_ expanded: Bool) {
        panel.ignoresMouseEvents = !expanded
        withAnimation(.spring(duration: 0.3, bounce: 0.2)) { state.expanded = expanded }
    }
}
