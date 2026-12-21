import AppKit
import Carbon.HIToolbox
import SwiftUI
import Vision

/// Cmd-Shift-2: an area picked on the frozen screen (or with the system picker), then a drawer slides out of the right screen edge with the shot,
/// Copy, Save, Copy Text and a close button. Left alone, it copies the shot and closes (a thin bar counts down, hover pauses it).
@MainActor final class ScreenshotTool {
    static let shared = ScreenshotTool()
    var onShot: ((URL) -> Void)?

    /// Shots kept for the tray; emptied at launch because the tray itself is not kept between runs.
    static let folder: URL = {
        let dir = URL.applicationSupportDirectory.appending(path: "BsideNotch/Shots")
        try? FileManager.default.removeItem(at: dir)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()

    private var hotKey: EventHotKeyRef?
    private var handler: EventHandlerRef?
    private var panel: NSPanel?
    private let model = ShotModel()
    private var hide: Task<Void, Never>?
    private var capturing = false
    private var hovered = false
    private var textPrepared = false
    private let freeze = ScreenFreeze()
    private var askedForScreen = false

    /// The drawer is on screen and the point is on it (with a margin up to the screen edge).
    func covers(_ point: CGPoint) -> Bool {
        if freeze.active { return true }   // the strips stay shut under the frozen screen
        guard model.shown, let panel, panel.isVisible else { return false }
        return panel.frame.insetBy(dx: -8, dy: -8).contains(point)
    }

    /// Registers or drops the global shortcut to match the setting.
    func apply() {
        _ = Self.folder
        Prefs.bool(Prefs.screenshots) && !Prefs.frontKeepsShortcuts ? register() : unregister()
    }

    private func register() {
        guard hotKey == nil else { return }
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var id = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                              MemoryLayout<EventHotKeyID>.size, nil, &id)
            let key = id.id
            guard (1...3).contains(key) else { return OSStatus(eventNotHandledErr) }   // other ids belong to other tools
            MainActor.assumeIsolated {
                switch key {
                case 2: ScreenshotTool.shared.freeze.cancel()
                case 3: ScreenshotTool.shared.freeze.confirm()
                default: ScreenshotTool.shared.capture()
                }
            }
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
            if Prefs.bool(Prefs.screenshotFreeze) {
                // First shot without the permission: macOS shows its prompt once; this shot uses the system picker.
                if !ScreenFreeze.allowed, !askedForScreen {
                    askedForScreen = true
                    CGRequestScreenCaptureAccess()
                }
                let started = await freeze.start { shot in
                    self.capturing = false
                    if let shot { self.show(image: shot.0, file: shot.1) }
                }
                if started { return }
            }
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

    static let autoCopy: Double = 8

    /// No bounce: an overshoot would pull the drawer off the screen edge and show a gap.
    static let slide = Animation.spring(duration: 0.35, bounce: 0)

    private func show(image: NSImage, file: URL) {
        stow(keep: true)   // an earlier shot still in the drawer goes to the tray
        // The new shot and reset buttons are in place before the slide, with no animation of their own.
        var still = Transaction()
        still.disablesAnimations = true
        withTransaction(still) {
            model.image = image
            model.file = file
            model.status = nil
            model.countdown = nil
        }
        let panel = self.panel ?? makePanel()
        self.panel = panel
        // Same display as the right strip: the rightmost one, or the menu bar display when set so.
        let screens = NSScreen.screens
        guard let screen = Prefs.string(Prefs.stripDisplay) == "main" ? screens.first : screens.max(by: { $0.frame.maxX < $1.frame.maxX })
        else { return }
        let size = panel.frame.size
        panel.setFrame(CGRect(x: screen.frame.maxX - size.width, y: screen.frame.midY - size.height / 2,
                              width: size.width, height: size.height), display: false)
        panel.contentView?.layoutSubtreeIfNeeded()
        panel.displayIfNeeded()
        panel.orderFrontRegardless()
        withAnimation(Self.slide) { model.shown = true }
        startCountdown(Self.autoCopy)
        prepareText(image)
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(contentRect: CGRect(x: 0, y: 0, width: ShotCard.width, height: ShotCard.height),
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        let host = NSHostingView(rootView: ShotCard(model: model, onCopy: { [weak self] in self?.done(copy: true) },
                                                             onSave: { [weak self] in self?.save() },
                                                             onText: { [weak self] in self?.copyText() },
                                                             onDiscard: { [weak self] in self?.close(keep: false) },
                                                             onHover: { [weak self] in self?.hovering($0) }))
        host.sizingOptions = []
        panel.contentView = host
        return panel
    }

    /// Hovering stops the countdown; leaving restarts a shorter one.
    private func hovering(_ inside: Bool) {
        hovered = inside
        guard model.shown, model.status == nil else { return }
        if inside { hide?.cancel(); model.countdown = nil } else { startCountdown(3) }
    }

    private func startCountdown(_ seconds: Double) {
        model.countdown = (start: .now, length: seconds)
        hide?.cancel()
        hide = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled else { return }
            self?.done(copy: true)
        }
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

    private func done(copy: Bool) {
        if copy, let image = model.image { self.copy(image) }
        model.countdown = nil
        model.status = "Copied"
        scheduleHide(after: 0.8)
    }

    /// Folder chosen in settings, else where macOS saves screenshots (Desktop unless changed there).
    static var saveFolder: URL {
        let chosen = Prefs.string(Prefs.screenshotFolder)
        if !chosen.isEmpty { return URL(fileURLWithPath: chosen) }
        return (UserDefaults(suiteName: "com.apple.screencapture")?.string(forKey: "location"))
            .map { URL(fileURLWithPath: ($0 as NSString).expandingTildeInPath) } ?? URL.desktopDirectory
    }

    /// Saves to `saveFolder`, named like the system does.
    private func save() {
        guard let file = model.file else { return }
        let folder = Self.saveFolder
        let target = folder.appending(path: "Screenshot \(Self.stamp()).png")
        do {
            try FileManager.default.copyItem(at: file, to: target)
            model.countdown = nil
            model.status = "Saved"
            scheduleHide(after: 0.8)
        } catch {
            log.error("screenshot save failed: \(error.localizedDescription, privacy: .public)")
            failed("Could not save")
        }
    }

    /// The message, then the buttons again: the shot can still be copied, or saved once the folder works.
    private func failed(_ message: String) {
        model.countdown = nil
        model.status = message
        hide?.cancel()
        hide = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled, let self else { return }
            self.model.status = nil
            if !self.hovered { self.startCountdown(3) }
        }
    }

    /// The first use of text recognition by a new copy of the app waits up to a minute while macOS prepares it.
    /// The first shot of a run starts that in the background, so Copy Text rarely has to wait.
    private func prepareText(_ image: NSImage) {
        guard !textPrepared, let picture = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return }
        textPrepared = true
        Task(priority: .utility) { _ = await Self.readText(picture) }
    }

