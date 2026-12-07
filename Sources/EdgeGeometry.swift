import CoreGraphics

enum Edge { case left, right }

/// Frame of a panel docked to `edge`, centred on `screen` and moved up or down by `position`
/// ("upper" / "lower": a fifth of the screen height; anything else: centred).
func panelFrame(edge: Edge, size: CGSize, screen: CGRect, position: String = "center") -> CGRect {
    let x = edge == .left ? screen.minX : screen.maxX - size.width
    let shift = position == "upper" ? screen.height / 5 : position == "lower" ? -screen.height / 5 : 0
    return CGRect(x: x, y: screen.midY + shift - size.height / 2, width: size.width, height: size.height)
}

/// True when the cursor is pushed against `edge` within the panel's vertical band.
func touchesEdge(_ point: CGPoint, edge: Edge, panel: CGRect, screen: CGRect) -> Bool {
    let atEdge = edge == .left ? point.x <= screen.minX + 1 : point.x >= screen.maxX - 1
    return atEdge && point.y >= panel.minY && point.y <= panel.maxY
}

/// Index of the item under `point` in a vertical stack of `count` items centred in `strip` (screen
/// coordinates, y up). Half of each gap belongs to the neighbouring item, so there are no dead zones.
func itemIndex(at point: CGPoint, strip: CGRect, count: Int, item: CGFloat, spacing: CGFloat) -> Int? {
    guard count > 0, point.x >= strip.minX, point.x <= strip.maxX else { return nil }
    let pitch = item + spacing
    let contentTop = strip.midY + (CGFloat(count) * pitch - spacing) / 2
    let index = Int(floor((contentTop - point.y + spacing / 2) / pitch))
    return (0..<count).contains(index) ? index : nil
}

/// Card after a scroll of `delta` (scrollingDeltaY; negative = content moves up = next card), clamped to the ends.
func nextCard(_ current: Int, count: Int, delta: CGFloat) -> Int {
    min(max(current + (delta < 0 ? 1 : -1), 0), count - 1)
}
