import AppKit
import Carbon.HIToolbox
import CoreImage
import ScreenCaptureKit

/// Still image of one display, taken before the selection starts.
struct FrozenDisplay: @unchecked Sendable {
    let id: CGDirectDisplayID
    let image: CGImage
}

/// Area selection on a frozen screen: every display is captured first and shown as a still image on top of everything,
/// so whatever was open (a slid-out strip, a menu, a tooltip) stays put while the area is dragged.
/// The picked area can then be marked up (arrow, box, blur) before Return or the tick takes the shot.
@MainActor final class ScreenFreeze {
    private var panels: [NSPanel] = []
    private var views: [FreezeView] = []
    private var escape: EventHotKeyRef?
    private var enter: EventHotKeyRef?
    private var finish: ((NSImage, URL)?) -> Void = { _ in }

    var active: Bool { !panels.isEmpty }

    static var allowed: Bool { CGPreflightScreenCaptureAccess() }

    /// Captures all displays and lets the user drag an area; `done` gets the cropped shot, or nil when cancelled.
    /// Returns false when the screen could not be captured (no permission), so the caller can fall back.
    func start(done: @escaping ((NSImage, URL)?) -> Void) async -> Bool {
        guard Self.allowed, !active else { return false }
        let began = Date()
        let stills = await Self.captureDisplays()
        log.info("freeze: \(stills.count) displays captured in \(Int(Date().timeIntervalSince(began) * 1000)) ms")
        guard !stills.isEmpty else { return false }
        finish = done
        for screen in NSScreen.screens {
            guard let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID,
                  let still = stills.first(where: { $0.id == id }) else { continue }
            let panel = NSPanel(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            panel.level = .screenSaver
            panel.isOpaque = true
            panel.hasShadow = false
            panel.animationBehavior = .none
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
            // The still is a layer of its own, so moving the pointer only redraws the light overlay above it.
            let back = NSView(frame: CGRect(origin: .zero, size: screen.frame.size))
            back.wantsLayer = true
            back.layer?.contents = still.image
            back.layer?.contentsGravity = .resize
            let view = FreezeView(image: still.image) { [weak self] shot in self?.end(shot) }
            views.append(view)
            view.frame = back.bounds
            view.autoresizingMask = [.width, .height]
            back.addSubview(view)
            panel.contentView = back
            panel.setFrame(screen.frame, display: true)
            panel.orderFrontRegardless()
            panels.append(panel)
        }
        guard active else { return false }
        // Esc and Return as hot keys: the frozen screen never takes focus from the app in front.
        RegisterEventHotKey(UInt32(kVK_Escape), 0, EventHotKeyID(signature: OSType(0x4253_4e53), id: 2), GetApplicationEventTarget(), 0, &escape)
        RegisterEventHotKey(UInt32(kVK_Return), 0, EventHotKeyID(signature: OSType(0x4253_4e53), id: 3), GetApplicationEventTarget(), 0, &enter)
        return true
    }

    func cancel() {
        guard active else { return }
        close()
        finish(nil)
    }

    /// Return: takes the shot of the area that is being marked up.
    func confirm() { views.first { $0.marking }?.finish() }

    private func close() {
        if let escape { UnregisterEventHotKey(escape) }
        if let enter { UnregisterEventHotKey(enter) }
        escape = nil
        enter = nil
        panels.forEach { $0.orderOut(nil) }
        panels = []
        views = []
    }

    private func end(_ shot: (image: CGImage, size: CGSize)?) {
        guard active else { return }
        close()
        guard let shot else {
            finish(nil)
            return
        }
        let rep = NSBitmapImageRep(cgImage: shot.image)
        rep.size = shot.size   // points, so the file keeps the display's pixel density
        let file = FileManager.default.temporaryDirectory.appending(path: "BsideNotch-\(UUID().uuidString).png")
        guard let png = rep.representation(using: .png, properties: [:]), (try? png.write(to: file)) != nil,
              let image = NSImage(contentsOf: file) else {
            finish(nil)
            return
        }
        finish((image, file))
    }

    @concurrent nonisolated private static func captureDisplays() async -> [FrozenDisplay] {
        guard let content = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true) else { return [] }
        var stills: [FrozenDisplay] = []
        for display in content.displays {
            let filter = SCContentFilter(display: display, excludingWindows: [])
            let config = SCStreamConfiguration()
            let scale = CGFloat(filter.pointPixelScale)
            config.width = Int(filter.contentRect.width * scale)
            config.height = Int(filter.contentRect.height * scale)
            config.showsCursor = false
            if let image = try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config) {
                stills.append(FrozenDisplay(id: display.displayID, image: image))
            }
        }
        return stills
    }
}

