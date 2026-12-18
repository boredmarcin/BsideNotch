import AppKit
import CoreBluetooth
import IOKit.ps
import notify
import SwiftUI

@main
struct BsideNotchApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate
    init() { Prefs.register() }
    var body: some Scene {
        Settings { SettingsView() }
    }
}

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate {
    private var edges: [EdgeController] = []
    private var monitors: [Any] = []
    private var keyTap: MediaKeyTap?
    private var tapRetry: Timer?
    private var usage: UsageMonitor?
    private var batteryTimer: Timer?
    private var batteryReading = false
    private var batteryTicks = 0
    private var profilerDevices: [DeviceBattery] = []   // last system_profiler result, kept between its runs
    private var lastBatteryLog = ""
    private var powerTokens: [Int32] = []
    private var bluetooth: BluetoothWatcher?
    private var activity: AgentActivityMonitor?
    private var calendar: CalendarMonitor?
    private var pomodoroEnds: Date?
    private var pomodoroTimer: Timer?
    private var dragTimer: Timer?
    private var sensorTimer: Timer?

    private var updateTimer: Timer?
    private var menuBar: MenuBarPanel?

    /// Asks GitHub for the latest release at launch and once a day; only the menu bar shows the result.
    private func scheduleUpdateCheck() {
        checkForUpdate()
        updateTimer = Timer.scheduledTimer(withTimeInterval: 24 * 3600, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkForUpdate() }
        }
    }

    func checkForUpdate() {
        guard Prefs.bool(Prefs.checkUpdates) else { AppModel.shared.update = nil; return }
        Task {
            guard let latest = await UpdateCheck.latest() else { return }
            let current = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
            AppModel.shared.update = isNewer(latest.version, than: current) ? latest : nil
            log.info("update check: latest \(latest.version, privacy: .public), running \(current, privacy: .public)")
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        try? FileManager.default.removeItem(at: AgentActivityMonitor.eventsURL)
        try? FileManager.default.removeItem(at: ScreenshotTool.folder)
        WidgetFeed.clear()
    }

    /// bsidenotch://agent/<name> from the desktop widget: brings forward that agent's session, else opens the menu bar window.
    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls where url.scheme == "bsidenotch" && url.host() == "agent" {
            let agent = url.lastPathComponent
            if let cwd = activity?.jumpTarget(agent: agent), AgentJump.focus(agent: agent, cwd: cwd) { continue }
            menuBar?.toggle()
        }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        ClaudeHooks.upgrade()
        menuBar = MenuBarPanel()
        MenuBarHider.shared.apply()
        MenuBarRestriction.shared.apply()
        scheduleUpdateCheck()
        WidgetFeed.endOldWidgetProcess()
        WidgetFeed.startCostRefresh()
        ScreenshotTool.shared.onShot = { [weak self] url in self?.edges.first { $0.edge == .right }?.addToTray(url) }
        ScreenshotTool.shared.apply()
        ClipboardHistory.shared.apply()
        SnippetExpander.shared.apply()
        WeatherMonitor.shared.apply()
        edges = [EdgeController(edge: .left), EdgeController(edge: .right)]

        // Global monitor sees moves over other apps, local one over our own panels; drags and releases count too.
        let moves: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged, .leftMouseUp, .rightMouseUp]
        monitors += [
            NSEvent.addGlobalMonitorForEvents(matching: moves) { [weak self] _ in
                MainActor.assumeIsolated { self?.trackMouse() }
            } as Any,
            NSEvent.addLocalMonitorForEvents(matching: moves) { [weak self] event in
                MainActor.assumeIsolated { self?.trackMouse() }
                return event
            } as Any,
            NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
                MainActor.assumeIsolated {
                    let point = NSEvent.mouseLocation
                    self?.edges.forEach { $0.scroll(event, at: point) }
                }
                return event
            } as Any,
        ]
        // While a button is held (dragging a file towards an edge) the pointer is followed even if
        // the drag session keeps the move events to itself.
        dragTimer = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { if NSEvent.pressedMouseButtons & 1 != 0 { self?.trackMouse() } }
        }
        // Camera and microphone use, polled (cheap property reads) for the left strip's privacy colour.
        sensorTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.edges.first { $0.edge == .left }?.setSensors(camera: !MirrorUse.recent && Sensors.cameraInUse, mic: Sensors.micInUse)
            }
        }
        startKeyTap()
        let agents = edges.first { $0.edge == .right }
        usage = UsageMonitor { agent, windows in
            AppModel.shared.record(agent, windows)
            agents?.setUsage(agent, windows)
        }
        if Demo.on {
            AppModel.shared.usage = Demo.usage
            AppModel.shared.updatedAt = Demo.usage.mapValues { _ in Date() }
            for (agent, windows) in Demo.usage { agents?.setUsage(agent, windows) }
        } else {
            usage?.start()
        }
        activity = AgentActivityMonitor { waiting, signal, sessions, working in
            agents?.setActivity(waiting: waiting, signal: signal, sessions: sessions, working: working)
        }
        if Demo.on {
            agents?.setActivity(waiting: [], signal: nil, sessions: Demo.sessions, working: Demo.working)
        } else {
            activity?.start()
        }
        agents?.onAgentTap = { [weak self] agent in
            guard let cwd = self?.activity?.jumpTarget(agent: agent) else { return }
            let found = AgentJump.focus(agent: agent, cwd: cwd)
            log.info("agent jump: \(agent, privacy: .public) \(found ? "host app brought forward" : "no host app found", privacy: .public)")
        }
        GitHubMonitor.shared.onChange = { agents?.refreshCards() }
        WeatherMonitor.shared.onChange = { agents?.refreshCards() }
        GitHubMonitor.shared.apply()
        calendar = CalendarMonitor { summary in agents?.setCalendar(summary) }
        if Demo.on { agents?.setCalendar(Demo.calendar) } else { calendar?.start() }
        edges.forEach { $0.onPomodoroTap = { [weak self] in self?.togglePomodoro() } }
        agents?.onCalendarTap = { [weak self] in
            if CalendarMonitor.authorized {
                NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Calendar.app"))
            } else {
                self?.calendar?.requestAccess()
            }
        }
        readBatteries()
        bluetooth = BluetoothWatcher { [weak self] name, symbol, connected in
            self?.edges.first { $0.edge == .left }?.announceDevice(name: name, symbol: symbol, connected: connected)
            self?.readBatteries() // pick up the battery level as soon as macOS has it
        }
        AudioOutputs.watchBluetooth { [weak self] name in
            self?.edges.first { $0.edge == .left }?.announceDevice(name: name, symbol: batterySymbol(name: name, kind: "headphones"), connected: true)
        }
        // Bluetooth access is asked for in the welcome guide, not on launch.
        if CBManager.authorization == .allowedAlways { bluetooth?.start() }
        NotificationCenter.default.addObserver(forName: .requestBluetooth, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.bluetooth?.start() }
        }
        NotificationCenter.default.addObserver(forName: .requestCalendar, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.calendar?.requestAccess() }
        }
        NotificationCenter.default.addObserver(forName: .showOnboarding, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { Onboarding.show() }
        }
        if !UserDefaults.standard.bool(forKey: Onboarding.doneKey) { Onboarding.show() }
        // Power source changes (accessory attached, level changed) trigger an immediate read; the timer is a fallback.
        for name in [kIOPSNotifyAttach, kIOPSNotifyAnyPowerSource] {
            var token: Int32 = 0
            notify_register_dispatch(name, &token, .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    log.info("power source notification \(name, privacy: .public)")
                    self?.readBatteries()
                }
            }
            powerTokens.append(token)
        }
        // Power sources every 5 s (a reconnect shows up within seconds; the attach notification does not
        // fire for Bluetooth accessories), system_profiler every 2 min.
        batteryTimer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.readBatteries() }
        }
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.edges.forEach { $0.reposition() } }
        }
        NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.applyPrefs() }
        }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.edges.forEach { $0.applyPrefs() }
                ClipboardHistory.shared.applyShortcuts()
                ScreenshotTool.shared.apply()
            }
        }
        NotificationCenter.default.addObserver(forName: .previewAlert, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.edges.forEach { $0.previewAlert() } }
        }
    }

    /// Start or stop a focus session; its end flashes the strip orange (colour only, no window).
    private func togglePomodoro() {
        if pomodoroEnds != nil { return finishPomodoro(completed: false) }
        let length = Prefs.double(Prefs.pomodoroMinutes) * 60
        let ends = Date().addingTimeInterval(length)
        pomodoroEnds = ends
        pomodoroTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                let left = ends.timeIntervalSinceNow
                if left <= 0 { return self?.finishPomodoro(completed: true) ?? () }
                self?.edges.forEach { $0.setPomodoro(progress: 1 - left / length, endsAt: ends) }
            }
        }
        edges.forEach { $0.setPomodoro(progress: 0, endsAt: ends) }
    }

    private func finishPomodoro(completed: Bool) {
        pomodoroTimer?.invalidate()
        pomodoroEnds = nil
        edges.forEach { edge in
            edge.setPomodoro(progress: nil, endsAt: nil)
            if completed && edge.showsPomodoro { edge.flash(.orange) }
        }
    }

    /// Settings changed: edges, agent list, thresholds and hidden devices take effect right away.
    private func applyPrefs() {
        edges.forEach { $0.applyPrefs() }
        let agents = edges.first { $0.edge == .right }
        for (agent, windows) in AppModel.shared.usage { agents?.setUsage(agent, windows) }
        readBatteries()
    }

    /// Starts once Accessibility is granted (asked for in the welcome guide), retrying until then;
    /// without it the keys keep the system HUD.
    private func startKeyTap() {
        let tap = MediaKeyTap { [weak self] key, down, fine in self?.handleKey(key, down: down, fine: fine) ?? false }
        keyTap = tap
        if tap.start() { return }
        tapRetry = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.keyTap?.start() ?? true else { return }
                self.tapRetry?.invalidate()
            }
        }
    }

    private func handleKey(_ key: MediaKey, down: Bool, fine: Bool) -> Bool {
        guard Prefs.bool(Prefs.replaceHUD), Prefs.bool(Prefs.leftEnabled), !Prefs.frontExcluded,
              let hudEdge = edges.first(where: { $0.edge == .left }) else { return false }
        switch key {
        case .volumeUp, .volumeDown, .mute:
            guard var level = Volume.level else { return false }
            if down {
                var muted = Volume.muted
                if key == .mute {
                    muted.toggle()
                } else {
                    level = stepped(level, up: key == .volumeUp, fine: fine)
                    Volume.setLevel(level)
                    muted = level == 0
                }
                Volume.setMuted(muted)
                hudEdge.showHUD(HUD(symbol: muted ? "speaker.slash.fill" : "speaker.wave.2.fill", level: muted ? 0 : level))
            }
            return true
        case .brightnessUp, .brightnessDown:
            guard var level = Brightness.level else { return false }
            if down {
                level = stepped(level, up: key == .brightnessUp, fine: fine)
                Brightness.setLevel(level)
                hudEdge.showHUD(HUD(symbol: "sun.max.fill", level: level))
            }
            return true
        }
    }

    private func readBatteries() {
        guard !batteryReading else { return } // notifications come in bursts; one read at a time
        batteryReading = true
        let withProfiler = batteryTicks % 24 == 0
        batteryTicks += 1
        let controls = edges.first { $0.edge == .left }
        Task {
            if withProfiler { profilerDevices = await BatteryReader.bluetoothProfiler() }
            var batteries = await BatteryReader.powerSources()
            batteries += profilerDevices.filter { p in !batteries.contains { $0.name == p.name } }
            if Demo.on { batteries = Demo.batteries }
            let fallback = Prefs.double(Prefs.batteryLow), useDevice = Prefs.bool(Prefs.useDeviceLevel)
            for i in batteries.indices { batteries[i].low = isLow(batteries[i], fallback: fallback, useDeviceLevel: useDevice) }
            if AppModel.shared.batteries != batteries { AppModel.shared.batteries = batteries }
            let summary = batteries.map { "\($0.name) \(Int($0.percent))% #\($0.connection ?? "-")" }.joined(separator: ", ")
            if summary != lastBatteryLog { log.info("batteries: \(summary)") }
            lastBatteryLog = summary
            let hidden = Prefs.list(Prefs.hiddenDevices)
            controls?.setBatteries(batteries.filter { !hidden.contains($0.name) })
            batteryReading = false
        }
    }

    private func trackMouse() {
        let point = NSEvent.mouseLocation
        edges.forEach { $0.mouseMoved(to: point) }
    }
}
