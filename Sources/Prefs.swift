import AppKit

/// UserDefaults keys and defaults shared by the settings window (@AppStorage) and the edges.
enum Prefs {
    static let agentOrder = "agentOrder"           // "\n"-joined agent ids
    static let hiddenAgents = "hiddenAgents"       // "\n"-joined agent ids
    static let ringWindow = "ringWindow"           // "5h" | "Week" | "max"
    static let limit5h = "limit5h"
    static let limitWeek = "limitWeek"
    static let batteryLow = "batteryLow"
    static let useDeviceLevel = "useDeviceLevel"
    static let alertWave = "alertWave"
    static let announceConnect = "announceConnect"
    static let announceDisconnect = "announceDisconnect"
    static let leftEnabled = "leftEnabled"
    static let rightEnabled = "rightEnabled"
    static let stripPosition = "stripPosition"     // "upper" | "center" | "lower"
    static let stripDisplay = "stripDisplay"       // "outer" (outer edges of the desktop) | "main" (menu bar display)
    static let replaceHUD = "replaceHUD"
    static let batteryCard = "batteryCard"
    static let musicCard = "musicCard"
    static let audioCard = "audioCard"
    static let calendar = "calendar"
    static let pomodoroEdge = "pomodoroEdge"
    static let fileTray = "fileTray"
    static let trayMinutes = "trayMinutes"   // how long a file waits in the tray; 0 = until the app quits
    static let leftLayout = "leftLayout"
    static let privacyGlow = "privacyGlow"
    static let mirror = "mirror"
    static let rightLayout = "rightLayout"
    static let airDrop = "airDrop"
    static let pomodoroMinutes = "pomodoroMinutes"
    static let hiddenDevices = "hiddenDevices"     // "\n"-joined device names
    static let checkUpdates = "checkUpdates"
    static let controlLabels = "controlLabels"   // labels of plain controls ("Silent off"); labels that carry data always show
    static let screenshots = "screenshots"
    static let screenshotFreeze = "screenshotFreeze"   // still image of the screen while the area is selected
    static let screenshotMarks = "screenshotMarks"     // toolbar after the selection; off = the shot is taken at once
    static let screenshotFolder = "screenshotFolder"   // path; "" = where macOS saves screenshots
    static let haptics = "haptics"                 // taps on a Force Touch trackpad
    static let agentHaptics = "agentHaptics"       // taps when an agent asks, finishes or fails
    static let stripTint = "stripTint"             // StripTint, for "semi" only
    static let stripStyle = "stripStyle"           // "black" | "semi" (dark tinted glass) | "glass" (the system's plain glass)
    static let clipboard = "clipboard"             // clipboard history with Cmd-Shift-V
    static let plainCopies = "plainCopies"         // every copy loses its formatting
    static let plainExcept = "plainExcept"         // "\n"-joined bundle ids whose copies keep their formatting
    static let cleanLinks = "cleanLinks"           // copied web addresses lose tracking parameters
    static let notes = "notes"                     // quick notes with Cmd-Shift-1, kept next to the clipboard history
    static let notesToApp = "notesToApp"           // quick notes are also added to a note in the Notes app
    static let notesAppTitle = "notesAppTitle"     // name of that note
    static let snippets = "snippets"               // JSON list of text shortcuts
    static let weatherCity = "weatherCity"         // city the weather is shown for
    static let cpuCard = "cpuCard"                 // processor load on the left strip
    static let ramCard = "ramCard"                 // memory in use on the left strip
    static let netCard = "netCard"                 // network speed on the left strip
    static let colorPicker = "colorPicker"         // colour picker on the left strip
    static let pickedColors = "pickedColors"       // recently picked colours, newest first, one "#RRGGBB" a line
    static let hiddenModules = "hiddenModules"     // "\n"-joined "edge.module" turned off with the eye in the page editor
    static let github = "github"                   // GitHub page on the right strip
    static let githubAuth = "githubAuth"           // "gh" (token from the GitHub CLI) | "token" (pasted, kept in the Keychain)
    static let weather = "weather"                 // weather in the calendar bubble
    static let statusPalette = "statusPalette"     // "default" | "friendly" (colour-blind friendly) | "custom"
    static let statusSymbols = "statusSymbols"     // an agent's state replaces its logo with a symbol (? ✓ ✕ ↻)
    static let colorWaiting = "colorWaiting"       // "#RRGGBB", used by the custom palette
    static let colorDone = "colorDone"
    static let colorFailed = "colorFailed"
    static let colorRenewed = "colorRenewed"
    static let excludedApps = "excludedApps"       // "\n"-joined bundle ids
    static let shortcutApps = "shortcutApps"       // "\n"-joined bundle ids where ⌘⇧V, ⌘⇧1 and ⌘⇧2 are left to the app

