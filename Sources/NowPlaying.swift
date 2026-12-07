import AppKit

/// Current track from Spotify or Music, asked over Apple Events. Only apps already running are asked,
/// so nothing gets launched; macOS asks once per app for permission.
enum NowPlaying {
    private static let players = [("com.spotify.client", "Spotify"), ("com.apple.Music", "Music")]

    /// "Artist - Title", or nil when neither player is running or allowed. Runs off the main thread.
    static func fetch(_ done: @escaping @MainActor (String?) -> Void) {
        let running = players.filter { p in NSRunningApplication.runningApplications(withBundleIdentifier: p.0).isEmpty == false }
        DispatchQueue.global(qos: .userInitiated).async {
            var text: String?
            for (_, name) in running {
                let source = """
                tell application "\(name)"
                    if player state is stopped then return ""
                    return (artist of current track) & " - " & (name of current track)
                end tell
                """
                var error: NSDictionary?
                if let out = NSAppleScript(source: source)?.executeAndReturnError(&error).stringValue,
                   let track = trackText(out) { text = track; break }
            }
            DispatchQueue.main.async { MainActor.assumeIsolated { done(text) } }
        }
    }
}

/// Track line from a player's reply; empty or bare separator means nothing is loaded.
func trackText(_ reply: String) -> String? {
    let t = reply.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !t.isEmpty, t != "-" else { return nil }
    if t.hasPrefix("- ") { return String(t.dropFirst(2)) }   // no artist (e.g. a podcast)
    return t
}
