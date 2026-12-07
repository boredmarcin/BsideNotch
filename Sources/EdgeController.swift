import AppKit
import SwiftUI

/// One borderless panel docked to a screen edge. Clicks pass through while collapsed.
@MainActor final class EdgeController {
    let edge: Edge
    let state = BumpState()
    private let panel: NSPanel

    init(edge: Edge) {
        self.edge = edge
        state.cards = [edge == .left ? BumpItem.controls : BumpItem.agents]
        panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = .statusBar
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.ignoresMouseEvents = true
        panel.acceptsMouseMovedEvents = true
        let host = NSHostingView(rootView: BumpView(edge: edge, state: state, onTap: { [weak self] id in self?.tap(id) }))
        host.sizingOptions = []
        panel.contentView = host
        reposition()
        panel.orderFrontRegardless()
    }

    // shortcut: primary screen only, multi-monitor support later.
    private var screenFrame: CGRect? { NSScreen.screens.first?.frame }

    func reposition() {
        guard let screen = screenFrame else { return }
        panel.setFrame(panelFrame(edge: edge, size: BumpView.panelSize, screen: screen), display: true)
    }

    /// Visible glass strip in screen coordinates; hover is measured against it, not the wider panel.
    private func stripFrame(_ screen: CGRect) -> CGRect {
        panelFrame(edge: edge, size: BumpView.stripSize(count: state.items.count, paged: state.cards.count > 1), screen: screen)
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
        withAnimation(BumpView.spring) {
            state.expanded = expanded
            if expanded { state.hud = nil } else { state.card = 0 }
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

    private var scrollSum: CGFloat = 0
    private var scrollLockedUntil = Date.distantPast

    /// Wheel or two-finger scroll over the open strip moves between cards, one card per gesture.
    func scroll(deltaY: CGFloat, at point: CGPoint) {
        guard state.expanded, state.cards.count > 1, let screen = screenFrame,
              stripFrame(screen).contains(point), Date() > scrollLockedUntil else { return }
        scrollSum += deltaY
        guard abs(scrollSum) > 12 else { return }
        let next = nextCard(state.card, count: state.cards.count, delta: scrollSum)
        scrollSum = 0
        scrollLockedUntil = Date().addingTimeInterval(0.45) // trackpad momentum would skip cards
        guard next != state.card else { return }
        withAnimation(BumpView.spring) {
            state.cardStep = next > state.card ? 1 : -1
            state.card = next
        }
    }

    /// Second card of the left strip: one ring per device battery.
    func setBatteries(_ batteries: [DeviceBattery]) {
        let items = batteries.prefix(BumpView.maxItems).map { BumpItem(id: $0.name, symbol: $0.symbol, ring: true) }
        for b in batteries { state.usage[b.name] = [UsageWindow(label: "", percent: b.percent, resetsAt: nil)] }
        let cards = items.isEmpty ? [BumpItem.controls] : [BumpItem.controls, Array(items)]
        guard cards.map({ $0.map(\.id) }) != state.cards.map({ $0.map(\.id) }) else { return }
        withAnimation(BumpView.spring) {
            state.cards = cards
            state.card = min(state.card, cards.count - 1)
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