    static func register() {
        UserDefaults.standard.register(defaults: [
            agentOrder: BumpItem.agents.map(\.id).joined(separator: "\n"), hiddenAgents: "",
            ringWindow: "5h", limit5h: 90.0, limitWeek: 90.0, batteryLow: defaultLowBattery, useDeviceLevel: true,
            alertWave: true, announceConnect: true, announceDisconnect: true,
            leftEnabled: true, rightEnabled: true, stripPosition: "center", stripDisplay: "outer",
            replaceHUD: true, batteryCard: true, musicCard: true, audioCard: true, calendar: true, pomodoroEdge: "left", fileTray: true, trayMinutes: 30.0, airDrop: true, leftLayout: "", rightLayout: "", privacyGlow: true, mirror: true, pomodoroMinutes: 25.0, hiddenDevices: "", checkUpdates: true, controlLabels: true, screenshots: false, screenshotMarks: true, screenshotFolder: "", excludedApps: "", shortcutApps: "", stripStyle: "black", stripTint: "black", haptics: true, agentHaptics: true, clipboard: false, plainCopies: false, plainExcept: "", cleanLinks: false, notes: false, notesToApp: false, notesAppTitle: "BsideNotch", snippets: "[]",
            cpuCard: false, ramCard: false, netCard: false, colorPicker: false, hiddenModules: "", github: false, githubAuth: "gh", weather: false, weatherCity: "", statusPalette: "default", statusSymbols: NSWorkspace.shared.accessibilityDisplayShouldDifferentiateWithoutColor, colorWaiting: "#0A84FF", colorDone: "#30D158", colorFailed: "#FF453A", colorRenewed: "#FFD60A",
        ])
    }

    static func bool(_ key: String) -> Bool { UserDefaults.standard.bool(forKey: key) }
    static func double(_ key: String) -> Double { UserDefaults.standard.double(forKey: key) }
    static func string(_ key: String) -> String { UserDefaults.standard.string(forKey: key) ?? "" }
    static func list(_ key: String) -> [String] { string(key).split(separator: "\n").map(String.init) }

    /// The app in front is on the "Hidden in apps" list: strips are hidden and the keys keep the system HUD.
    static var frontExcluded: Bool {
        NSWorkspace.shared.frontmostApplication?.bundleIdentifier.map(list(excludedApps).contains) ?? false
    }

    /// The app in front is on the "Shortcuts off in apps" list: BsideNotch lets go of its shortcuts so the app gets them.
    static var frontKeepsShortcuts: Bool {
        NSWorkspace.shared.frontmostApplication?.bundleIdentifier.map(list(shortcutApps).contains) ?? false
    }

    private static let moduleSwitch = ["left.output": audioCard, "left.music": musicCard, "left.batteries": batteryCard, "left.privacy": privacyGlow,
                                       "left.mirror": mirror, "left.cpu": cpuCard, "left.ram": ramCard, "left.net": netCard, "left.picker": colorPicker, "right.tray": fileTray, "right.calendar": calendar, "right.weather": weather]

    /// Whether a strip module is turned on: by its own switch where it has one, by the hidden list otherwise.
    /// The four GitHub widgets also need the GitHub page on.
    static func moduleOn(_ module: String, edge: String) -> Bool {
        if module == "pomodoro" { return string(pomodoroEdge) == edge }
        if let key = moduleSwitch["\(edge).\(module)"] { return bool(key) || (Demo.on && ["weather", "cpu", "ram"].contains(module)) }
        return !list(hiddenModules).contains("\(edge).\(module)") && (!module.hasPrefix("gh") || bool(github) || Demo.on)
    }

    static func setModule(_ module: String, edge: String, on: Bool) {
        let defaults = UserDefaults.standard
        if module == "pomodoro" { return defaults.set(on ? edge : "off", forKey: pomodoroEdge) }
        if let key = moduleSwitch["\(edge).\(module)"] { return defaults.set(on, forKey: key) }
        if on, module.hasPrefix("gh") { defaults.set(true, forKey: github) }
        let hidden = list(hiddenModules).filter { $0 != "\(edge).\(module)" } + (on ? [] : ["\(edge).\(module)"])
        defaults.set(hidden.joined(separator: "\n"), forKey: hiddenModules)
    }

    /// Agent ids in the user's order; agents added in a later version are appended.
    static var agentOrderList: [String] {
        let all = BumpItem.agents.map(\.id)
        let saved = list(agentOrder).filter(all.contains)
        return saved + all.filter { !saved.contains($0) }
    }
}
