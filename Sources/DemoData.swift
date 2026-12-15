import Foundation

/// Demo mode for screenshots and recordings: launched with `-demo YES`, the app shows the same made-up data every time
/// in place of real limits, sessions, events, devices and clipboard contents, and writes none of it to disk.
/// Add `-AppleLanguages "(en)"` to get English texts whatever the system language is.
@MainActor enum Demo {
    nonisolated static let on = UserDefaults.standard.bool(forKey: "demo")

    static var usage: [String: [UsageWindow]] {
        let now = Date()
        return [
            "Claude Code": [UsageWindow(label: "5h", percent: 42, resetsAt: now.addingTimeInterval(2.2 * 3600)),
                            UsageWindow(label: "Week", percent: 18, resetsAt: now.addingTimeInterval(4 * 86400))],
            "Codex": [UsageWindow(label: "5h", percent: 27, resetsAt: now.addingTimeInterval(3.5 * 3600)),
                      UsageWindow(label: "Week", percent: 9, resetsAt: now.addingTimeInterval(5 * 86400))],
        ]
    }

    static let sessions = ["Claude Code": String(localized: "\(2) sessions: ") + "website, api", "Codex": String(localized: "Session: ") + "mobile-app"]
    static let working: Set = ["Claude Code"]
    static let calendar = CalendarSummary(dot: true, lines: ["10:00  Design review", "14:30  Lunch with Alex", "16:00  Release notes"], events: [
        TodayEvent(title: "Design review", start: Date().addingTimeInterval(45 * 60), end: Date().addingTimeInterval(105 * 60), allDay: false),
        TodayEvent(title: "Lunch with Alex", start: Date().addingTimeInterval(3 * 3600), end: Date().addingTimeInterval(4 * 3600), allDay: false),
        TodayEvent(title: "Release notes", start: Date().addingTimeInterval(5 * 3600), end: Date().addingTimeInterval(6 * 3600), allDay: false),
    ])
    static let github = GitHubSummary(login: "octocat", reviews: [
        GitHubPull(title: "Fix zoom rounding at 400%", repo: "acme/viewer", number: 1262, checks: "SUCCESS", review: "REVIEW_REQUIRED"),
        GitHubPull(title: "Add export presets", repo: "acme/viewer", number: 1249, checks: "PENDING", review: "REVIEW_REQUIRED"),
    ], reviewCount: 2, mine: [
        GitHubPull(title: "Gallery: lazy thumbnails", repo: "acme/viewer", number: 1258, checks: "SUCCESS", review: "APPROVED"),
        GitHubPull(title: "Histogram clipping overlay", repo: "acme/viewer", number: 1251, checks: "FAILURE", review: nil),
        GitHubPull(title: "Loader cleanup", repo: "acme/tools", number: 1240, checks: "PENDING", review: "REVIEW_REQUIRED"),
    ], mineCount: 3, commitsToday: 7, commitRepos: ["viewer 5", "tools 2"], yearTotal: 312,
        days: (0..<105).map { [0, 2, 5, 1, 0, 3, 8, 4, 0, 1, 6][$0 * 7 % 11] })
    static let notes = [
        "Ask Alex about the launch date", "Idea: weekly digest of agent costs", "Renew the developer certificate before March",
        "Book the dentist - Thursday after 4 pm", "Changelog: mention the new GitHub page",
    ].enumerated().map { ClipEntry(date: Date().addingTimeInterval(-Double($0.offset) * 5400), text: $0.element, note: true) }
    static let weather = WeatherNow(temperature: 12, symbol: "cloud.sun.fill", high: 14, low: 6)

    static let batteries = [
        DeviceBattery(name: "AirPods Pro", percent: 86, symbol: batterySymbol(name: "AirPods Pro", kind: "")),
        DeviceBattery(name: "Magic Trackpad", percent: 64, symbol: batterySymbol(name: "Magic Trackpad", kind: "")),
        DeviceBattery(name: "Magic Keyboard", percent: 47, symbol: batterySymbol(name: "Magic Keyboard", kind: "")),
    ]

    static let snippets = [
        Snippet(trigger: ":sig", text: "Best regards,\nAlex"), Snippet(trigger: ":mail", text: "alex@example.com"),
        Snippet(trigger: ":addr", text: "1 Infinite Loop, Cupertino"), Snippet(trigger: ":thx", text: "Thanks, that works for me!"),
    ]
    nonisolated static let track = "Night Drive - Coastline"
    nonisolated static let outputs = [
        AudioOutputs.Device(id: 1, name: "MacBook Pro Speakers", symbol: "laptopcomputer"),
        AudioOutputs.Device(id: 2, name: "AirPods Pro", symbol: "airpods.pro"),
        AudioOutputs.Device(id: 3, name: "Studio Display", symbol: "display"),
    ]

    /// Thirty days of token use: weekdays busier than weekends, the same figures on every launch.
    static var tokens: [TokenEntry] {
        let format = DateFormatter()
        format.dateFormat = "yyyy-MM-dd"
        let rows = [("Claude Code", "claude-opus-5-5", "website", 9.0), ("Claude Code", "claude-sonnet-5-5", "api", 3.5), ("Codex", "gpt-6.2-sol", "mobile-app", 2.0)]
        var entries: [TokenEntry] = []
        for back in 0..<30 {
            let date = Calendar.current.date(byAdding: .day, value: -back, to: Date())!
            let weekend = Calendar.current.isDateInWeekend(date)
            for (index, row) in rows.enumerated() {
                let wave = 0.55 + 0.45 * abs(sin(Double(back * 3 + index * 5)))   // 0.55...1, different per day and row
                let cost = row.3 * wave * (weekend ? 0.25 : 1)
                entries.append(TokenEntry(day: format.string(from: date), agent: row.0, model: row.1, project: row.2, session: "demo-\(back)-\(index)",
                                          count: TokenCount(total: Int(cost * 2_100_000), output: Int(cost * 14_000), cost: cost, seconds: cost * 420)))
            }
        }
        return entries
    }

    /// A week of limit samples every half hour: the 5-hour window fills and resets, the weekly one climbs to today's figure.
    static var history: [UsageSample] {
        var samples: [UsageSample] = []
        for step in 0..<336 {
            let at = Date().addingTimeInterval(Double(step - 335) * 1800)
            for (agent, peak, week) in [("Claude Code", 78.0, 18.0), ("Codex", 46.0, 9.0)] {
                let last = agent == "Claude Code" ? 42.0 : 27.0
                samples.append(UsageSample(at: at, agent: agent, window: "5h", percent: step == 335 ? last : peak * Double(step % 10) / 9))
                samples.append(UsageSample(at: at, agent: agent, window: "Week", percent: week * Double(step) / 335))
            }
        }
        return samples
    }

    static var clips: [ClipEntry] {
        let texts = ["https://github.com/boredmarcin/BsideNotch", "Thanks, the build looks great - shipping it today.",
                     "func greet(_ name: String) -> String", "#0B0B0D", "Meeting moved to 14:30", "brew install xcodegen", "Lorem ipsum dolor sit amet"]
        let apps = ["com.apple.Safari", "com.apple.mail", "com.apple.dt.Xcode", "com.apple.Notes", "com.apple.MobileSMS", "com.apple.Terminal", "com.apple.TextEdit"]
        return texts.indices.map { ClipEntry(date: Date().addingTimeInterval(Double(-$0) * 420), text: texts[$0], app: apps[$0]) }
    }
}
