import AppKit
import Carbon.HIToolbox
import ScreenCaptureKit

/// Still image of one display, taken before the selection starts.
struct FrozenDisplay: @unchecked Sendable {
    let id: CGDirectDisplayID
    let image: CGImage
}

/// Area selection on a frozen screen: every display is captured first and shown as a still image on top of everything,
/// so whatever was open (a slid-out strip, a menu, a tooltip) stays put while the area is dragged.
@MainActor final class ScreenFreeze {
    private var panels: [NSPanel] = []
    private var escape: EventHotKeyRef?
    private var finish: ((NSImage, URL)?) -> Void = { _ in }

    var active: Bool { !panels.isEmpty }

    static var allowed: Bool { CGPreflightScreenCaptureAccess() }

    /// Captures all displays and lets the user drag an area; `done` gets the cropped shot, or nil when cancelled.
    /// Returns false when the screen could not be captured (no permission), so the caller can fall back.
    func start(done: @escaping ((NSImage, URL)?) -> Void) async -> Bool {
        guard Self.allowed, !active else { return false }
        let stills = await Self.captureDisplays()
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
            panel.acceptsMouseMovedEvents = true
            // The still is a layer of its own, so moving the pointer only redraws the light overlay above it.
            let back = NSView(frame: CGRect(origin: .zero, size: screen.frame.size))
            back.wantsLayer = true
            back.layer?.contents = still.image
            back.layer?.contentsGravity = .resize
            let view = FreezeView { [weak self] rect in self?.end(still.image, rect, viewSize: screen.frame.size) }
            view.frame = back.bounds
            view.autoresizingMask = [.width, .height]
            back.addSubview(view)
            panel.contentView = back
            panel.setFrame(screen.frame, display: true)
            panel.orderFrontRegardless()
            panels.append(panel)
        }
        guard active else { return false }
        // Esc as a hot key: the frozen screen never takes focus from the app in front.
        let id = EventHotKeyID(signature: OSType(0x4253_4e53), id: 2)
        RegisterEventHotKey(UInt32(kVK_Escape), 0, id, GetApplicationEventTarget(), 0, &escape)
        return true
    }

    func cancel() {
        guard active else { return }
        close()
        finish(nil)
    }

    private func close() {
        if let escape { UnregisterEventHotKey(escape) }
        escape = nil
        panels.forEach { $0.orderOut(nil) }
        panels = []
    }

    private func end(_ image: CGImage, _ rect: CGRect?, viewSize: CGSize) {
        guard active else { return }
        close()
        guard let rect,
              let cut = image.cropping(to: pixelCrop(rect, view: viewSize, image: CGSize(width: image.width, height: image.height))) else {
            finish(nil)
            return
        }
        let rep = NSBitmapImageRep(cgImage: cut)
        rep.size = rect.size   // points, so the file keeps the display's pixel density
        let file = FileManager.default.temporaryDirectory.appending(path: "BsideNotch-\(UUID().uuidString).png")
        guard let png = rep.representation(using: .png, properties: [:]), (try? png.write(to: file)) != nil,
              let shot = NSImage(contentsOf: file) else {
            finish(nil)
            return
        }
        finish((shot, file))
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

/// Overlay above the still image with a draggable selection: dimmed outside, guides under the pointer, size next to the corner.
final class FreezeView: NSView {
    private let done: (CGRect?) -> Void
    private var start: CGPoint?
    private var pointer: CGPoint?

    init(done: @escaping (CGRect?) -> Void) {
        self.done = done
        super.init(frame: .zero)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .activeAlways, .inVisibleRect], owner: self))
        setAccessibilityLabel("Screenshot area selection")
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .crosshair) }

    private var selection: CGRect? {
        guard let start, let pointer else { return nil }
        return CGRect(x: min(start.x, pointer.x), y: min(start.y, pointer.y),
                      width: abs(pointer.x - start.x), height: abs(pointer.y - start.y)).intersection(bounds)
    }

    override func mouseMoved(with event: NSEvent) {
        pointer = convert(event.locationInWindow, from: nil)
        needsDisplay = true
    }

    override func mouseDown(with event: NSEvent) {
        start = convert(event.locationInWindow, from: nil)
        pointer = start
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        pointer = convert(event.locationInWindow, from: nil)
        needsDisplay = true
    }

    /// A click without a drag keeps selecting; Esc or a right click cancels.
    override func mouseUp(with event: NSEvent) {
        let picked = selection
        start = nil
        needsDisplay = true
        if let picked, picked.width >= 4, picked.height >= 4 { done(picked) }
    }

    override func rightMouseDown(with event: NSEvent) { done(nil) }

    override func draw(_ dirtyRect: NSRect) {
        let dim = NSBezierPath(rect: bounds)
        if let selection {
            dim.append(NSBezierPath(rect: selection))
            dim.windingRule = .evenOdd
        }
        NSColor.black.withAlphaComponent(0.35).setFill()
        dim.fill()
        if let selection {
            NSColor.white.setStroke()
            let border = NSBezierPath(rect: selection.insetBy(dx: -0.5, dy: -0.5))
            border.lineWidth = 1
            border.stroke()
            label("\(Int(selection.width)) × \(Int(selection.height))", at: CGPoint(x: selection.maxX, y: selection.minY))
        } else if let pointer {
            NSColor.white.withAlphaComponent(0.6).setFill()
            NSRect(x: pointer.x - 0.5, y: bounds.minY, width: 1, height: bounds.height).fill()
            NSRect(x: bounds.minX, y: pointer.y - 0.5, width: bounds.width, height: 1).fill()
        }
    }

    /// Size tag below the selection's corner, kept on screen.
    private func label(_ text: String, at corner: CGPoint) {
        let string = NSAttributedString(string: text, attributes: [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium), .foregroundColor: NSColor.white,
        ])
        let size = string.size()
        var box = CGRect(x: corner.x - size.width - 10, y: corner.y - size.height - 10, width: size.width + 10, height: size.height + 4)
        if box.minY < bounds.minY + 4 { box.origin.y = corner.y + 6 }
        box.origin.x = max(bounds.minX + 4, box.origin.x)
        NSColor.black.withAlphaComponent(0.75).setFill()
        NSBezierPath(roundedRect: box, xRadius: 5, yRadius: 5).fill()
        string.draw(at: CGPoint(x: box.minX + 5, y: box.minY + 2))
    }
}