enum MarkTool: Int { case arrow, box, blur }

/// One annotation, in the points of the view it was drawn in.
struct Mark {
    let tool: MarkTool
    let from: CGPoint
    let to: CGPoint
    var rect: CGRect { CGRect(x: min(from.x, to.x), y: min(from.y, to.y), width: abs(to.x - from.x), height: abs(to.y - from.y)) }

    static let lineWidth: CGFloat = 3
    /// Outline to stroke and, for an arrow, its head to fill.
    var paths: (stroke: CGPath, fill: CGPath?) {
        guard tool == .arrow else { return (CGPath(roundedRect: rect, cornerWidth: min(3, rect.width / 2), cornerHeight: min(3, rect.height / 2), transform: nil), nil) }
        let head = arrowHead(from: from, to: to, size: Self.lineWidth * 4.5)
        let shaft = CGMutablePath()
        shaft.move(to: from)
        shaft.addLine(to: CGPoint(x: (head[1].x + head[2].x) / 2, y: (head[1].y + head[2].y) / 2))
        let tip = CGMutablePath()
        tip.addLines(between: head)
        tip.closeSubpath()
        return (shaft, tip)
    }
}

/// `cut` (the pixels of `selection`) with the marks drawn in: blurred areas first, then boxes and arrows in red.
func renderMarks(_ cut: CGImage, selection: CGRect, marks: [Mark]) -> CGImage {
    guard !marks.isEmpty, selection.width > 0 else { return cut }
    let full = CGRect(x: 0, y: 0, width: cut.width, height: cut.height)
    let info = CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
    let spaces = [cut.colorSpace, CGColorSpace(name: CGColorSpace.sRGB)].compactMap { $0 }
    guard let context = spaces.lazy.compactMap({ CGContext(data: nil, width: cut.width, height: cut.height, bitsPerComponent: 8, bytesPerRow: 0, space: $0, bitmapInfo: info) }).first else { return cut }
    context.draw(cut, in: full)
    let scale = CGFloat(cut.width) / selection.width
    let blurs = marks.filter { $0.tool == .blur }
    if !blurs.isEmpty {
        // Coarse blocks instead of a soft blur: text under them cannot be read back.
        let blocks = CIImage(cgImage: cut).clampedToExtent()
            .applyingFilter("CIPixellate", parameters: [kCIInputScaleKey: 10 * scale, kCIInputCenterKey: CIVector(x: 0, y: 0)])
            .cropped(to: full)
        if let image = CIContext().createCGImage(blocks, from: full) {
            for blur in blurs {
                let area = blur.rect.offsetBy(dx: -selection.minX, dy: -selection.minY)
                    .applying(CGAffineTransform(scaleX: scale, y: scale)).integral.intersection(full)
                guard !area.isEmpty else { continue }
                context.saveGState()
                context.clip(to: area)
                context.draw(image, in: full)
                context.restoreGState()
            }
        }
    }
    context.scaleBy(x: scale, y: scale)
    context.translateBy(x: -selection.minX, y: -selection.minY)
    context.setStrokeColor(NSColor.systemRed.cgColor)
    context.setFillColor(NSColor.systemRed.cgColor)
    context.setLineWidth(Mark.lineWidth)
    context.setLineCap(.round)
    context.setLineJoin(.round)
    for mark in marks where mark.tool != .blur {
        let paths = mark.paths
        context.addPath(paths.stroke)
        context.strokePath()
        if let fill = paths.fill {
            context.addPath(fill)
            context.fillPath()
        }
    }
    return context.makeImage() ?? cut
}