    /// Copies the text in the shot, read on this Mac.
    private func copyText() {
        guard let image = model.image, let picture = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return }
        hide?.cancel()
        model.countdown = nil
        model.status = "Reading text…"
        hide = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            self?.model.status = "Getting ready…"
        }
        Task {
            let text = await Self.readText(picture)
            guard model.shown, model.image === image else { return }   // closed or replaced by a newer shot meanwhile
            hide?.cancel()
            guard let text else { return failed("No text found") }
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
            model.status = "Text copied"
            scheduleHide(after: 0.8)
        }
    }

    /// Lines of text in the picture, top to bottom; nil when there are none.
    @concurrent nonisolated private static func readText(_ picture: CGImage) async -> String? {
        var request = RecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.automaticallyDetectsLanguage = true
        do {
            let lines = try await request.perform(on: picture).compactMap { $0.topCandidates(1).first?.string }
            return lines.isEmpty ? nil : lines.joined(separator: "\n")
        } catch {
            log.error("text recognition failed: \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }

    static func stamp() -> String {
        Date.now.formatted(.verbatim("\(year: .defaultDigits)-\(month: .twoDigits)-\(day: .twoDigits) at \(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased)).\(minute: .twoDigits).\(second: .twoDigits)",
                                     timeZone: .current, calendar: .current))
    }

    /// Takes the shot's file out of the drawer: to the tray, or thrown away.
    private func stow(keep: Bool) {
        guard let file = model.file else { return }
        model.file = nil
        guard keep else { try? FileManager.default.removeItem(at: file); return }
        let kept = Self.folder.appending(path: "Screenshot \(Self.stamp()).png")
        if (try? FileManager.default.moveItem(at: file, to: kept)) != nil { onShot?(kept) }
    }

    /// `keep`: the shot goes to the tray; the close button throws it away.
    private func close(keep: Bool = true) {
        hide?.cancel()
        model.countdown = nil
        withAnimation(Self.slide) { model.shown = false }
        stow(keep: keep)
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(0.45))
            guard let self, !self.model.shown else { return }
            self.panel?.orderOut(nil)
            self.model.image = nil
        }
    }
}

