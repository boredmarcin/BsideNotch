import CoreBluetooth
import EventKit
import ServiceManagement
import SwiftUI

extension Notification.Name {
    static let showOnboarding = Notification.Name("BsideNotchShowOnboarding")
    static let requestBluetooth = Notification.Name("BsideNotchRequestBluetooth")
    static let requestCalendar = Notification.Name("BsideNotchRequestCalendar")
}

/// Welcome guide shown on the first launch (and from Settings): what the app does, permissions, agents.
@MainActor enum Onboarding {
    static let doneKey = "onboardingDone"
    private static var window: NSWindow?
    private static let closeWatcher = CloseWatcher()

    static func show() {
        if let window { window.makeKeyAndOrderFront(nil); NSApp.activate(); return }
        let host = NSHostingController(rootView: OnboardingView { window?.close() })
        let window = NSWindow(contentViewController: host)
        window.styleMask = [.titled, .closable, .fullSizeContentView]
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        window.delegate = closeWatcher
        window.setContentSize(NSSize(width: 560, height: 540))
        window.center()
        self.window = window
        window.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }

    /// Any way of closing the window finishes the guide; the next `show()` starts from the first step.
    private final class CloseWatcher: NSObject, NSWindowDelegate {
        func windowWillClose(_ notification: Notification) {
            UserDefaults.standard.set(true, forKey: doneKey)
            Onboarding.window = nil
        }
    }
}

private enum Step: Int, CaseIterable { case welcome, accessibility, bluetooth, agents, extras, done }

private struct OnboardingView: View {
    let finish: () -> Void
    @State private var step = Step.welcome
    @State private var forward = true

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                page(step)
                    .id(step)
                    .transition(.asymmetric(
                        insertion: .move(edge: forward ? .trailing : .leading).combined(with: .opacity),
                        removal: .move(edge: forward ? .leading : .trailing).combined(with: .opacity)))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipped()

            HStack {
                Button("Back") { go(-1) }
                    .buttonStyle(.glass)
                    .opacity(step == .welcome ? 0 : 1)
                    .disabled(step == .welcome)
                Spacer()
                HStack(spacing: 7) {
                    ForEach(Step.allCases, id: \.self) { s in
                        Capsule()
                            .fill(s == step ? Color.primary : Color.secondary.opacity(0.35))
                            .frame(width: s == step ? 18 : 7, height: 7)
                    }
                }
                Spacer()
                Button(step == .done ? "Start" : "Continue") { step == .done ? finish() : go(1) }
                    .buttonStyle(.glassProminent)
                    .keyboardShortcut(.defaultAction)
            }
            .padding(.horizontal, 28)
            .padding(.bottom, 24)
        }
        .frame(width: 560, height: 540)
    }

    private func go(_ delta: Int) {
        guard let next = Step(rawValue: step.rawValue + delta) else { return }
        forward = delta > 0
        withAnimation(.spring(duration: 0.5, bounce: 0.15)) { step = next }
    }

    @ViewBuilder private func page(_ step: Step) -> some View {
        switch step {
        case .welcome: WelcomePage()
        case .accessibility: AccessibilityPage()
        case .bluetooth: BluetoothPage()
        case .agents: AgentsPage()
        case .extras: ExtrasPage()
        case .done: DonePage()
        }
    }
}

/// Common page layout: artwork, title, text, then the page's own controls.
private struct PageLayout<Art: View, Controls: View>: View {
    let title: LocalizedStringKey
    let text: LocalizedStringKey
    var artHeight: CGFloat = 190
    @ViewBuilder var art: Art
    @ViewBuilder var controls: Controls

    var body: some View {
        VStack(spacing: 18) {
            art.frame(height: artHeight)
            Text(title).font(.system(size: 26, weight: .semibold))
            Text(text)
                .font(.title3)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 420)
            controls
        }
        .padding(.top, 36)
        .padding(.horizontal, 40)
        .frame(maxHeight: .infinity, alignment: .top)
    }
}

/// Step artwork in the app icon's style; floats in gently.
private struct StepArt: View {
    let name: String
    @State private var shown = false
    var body: some View {
        Image(name)
            .resizable()
            .scaledToFit()
            .frame(width: 170, height: 170)
            .shadow(color: .black.opacity(0.25), radius: 18, y: 10)
            .scaleEffect(shown ? 1 : 0.85)
            .opacity(shown ? 1 : 0)
            .onAppear { withAnimation(.spring(duration: 0.6, bounce: 0.3).delay(0.1)) { shown = true } }
    }
}