/// Overlay above the still image. First a draggable selection (dimmed outside, size next to the corner);
/// once an area is picked, a toolbar under it and drags inside it draw marks, until the tick, Return or Esc.
/// Everything is a layer moved without animation, so following the pointer costs no redraw.
final class FreezeView: NSView {
    private let image: CGImage
    private let done: ((image: CGImage, size: CGSize)?) -> Void
    private var start: CGPoint?
    private var pointer: CGPoint?
    private var picked: CGRect?     // set once the area is chosen: marks are drawn from then on
    private var cut: CGImage?       // pixels of `picked`
    private var marks: [Mark] = []
    private var tool = MarkTool.arrow
    private let dim = CAShapeLayer()
    private let canvas = CALayer()  // the picked area with its finished marks
    private let border = CAShapeLayer()
    private let live = CAShapeLayer()   // the mark being dragged
    private let sizeTag = CATextLayer()
    private let tagFont = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium)
    private let toolbar = NSView()
    private var toolButtons: [NSButton] = []

    var marking: Bool { picked != nil }

    init(image: CGImage, done: @escaping ((image: CGImage, size: CGSize)?) -> Void) {
        self.image = image
        self.done = done
        super.init(frame: .zero)
        wantsLayer = true
        dim.fillColor = NSColor.black.withAlphaComponent(0.35).cgColor
        dim.fillRule = .evenOdd
        border.fillColor = nil
        border.strokeColor = NSColor.white.cgColor
        border.lineWidth = 1
        live.lineWidth = Mark.lineWidth
        live.lineCap = .round
        live.lineJoin = .round
        sizeTag.font = tagFont
        sizeTag.fontSize = tagFont.pointSize
        sizeTag.alignmentMode = .center
        sizeTag.foregroundColor = NSColor.white.cgColor
        sizeTag.backgroundColor = NSColor.black.withAlphaComponent(0.75).cgColor
        sizeTag.cornerRadius = 5
        for part in [dim, canvas, border, live, sizeTag] { layer?.addSublayer(part) }
        buildToolbar()
        setAccessibilityLabel(String(localized: "Screenshot area selection"))
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    private func buildToolbar() {
        let entries: [(symbol: String, label: String, action: Selector)] = [
            ("arrow.up.right", String(localized: "Arrow"), #selector(pickTool(_:))), ("rectangle", String(localized: "Box"), #selector(pickTool(_:))),
            ("checkerboard.rectangle", String(localized: "Blur"), #selector(pickTool(_:))), ("arrow.uturn.backward", String(localized: "Undo"), #selector(undo)),
            ("checkmark", String(localized: "Done (Return)"), #selector(finish)),
        ]
        let buttons = entries.enumerated().map { index, entry in
            let symbol = NSImage(systemSymbolName: entry.symbol, accessibilityDescription: entry.label)?
                .withSymbolConfiguration(.init(pointSize: 14, weight: .medium)) ?? NSImage()
            let button = NSButton(image: symbol, target: self, action: entry.action)
            button.isBordered = false
            button.tag = index
            button.toolTip = entry.label
            button.setAccessibilityLabel(entry.label)
            button.widthAnchor.constraint(equalToConstant: 32).isActive = true
            button.heightAnchor.constraint(equalToConstant: 28).isActive = true
            return button
        }
        toolButtons = Array(buttons.prefix(3))
        let stack = NSStackView(views: buttons)
        stack.spacing = 2
        stack.edgeInsets = NSEdgeInsets(top: 4, left: 6, bottom: 4, right: 6)
        toolbar.wantsLayer = true
        toolbar.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.85).cgColor
        toolbar.layer?.cornerRadius = 10
        toolbar.frame.size = stack.fittingSize
        stack.frame = toolbar.bounds
        toolbar.addSubview(stack)
        toolbar.isHidden = true
        addSubview(toolbar)
    }

    @objc private func pickTool(_ sender: NSButton) {
        tool = MarkTool(rawValue: sender.tag) ?? .arrow
        refresh()
    }

    @objc private func undo() {
        guard !marks.isEmpty else { return }
        marks.removeLast()
        refresh()
    }

    /// Hands over the picked area with its marks.
    @objc func finish() {
        guard let picked, let cut else { return }
        done((renderMarks(cut, selection: picked, marks: marks), picked.size))
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .crosshair) }

    override func viewDidMoveToWindow() {
        sizeTag.contentsScale = window?.backingScaleFactor ?? 2
        refresh()
    }

    override func layout() {
        super.layout()
        refresh()
    }

    private var dragged: CGRect? {
        guard let start, let pointer else { return nil }
        return CGRect(x: min(start.x, pointer.x), y: min(start.y, pointer.y),
                      width: abs(pointer.x - start.x), height: abs(pointer.y - start.y)).intersection(bounds)
    }

    /// Pointer position; while marking, kept inside the picked area.
    private func point(_ event: NSEvent) -> CGPoint {
        let p = convert(event.locationInWindow, from: nil)
        guard let picked else { return p }
        return CGPoint(x: min(max(p.x, picked.minX), picked.maxX), y: min(max(p.y, picked.minY), picked.maxY))
    }

    override func mouseDown(with event: NSEvent) {
        if let picked, !picked.contains(convert(event.locationInWindow, from: nil)) { return }
        start = point(event)
        pointer = start
        refresh()
    }

    override func mouseDragged(with event: NSEvent) {
        guard start != nil else { return }
        pointer = point(event)
        refresh()
    }

    /// A click without a drag changes nothing; Esc or a right click cancels.
    override func mouseUp(with event: NSEvent) {
        defer {
            start = nil
            refresh()
        }
        guard let start, let pointer else { return }
        if picked != nil {
            if hypot(pointer.x - start.x, pointer.y - start.y) >= 4 { marks.append(Mark(tool: tool, from: start, to: pointer)) }
        } else if let area = dragged, area.width >= 4, area.height >= 4 {
            picked = area
            cut = image.cropping(to: pixelCrop(area, view: bounds.size, image: CGSize(width: image.width, height: image.height)))
            if cut == nil { done(nil) } else if !Prefs.bool(Prefs.screenshotMarks) { finish() }
        }
    }

    override func rightMouseDown(with event: NSEvent) { done(nil) }

    private func refresh() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        dim.frame = bounds
        border.frame = bounds
        live.frame = bounds
        let hole = CGMutablePath()
        hole.addRect(bounds)
        let selection = picked ?? dragged
        if let selection { hole.addRect(selection) }
        dim.path = hole
        border.path = selection.map { CGPath(rect: $0.insetBy(dx: -0.5, dy: -0.5), transform: nil) }

        canvas.isHidden = picked == nil || marks.isEmpty
        if let picked, let cut, !marks.isEmpty {
            canvas.frame = picked
            canvas.contents = renderMarks(cut, selection: picked, marks: marks)
        }
        live.path = nil
        if picked != nil, let start, let pointer {
            let mark = Mark(tool: tool, from: start, to: pointer)
            if tool == .blur {
                live.path = CGPath(rect: mark.rect, transform: nil)
                live.strokeColor = NSColor.white.cgColor
                live.fillColor = NSColor.white.withAlphaComponent(0.25).cgColor
                live.lineWidth = 1
            } else {
                let paths = mark.paths
                let both = CGMutablePath()
                both.addPath(paths.stroke)
                if let fill = paths.fill { both.addPath(fill) }
                live.path = both
                live.strokeColor = NSColor.systemRed.cgColor
                live.fillColor = tool == .arrow ? NSColor.systemRed.cgColor : nil
                live.lineWidth = Mark.lineWidth
            }
        }
        toolbar.isHidden = picked == nil
        if let picked {
            toolbar.setFrameOrigin(toolbarOrigin(selection: picked, bounds: bounds, size: toolbar.frame.size))
            for button in toolButtons { button.contentTintColor = button.tag == tool.rawValue ? .systemRed : .white }
            for case let button as NSButton in toolbar.subviews.first?.subviews ?? [] where button.tag > 2 { button.contentTintColor = .white }
        }

        sizeTag.isHidden = picked != nil || selection == nil
        if picked == nil, let selection {
            // Size tag below the selection's corner, kept on screen.
            let text = "\(Int(selection.width)) × \(Int(selection.height))"
            let size = (text as NSString).size(withAttributes: [.font: tagFont])
            var box = CGRect(x: selection.maxX - size.width - 10, y: selection.minY - size.height - 10, width: size.width + 10, height: size.height + 4)
            if box.minY < bounds.minY + 4 { box.origin.y = selection.minY + 6 }
            box.origin.x = max(bounds.minX + 4, box.origin.x)
            sizeTag.string = text
            sizeTag.frame = box
        }
    }
}