@MainActor @Observable final class ShotModel {
    var image: NSImage?
    var file: URL?
    var shown = false
    var status: String?
    var countdown: (start: Date, length: Double)?   // auto copy running
}

/// Drawer out of the right screen edge, like the tray: the shot (draggable), Copy and Save, a close button,
/// and a thin bar running down to the automatic copy.
struct ShotCard: View {
    static let fillet: CGFloat = 10
    static let icon: CGFloat = 28
    private static let statusSymbols = ["Could not save": "exclamationmark.triangle.fill", "No text found": "exclamationmark.triangle.fill", "Reading text…": "text.viewfinder", "Getting ready…": "hourglass"]
    static let width: CGFloat = 12 + icon + 8 + 150 + 12
    static let height: CGFloat = 2 * fillet + 12 + 96 + 8 + 2 + 12

    let model: ShotModel
    let onCopy: () -> Void
    let onSave: () -> Void
    let onText: () -> Void
    let onDiscard: () -> Void
    let onHover: (Bool) -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            VStack(spacing: 6) {
                ShotButton(symbol: "doc.on.doc", help: "Copy", action: onCopy)
                ShotButton(symbol: "square.and.arrow.down", help: "Save", action: onSave)
                ShotButton(symbol: "text.viewfinder", help: "Copy Text", action: onText)
            }
            .frame(height: 96)   // centred on the shot
            .disabled(model.status != nil)
            VStack(spacing: 8) {
                if let image = model.image {
                    Image(nsImage: image)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(maxWidth: 150, maxHeight: 96)
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                        .frame(width: 150, height: 96)
                        .onDrag { NSItemProvider(contentsOf: model.file) ?? NSItemProvider(object: image) }
                        .overlay {
                            if let status = model.status {
                                Label(localized(status), systemImage: Self.statusSymbols[status] ?? "checkmark.circle.fill")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 10)
                                    .frame(height: 26)
                                    .background(.black.opacity(0.75), in: Capsule())
                                    .transition(.opacity.combined(with: .scale(scale: 0.9)))
                            }
                        }
                        .overlay(alignment: .topTrailing) { CloseButton(action: onDiscard).offset(x: 6, y: -6) }
                }
                Countdown(countdown: model.countdown)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 12 + Self.fillet)
        .frame(width: Self.width, height: Self.height)
        .background { StripSurface(shape: DrawerShape(edge: .right, fillet: Self.fillet)) }
        .animation(.spring(duration: 0.3), value: model.status)
        .modifier(CalmMotion())
        .compositingGroup()   // the drawer and everything on it move as one layer
        .offset(x: model.shown ? 0 : Self.width)
        .onHover(perform: onHover)
    }
}

/// Thin bar emptying until the shot copies itself; hidden while paused.
private struct Countdown: View {
    let countdown: (start: Date, length: Double)?

    var body: some View {
        TimelineView(.animation(paused: countdown == nil)) { context in
            let left = countdown.map { max(0, 1 - context.date.timeIntervalSince($0.start) / $0.length) } ?? 0
            Capsule().fill(.white.opacity(0.12))
                .overlay(alignment: .leading) {
                    GeometryReader { g in Capsule().fill(.white.opacity(0.45)).frame(width: g.size.width * left) }
                }
                .opacity(countdown == nil ? 0 : 1)
        }
        .frame(height: 2)
        .help("Copies itself when the bar runs out")
    }
}

private struct CloseButton: View {
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: "xmark")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(.white.opacity(hovering ? 1 : 0.85))
                .shadow(color: .black.opacity(0.8), radius: 2)
                .frame(width: 20, height: 20)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help("Discard")
        .accessibilityLabel("Discard screenshot")
    }
}

/// Icon button in the drawer's left column; the name shows as a tooltip.
private struct ShotButton: View {
    let symbol: String
    let help: LocalizedStringKey
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.white)
                .frame(width: ShotCard.icon, height: ShotCard.icon)
                .background(Circle().fill(.white.opacity(hovering ? 0.22 : 0.1)))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.15), value: hovering)
        .help(help)
        .accessibilityLabel(help)
    }
}