private struct StatusPill: View {
    let ok: Bool
    let okText: LocalizedStringKey
    let waitingText: LocalizedStringKey
    var body: some View {
        Label(ok ? okText : waitingText, systemImage: ok ? "checkmark.circle.fill" : "circle.dashed")
            .foregroundStyle(ok ? Color.green : Color.secondary)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(.quaternary.opacity(0.6), in: .capsule)
            .contentTransition(.symbolEffect(.replace))
            .animation(.spring(duration: 0.4), value: ok)
    }
}

// MARK: - Pages

private struct WelcomePage: View {
    var body: some View {
        PageLayout(title: "Welcome to BsideNotch",
                   text: "A notch on the side of your screen. Push the cursor against the right edge for your AI agents, the left edge for volume, brightness and batteries.") {
            EdgeDemo()
        } controls: { EmptyView() }
    }
}

/// Small screen with a cursor gliding to the right edge and the strip sliding out, on a loop.
private struct EdgeDemo: View {
    var body: some View {
        PhaseAnimator([0, 1, 2, 2]) { phase in
            EdgeDemoFrame(phase: phase)
        } animation: { phase in
            phase == 0 ? .easeInOut(duration: 0.6) : phase == 1 ? .easeInOut(duration: 1.1) : .spring(duration: 0.6, bounce: 0.25)
        }
    }
}

/// One frame of the demo: 0 = cursor in the middle, 1 = cursor at the edge, 2 = strip out.
struct EdgeDemoFrame: View {
    let phase: Int
    private let screen = RoundedRectangle(cornerRadius: 26, style: .continuous)

    var body: some View {
        let open = phase == 2
        ZStack(alignment: .trailing) {
            screen.fill(LinearGradient(colors: [Color(white: 0.95), Color(white: 0.8)], startPoint: .topLeading, endPoint: .bottomTrailing))
            // Same proportions as the real strip: long S-curves blending into the edge.
            SideNotchShape(edge: .right, taper: 38)
                .fill(.black)
                .frame(width: open ? 23 : 1.5, height: 140)
                .overlay(alignment: .trailing) {
                    VStack(spacing: 7) {
                        ForEach([0.62, 0.3], id: \.self) { p in
                            ZStack {
                                Circle().stroke(.white.opacity(0.25), lineWidth: 2)
                                Circle().trim(from: 0, to: p).stroke(p > 0.5 ? Color.white : Color.mint, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                                    .rotationEffect(.degrees(-90))
                            }
                            .frame(width: 14, height: 14)
                        }
                    }
                    .padding(.trailing, 4.5)
                    .opacity(open ? 1 : 0)
                    .scaleEffect(open ? 1 : 0.6, anchor: .trailing)
                }
                .padding(.trailing, 3.5)   // glued to the inside of the bezel
            Image(systemName: "cursorarrow")
                .font(.system(size: 19))
                .foregroundStyle(.black)
                .shadow(color: .white, radius: 0.6)
                .shadow(color: .white, radius: 0.6)
                .offset(x: phase == 0 ? -150 : -7, y: phase == 0 ? 20 : 36)
        }
        .clipShape(screen)
        .overlay(screen.strokeBorder(Color(white: 0.12), lineWidth: 4))
        .compositingGroup()
        .shadow(color: .black.opacity(0.25), radius: 16, y: 8)
        .frame(width: 290, height: 180)
    }
}

private struct AccessibilityPage: View {
    @State private var trusted = AXIsProcessTrusted()

