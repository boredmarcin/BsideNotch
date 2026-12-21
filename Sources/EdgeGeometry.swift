import CoreGraphics
import Foundation

enum Edge { case left, right }

/// Frame of a panel docked to `edge`, centred on `screen` and moved up or down by `position`
/// ("upper" / "lower": a fifth of the screen height; anything else: centred).
func panelFrame(edge: Edge, size: CGSize, screen: CGRect, position: String = "center") -> CGRect {
    let x = edge == .left ? screen.minX : screen.maxX - size.width
    let shift = position == "upper" ? screen.height / 5 : position == "lower" ? -screen.height / 5 : 0
    return CGRect(x: x, y: screen.midY + shift - size.height / 2, width: size.width, height: size.height)
}

/// True when the cursor is within `reach` points of `edge` on this screen and inside the strip's vertical
/// band; a negative `slack` leaves out the thin tapered ends. Bounds are inclusive: a cursor pushed against
/// the right edge sits on maxX.
func touchesEdge(_ point: CGPoint, edge: Edge, panel: CGRect, screen: CGRect, reach: CGFloat = 6, slack: CGFloat = -24) -> Bool {
    let distance = edge == .left ? point.x - screen.minX : screen.maxX - point.x
    return distance >= -1 && distance <= reach && point.y >= panel.minY - slack && point.y <= panel.maxY + slack
}

/// Screen whose `edge` is the outer edge of the whole desktop, where the cursor stops; a side that
/// touches another display would let it slip across. Ties go to the earlier screen (menu bar first).
func outerScreen(_ screens: [CGRect], edge: Edge) -> CGRect? {
    edge == .left ? screens.min { $0.minX < $1.minX } : screens.max { $0.maxX < $1.maxX }
}

