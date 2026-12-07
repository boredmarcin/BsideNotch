import AppKit
import Carbon.HIToolbox
import SwiftUI

/// Cmd-Shift-2: the system area picker, then a bump slides out of the right screen edge, like the strip,
/// with the shot and Copy / Save. Left alone, the card closes after a few seconds and the shot stays on the clipboard.
@MainActor final class ScreenshotTool {
    static let shared = ScreenshotTool()

    private var hotKey: EventHotKeyRef?
    private var handler: EventHandlerRef?
    private var panel: NSPanel?
    private let model = ShotModel()
    private var hide: Task<Void, Never>?
    private var capturing = false

    /// Registers or drops the global shortcut to match the setting.
    func apply() {
        Prefs.bool(Prefs.screenshots) ? register() : unregister()
    }

    private func register() {
        guard hotKey == nil else { return }
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
            MainActor.assumeIsolated { ScreenshotTool.shared.capture() }
            return noErr
        }, 1, &spec, nil, &handler)
        let id = EventHotKeyID(signature: OSType(0x4253_4e53), id: 1)   // "BSNS"
        let status = RegisterEventHotKey(UInt32(kVK_ANSI_2), UInt32(cmdKey | shiftKey), id, GetApplicationEventTarget(), 0, &hotKey)
        if status != noErr { log.error("screenshot shortcut taken (\(status)), another app may own Cmd-Shift-2") }
    }

    private func unregister() {
        if let hotKey { UnregisterEventHotKey(hotKey) }
        if let handler { RemoveEventHandler(handler) }
        hotKey = nil
        handler = nil
    }

    func capture() {
        guard !capturing else { return }
        capturing = true
        let file = FileManager.default.temporaryDirectory.appending(path: "BsideNotch-\(UUID().uuidString).png")
        Task {
            await Self.runPicker(to: file)
            capturing = false
            guard let image = NSImage(contentsOf: file) else { return }   // Esc in the picker leaves no file
            show(image: image, file: file)
        }
    }

    /// `screencapture -i`: the same crosshair as Cmd-Shift-4 (Space switches to window mode).
    @concurrent nonisolated private static func runPicker(to file: URL) async {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        process.arguments = ["-i", "-x", file.path]
        guard (try? process.run()) != nil else { return }
        process.waitUntilExit()
    }

    private func show(image: NSImage, file: URL) {
        copy(image)   // the default outcome when the card is ignored
        model.image = image
        model.file = file
        model.status = nil
        let panel = self.panel ?? makePanel()
        self.panel = panel
        // Same display as the right strip: the rightmost one, or the menu bar display when set so.
        let screens = NSScreen.screens
        guard let screen = Prefs.string(Prefs.stripDisplay) == "main" ? screens.first : screens.max(by: { $0.frame.maxX < $1.frame.maxX })
        else { return }
        let size = panel.frame.size
        panel.setFrame(CGRect(x: screen.frame.maxX - size.width, y: screen.frame.midY - size.height / 2,
                              width: size.width, height: size.height), display: false)
        panel.orderFrontRegardless()
        withAnimation(BumpView.spring) { model.shown = true }
        scheduleHide(after: 6)
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(contentRect: CGRect(x: 0, y: 0, width: ShotCard.width, height: ShotCard.height),
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.contentView = NSHostingView(rootView: ShotCard(model: model, onCopy: { [weak self] in self?.done(copy: true) },
                                                             onSave: { [weak self] in self?.save() },
                                                             onHover: { [weak self] in self?.hovering($0) }))
        return panel
    }

    private func hovering(_ inside: Bool) {
        if inside { hide?.cancel() } else { scheduleHide(after: 2.5) }
    }

    private func scheduleHide(after seconds: Double) {
        hide?.cancel()
        hide = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled else { return }
            self?.close()
        }
    }

    private func copy(_ image: NSImage) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.writeObjects([image])
    }

    private func done(copy again: Bool) {
        if again, let image = model.image { copy(image) }
        model.status = "Copied"
        scheduleHide(after: 0.8)
    }

    /// Saves where macOS keeps screenshots (Desktop unless changed), named like the system does.
    private func save() {
        guard let file = model.file else { return }
        let folder = (UserDefaults(suiteName: "com.apple.screencapture")?.string(forKey: "location"))
            .map { URL(fileURLWithPath: ($0 as NSString).expandingTildeInPath) } ?? URL.desktopDirectory
        let stamp = Date.now.formatted(.verbatim("\(year: .defaultDigits)-\(month: .twoDigits)-\(day: .twoDigits) at \(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased)).\(minute: .twoDigits).\(second: .twoDigits)",
                                                 timeZone: .current, calendar: .current))
        let target = folder.appending(path: "Screenshot \(stamp).png")
        do {
            try FileManager.default.copyItem(at: file, to: target)
            model.status = "Saved"
            scheduleHide(after: 0.8)
        } catch {
            log.error("screenshot save failed: \(error.localizedDescription, privacy: .public)")
            model.status = "Could not save"
        }
    }

    private func close() {
        withAnimation(BumpView.spring) { model.shown = false }
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(0.45))
            guard let self, !self.model.shown else { return }
            self.panel?.orderOut(nil)
            if let file = self.model.file { try? FileManager.default.removeItem(at: file) }
            self.model.file = nil
            self.model.image = nil
        }
    }
}

@MainActor @Observable final class ShotModel {
    var image: NSImage?
    var file: URL?
    var shown = false
    var status: String?
}

/// Bump glued to the right screen edge with the strip's S-curves: the shot (draggable), then Copy and Save.
private struct ShotCard: View {
    static let taper: CGFloat = 36
    static let width: CGFloat = 176
    static let height: CGFloat = 2 * taper + 96 + 8 + 28
    let model: ShotModel
    let onCopy: () -> Void
    let onSave: () -> Void
    let onHover: (Bool) -> Void

    var body: some View {
        VStack(spacing: 8) {
            if let image = model.image {
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(maxWidth: 150, maxHeight: 96)
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                    .onDrag { NSItemProvider(contentsOf: model.file) ?? NSItemProvider(object: image) }
            }
            if let status = model.status {
                Label(status, systemImage: status == "Could not save" ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(height: 28)
                    .transition(.opacity.combined(with: .scale(scale: 0.9)))
            } else {
                HStack(spacing: 6) {
                    ShotButton(title: "Copy", symbol: "doc.on.doc", action: onCopy)
                    ShotButton(title: "Save", symbol: "square.and.arrow.down", action: onSave)
                }
            }
        }
        .padding(.leading, 10)
        .padding(.trailing, 8)
        .padding(.vertical, Self.taper)
        .frame(width: Self.width, height: Self.height)
        .background(.black, in: SideNotchShape(edge: .right, taper: Self.taper))
        .animation(.spring(duration: 0.3), value: model.status)
        .offset(x: model.shown ? 0 : Self.width)
        .onHover(perform: onHover)
    }
}

private struct ShotButton: View {
    let title: String
    let symbol: String
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .font(.system(size: 12, weight: .medium))
                .frame(maxWidth: .infinity, minHeight: 28)
                .foregroundStyle(.white)
                .background(.white.opacity(hovering ? 0.22 : 0.12), in: Capsule())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.15), value: hovering)
    }
}