    var body: some View {
        PageLayout(title: "Volume and brightness keys",
                   text: "To show the level on the left edge instead of the system indicator, BsideNotch reads the media keys. macOS asks for Accessibility access for that.") {
            StepArt(name: "step-keys")
        } controls: {
            VStack(spacing: 14) {
                StatusPill(ok: trusted, okText: "Accessibility access granted", waitingText: "Not granted yet")
                if !trusted {
                    Button("Grant Access…") {
                        _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
                    }
                    .buttonStyle(.glass)
                    Text("You can skip this - the keys then keep the system indicator.").font(.caption).foregroundStyle(.tertiary)
                }
            }
        }
        .task {
            while !Task.isCancelled {
                trusted = AXIsProcessTrusted()
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }
}

private struct BluetoothPage: View {
    @State private var status = CBManager.authorization

    var body: some View {
        PageLayout(title: "Devices",
                   text: "BsideNotch shows the battery of your trackpad, headphones and other accessories, and greets them the moment they connect. Instant notices need Bluetooth access.") {
            StepArt(name: "step-devices")
        } controls: {
            VStack(spacing: 14) {
                StatusPill(ok: status == .allowedAlways, okText: "Bluetooth access granted",
                           waitingText: status == .denied ? "Denied - turn it on in Privacy & Security" : "Not granted yet")
                if status == .notDetermined {
                    Button("Allow Bluetooth…") { NotificationCenter.default.post(name: .requestBluetooth, object: nil) }
                        .buttonStyle(.glass)
                    Text("You can skip this - batteries still show, connect notices may come a few seconds late.").font(.caption).foregroundStyle(.tertiary)
                }
            }
        }
        .task {
            while !Task.isCancelled {
                status = CBManager.authorization
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }
}

private struct AgentsPage: View {
    @AppStorage(Prefs.hiddenAgents) private var hidden = ""
    @State private var found: [String: Bool] = [:]

    var body: some View {
        PageLayout(title: "Your AI agents",
                   text: "The right edge shows how much of each agent's usage limit is left. Turn off the ones you don't use.") {
            HStack(spacing: 18) {
                ForEach(BumpItem.agents) { AgentLogo(item: $0, percent: 70, size: 64) }
            }
        } controls: {
            VStack(spacing: 8) {
                ForEach(Prefs.agentOrderList, id: \.self) { id in
                    if let item = BumpItem.agents.first(where: { $0.id == id }) {
                        HStack(spacing: 12) {
                            AgentLogo(item: item, percent: nil, size: 26)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(id).fontWeight(.medium)
                                Text(detail(id)).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Toggle("Show", isOn: shown(id)).labelsHidden().toggleStyle(.switch)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 12))
                    }
                }
            }
            .frame(maxWidth: 400)
        }
        .task { found = await detectAgents() }
    }

    private func detail(_ id: String) -> LocalizedStringKey {
        guard let ok = found[id] else { return "Checking…" }
        if ok { return id == "Claude Code" ? "Claude Code CLI found" : "Codex sessions found" }
        return id == "Claude Code" ? "CLI not found - install Claude Code to see limits" : "No sessions yet - run Codex CLI once"
    }

    private func shown(_ id: String) -> Binding<Bool> {
        Binding {
            !hidden.split(separator: "\n").contains(Substring(id))
        } set: { on in
            var list = hidden.split(separator: "\n").map(String.init).filter { $0 != id }
            if !on { list.append(id) }
            hidden = list.joined(separator: "\n")
        }
    }
}

@concurrent nonisolated private func detectAgents() async -> [String: Bool] {
    let fm = FileManager.default
    let codexHome = ProcessInfo.processInfo.environment["CODEX_HOME"].map { URL(fileURLWithPath: $0) }
        ?? fm.homeDirectoryForCurrentUser.appending(path: ".codex")
    let sessions = (try? fm.contentsOfDirectory(atPath: codexHome.appending(path: "sessions").path)) ?? []
    return ["Claude Code": claudeCLIPath() != nil, "Codex": !sessions.isEmpty]
}

/// Optional features, all in one place; each can be changed later in Settings.
private struct ExtrasPage: View {
    @AppStorage(Prefs.calendar) private var calendar = true
    @AppStorage(Prefs.pomodoroEdge) private var pomodoroEdge = "left"
    @AppStorage(Prefs.fileTray) private var fileTray = true
    @AppStorage(Prefs.airDrop) private var airDrop = true
    @AppStorage(Prefs.musicCard) private var music = true
    @AppStorage(Prefs.audioCard) private var output = true
    @AppStorage(Prefs.privacyGlow) private var privacy = true
    @AppStorage(Prefs.mirror) private var mirror = true
    @State private var calendarAccess = EKEventStore.authorizationStatus(for: .event)
    @State private var hooks = ClaudeHooks.isInstalled
    @State private var hooksError: String?

    var body: some View {
        PageLayout(title: "Extras", text: "Pick what else the strips do. Everything can be changed and rearranged later in Settings.", artHeight: 64) {
            HStack(spacing: 14) {
                ForEach(["calendar", "timer", "tray.full.fill", "dot.radiowaves.up.forward", "playpause.fill"], id: \.self) { symbol in
                    Image(systemName: symbol)
                        .font(.system(size: 20, weight: .medium))
                        .foregroundStyle(.white)
                        .frame(width: 46, height: 46)
                        .background(.black, in: .circle)
                }
            }
        } controls: {
            Grid(horizontalSpacing: 10, verticalSpacing: 10) {
                GridRow {
                    tile("calendar", "Calendar", calendarDetail, $calendar, action: calendarAction)
                        .help(calendarAccess == .fullAccess || calendarAccess == .notDetermined ? "" : "Denied - turn it on in Privacy & Security")
                    tile("timer", "Pomodoro", "Timer, left edge", Binding { pomodoroEdge != "off" } set: { pomodoroEdge = $0 ? "left" : "off" })
                }
                GridRow {
                    tile("tray.full.fill", "File tray", "Right edge", $fileTray)
                    tile("dot.radiowaves.up.forward", "AirDrop", "Left edge", $airDrop)
                }
                GridRow {
                    tile("playpause.fill", "Music", "Play, previous, next", $music)
                    tile("hifispeaker.2.fill", "Audio output", "Switch speakers", $output)
                }
                GridRow {
                    tile("sparkles", "Agent status", hooksError != nil ? "Could not connect" : hooks ? "Claude Code connected" : "Claude Code colours",
                         Binding { hooks } set: { on in
                             do { try ClaudeHooks.set(installed: on); hooksError = nil } catch { hooksError = "Could not connect" }
                             hooks = ClaudeHooks.isInstalled
                         })
                    tile("video.fill", "Camera & mic", "Colour while in use", $privacy)
                }
                GridRow {
                    tile("person.crop.circle", "Mirror", "Camera on hover, left", $mirror)
                    Color.clear.gridCellUnsizedAxes([.horizontal, .vertical])
                }
            }
            .frame(maxWidth: 480)
        }
        .task {
            while !Task.isCancelled {
                calendarAccess = EKEventStore.authorizationStatus(for: .event)
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    private var calendarDetail: LocalizedStringKey {
        switch calendarAccess {
        case .fullAccess: "Today, right edge"
        case .notDetermined: calendar ? "Allow…" : "Asks for access"
        default: "Allow in Settings…"
        }
    }

    /// What a click on the calendar tile's detail does: macOS asks only once, later the access is changed in System Settings.
    private var calendarAction: (() -> Void)? {
        switch calendarAccess {
        case .fullAccess: nil
        case .notDetermined: calendar ? { NotificationCenter.default.post(name: .requestCalendar, object: nil) } : nil
        default: { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars")!) }
        }
    }

    private func tile(_ symbol: String, _ name: LocalizedStringKey, _ detail: LocalizedStringKey, _ on: Binding<Bool>, action: (() -> Void)? = nil) -> some View {
        HStack(spacing: 10) {
            Image(systemName: symbol).font(.system(size: 15, weight: .medium)).frame(width: 22)
            VStack(alignment: .leading, spacing: 1) {
                Text(name).fontWeight(.medium)
                if let action {
                    Button(detail, action: action).buttonStyle(.link).font(.caption).lineLimit(1)
                } else {
                    Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            Spacer(minLength: 4)
            Toggle(name, isOn: Binding {
                on.wrappedValue
            } set: { value in
                withAnimation(.spring(duration: 0.3)) { on.wrappedValue = value }
                if name == "Calendar", value, !CalendarMonitor.authorized { NotificationCenter.default.post(name: .requestCalendar, object: nil) }
            })
            .labelsHidden()
            .toggleStyle(.switch)
            .controlSize(.small)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 12))
    }
}

private struct DonePage: View {
    var body: some View {
        PageLayout(title: "You're all set",
                   text: "Push the cursor against the right edge to try it. Settings and this guide are in the menu bar icon.") {
            StepArt(name: "step-done")
        } controls: {
            VStack(spacing: 8) { LoginItemToggle(title: "Open BsideNotch at login") }
                .toggleStyle(.switch)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 12))
        }
    }
}

/// "Open at login" switch for the welcome guide and Settings: shows the state macOS reports and, when it stays off, why.
struct LoginItemToggle: View {
    let title: LocalizedStringKey
    @State private var status = SMAppService.mainApp.status
    @State private var error: String?

    var body: some View {
        Toggle(title, isOn: Binding { status == .enabled } set: { set($0) })
            .task {
                while !Task.isCancelled {
                    let now = SMAppService.mainApp.status
                    if now != status { status = now; error = nil }
                    try? await Task.sleep(for: .seconds(1))
                }
            }
        if status == .requiresApproval {
            HStack {
                Text("Turned off in System Settings > Login Items").font(.caption).foregroundStyle(.secondary)
                Button("Open System Settings") { SMAppService.openSystemSettingsLoginItems() }.controlSize(.small)
            }
        } else if let error {
            Text(error).font(.caption).foregroundStyle(.red)
        }
    }

    private func set(_ on: Bool) {
        var failure: String?
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch { failure = error.localizedDescription }
        status = SMAppService.mainApp.status
        error = (status == .enabled) == on ? nil : failure
    }
}
