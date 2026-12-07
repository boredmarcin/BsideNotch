import CoreGraphics

enum Edge { case left, right }

/// Frame of a panel docked to `edge`, vertically centered on `screen`.
func panelFrame(edge: Edge, size: CGSize, screen: CGRect) -> CGRect {
    let x = edge == .left ? screen.minX : screen.maxX - size.width
    return CGRect(x: x, y: screen.midY - size.height / 2, width: size.width, height: size.height)
}

/// True when the cursor is pushed against `edge` within the panel's vertical band.
func touchesEdge(_ point: CGPoint, edge: Edge, panel: CGRect, screen: CGRect) -> Bool {
    let atEdge = edge == .left ? point.x <= screen.minX + 1 : point.x >= screen.maxX - 1
    return atEdge && point.y >= panel.minY && point.y <= panel.maxY
}
