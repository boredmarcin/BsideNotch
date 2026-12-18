import Foundation

/// Agent figures the app hands to its desktop widget: a JSON file the sandboxed widget may read.
struct WidgetSnapshot: Codable, Equatable {
    struct Window: Codable, Equatable {
        var label: String        // "5h" or "Week"
        var percent: Double
        var resetsAt: Date?
        var near: Bool           // at or past the alert threshold from the settings
    }
    struct Session: Codable, Equatable {
        var project: String
        var asks: Bool
        var working: Bool
    }
    struct Agent: Codable, Equatable {
        var name: String
        var windows: [Window]
        var status: Int?         // index into colors
        var sessions: [Session]
        var costToday: Double?   // nil until the app has counted the logs
        var costWeek: Double?
    }
    var agents: [Agent]
    var colors: [String]         // "#RRGGBB": waiting, finished, error, renewed

    /// ~/Library/Application Support/BsideNotch/Widget/agents.json. The widget reads it through a read-only
    /// sandbox exception for that folder, so the path starts from the real home folder, not the widget's container.
    static var url: URL {
        let home = getpwuid(getuid()).map { String(cString: $0.pointee.pw_dir) } ?? NSHomeDirectory()
        return URL(fileURLWithPath: home).appending(path: "Library/Application Support/BsideNotch/Widget/agents.json")
    }
}