/// 0...1 as the cursor nears the strip's edge within `reach` points (inside its vertical band), else 0.
func approach(_ point: CGPoint, edge: Edge, strip: CGRect, screen: CGRect, reach: CGFloat = 40) -> CGFloat {
    let distance = edge == .left ? point.x - screen.minX : screen.maxX - point.x
    guard distance >= -1, point.y >= strip.minY - 40, point.y <= strip.maxY + 40 else { return 0 }
    return max(0, min(1, 1 - distance / reach))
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

/// Side drawer attached to row `row` of the strip, growing from its inner edge into the screen (screen coordinates, y up).
/// Offset of a drawer's centre from the strip's centre, kept where the strip's side is straight:
/// a drawer reaching into the S-curves would leave a notch where its fillet meets the curving strip.
/// `half` is the drawer's half height including its fillets, `straight` the length of the strip's straight side.
/// Selection in view points (origin bottom-left) -> the same area in image pixels (origin top-left), whole pixels, inside the image.
func pixelCrop(_ rect: CGRect, view: CGSize, image: CGSize) -> CGRect {
    let sx = image.width / view.width, sy = image.height / view.height
    let scaled = CGRect(x: rect.minX * sx, y: (view.height - rect.maxY) * sy, width: rect.width * sx, height: rect.height * sy)
    return scaled.integral.intersection(CGRect(origin: .zero, size: image))
}

/// A tray file is dropped once it has waited `minutes`; 0 keeps it until the app quits.
func trayExpired(added: Date, now: Date, minutes: Double) -> Bool {
    minutes > 0 && now.timeIntervalSince(added) >= minutes * 60
}

/// Part of a long tray that fits in the drawer: `visible` files ending `offset` files before the newest one.
/// The offset comes back clamped, so removing files never leaves the window past the list.
func trayWindow(count: Int, offset: Int, visible: Int) -> (range: Range<Int>, offset: Int) {
    let offset = min(max(offset, 0), max(0, count - visible))
    let end = count - offset
    return (max(0, end - visible)..<end, offset)
}

/// Triangle of an arrow's head: the tip at `to`, the base `size` back along the line and `size` wide.
func arrowHead(from: CGPoint, to: CGPoint, size: CGFloat) -> [CGPoint] {
    let dx = to.x - from.x, dy = to.y - from.y
    let length = max(hypot(dx, dy), 0.001)
    let ux = dx / length, uy = dy / length
    let base = CGPoint(x: to.x - ux * size, y: to.y - uy * size)
    return [to, CGPoint(x: base.x - uy * size / 2, y: base.y + ux * size / 2), CGPoint(x: base.x + uy * size / 2, y: base.y - ux * size / 2)]
}

/// Origin of the annotation toolbar: centred under the selection, above it when there is no room below,
/// inside its bottom edge when there is none above either; always on screen.
func toolbarOrigin(selection: CGRect, bounds: CGRect, size: CGSize, gap: CGFloat = 8) -> CGPoint {
    var y = selection.minY - gap - size.height
    if y < bounds.minY + gap { y = selection.maxY + gap }
    if y + size.height > bounds.maxY - gap { y = selection.minY + gap }
    let x = min(max(selection.midX - size.width / 2, bounds.minX + gap), bounds.maxX - gap - size.width)
    return CGPoint(x: x, y: y)
}

func drawerShift(_ wanted: CGFloat, half: CGFloat, straight: CGFloat) -> CGFloat {
    let room = max(0, straight / 2 - half)
    return min(max(wanted, -room), room)
}

/// `big`: one icon drawn larger (a hovered tray preview); the drawer grows around it.
/// `straight` / `fillet`: when given, the drawer stays on the straight part of the strip's side (`drawerShift`).
/// `rowPitch`: distance between the strip's icons. `header`: room above the icons (the colour picker's name and code); `minWidth`: the drawer is never narrower.
func sideDrawerFrame(strip: CGRect, edge: Edge, row: Int, rows: Int, count: Int, item: CGFloat, spacing: CGFloat, pad: CGFloat,
                     big: (index: Int, size: CGFloat)? = nil, straight: CGFloat? = nil, fillet: CGFloat = 0,
                     header: CGFloat = 0, minWidth: CGFloat = 0, rowPitch: CGFloat? = nil) -> CGRect {
    let pitch = item + spacing
    let grow = big.map { $0.index < count ? $0.size - item : 0 } ?? 0
    let width = max(CGFloat(count) * pitch - spacing + 2 * pad + grow, minWidth)
    let tall = item + grow + header
    let rowPitch = rowPitch ?? pitch   // the strip's own icons, when the drawer's are another size
    var shift = CGFloat(rows - 1) * rowPitch / 2 - CGFloat(row) * rowPitch
    if let straight { shift = drawerShift(shift, half: tall / 2 + pad + fillet, straight: straight) }
    let midY = strip.midY + shift
    let x = edge == .left ? strip.maxX : strip.minX - width
    return CGRect(x: x, y: midY - tall / 2 - pad, width: width, height: tall + 2 * pad)
}

/// Icon under the pointer in a side drawer (icons laid out left to right), nil when outside it.
func drawerIndex(at point: CGPoint, drawer: CGRect, count: Int, item: CGFloat, spacing: CGFloat, pad: CGFloat,
                 big: (index: Int, size: CGFloat)? = nil) -> Int? {
    guard count > 0, point.x >= drawer.minX, point.x <= drawer.maxX, point.y >= drawer.minY, point.y <= drawer.maxY else { return nil }
    var x = drawer.minX + pad
    for i in 0..<count {
        x += (big?.index == i ? big!.size : item) + spacing / 2
        if point.x < x { return i }
        x += spacing / 2
    }
    return count - 1
}

/// Turns scroll events into card steps: one step per trackpad gesture (its momentum is ignored),
/// and for a mouse wheel (events without phases) one step per notch burst, with a short lock.
struct ScrollGate {
    private var sum: CGFloat = 0
    private var used = false
    private var lockedUntil = Date.distantPast
    private var lastWheel = Date.distantPast

    /// New gesture, gesture over, or strip closed: nothing carries over.
    mutating func reset() {
        sum = 0
        used = false
    }

    /// `delta` = scrollingDeltaY; `precise` = trackpad / Magic Mouse points, otherwise wheel lines (about 1 per notch).
    /// Returns the accumulated delta when a step should happen.
    mutating func feed(delta: CGFloat, precise: Bool = true, inGesture: Bool, momentum: Bool, now: Date) -> CGFloat? {
        if momentum { return nil }
        if inGesture {
            guard !used else { return nil }
            sum += delta
            guard abs(sum) > 12 else { return nil }
            used = true
        } else {
            if now.timeIntervalSince(lastWheel) > 0.3 { sum = 0 }   // a partial burst does not wait forever
            lastWheel = now
            guard now >= lockedUntil else { return nil }
            sum += delta
            guard abs(sum) > (precise ? 12 : 0.5) else { return nil }
            lockedUntil = now.addingTimeInterval(0.35)
        }
        defer { sum = 0 }
        return sum
    }
}

/// Card after a scroll of `delta` (scrollingDeltaY; negative = content moves up = next card), clamped to the ends.
func nextCard(_ current: Int, count: Int, delta: CGFloat) -> Int {
    min(max(current + (delta < 0 ? 1 : -1), 0), count - 1)
}

/// Frame of a badge right below and to the right of the pointer; on the other side of it where the screen ends.
func badgeFrame(at point: CGPoint, size: CGSize, screen: CGRect, gap: CGFloat = 16) -> CGRect {
    let x = point.x + gap + size.width <= screen.maxX ? point.x + gap : point.x - gap - size.width
    let y = point.y - gap - size.height >= screen.minY ? point.y - gap - size.height : point.y + gap
    return CGRect(origin: CGPoint(x: x, y: y), size: size).integral
}
