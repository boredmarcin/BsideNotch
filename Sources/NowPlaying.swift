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

extension NowPlaying {
    /// Sends the button straight to Spotify or Music (the one playing, else the first running), so a video
    /// in a browser is left alone. Falls back to the media key when neither player is running.
    static func control(_ key: PlaybackKey) {
        let running = players.filter { p in NSRunningApplication.runningApplications(withBundleIdentifier: p.0).isEmpty == false }.map(\.1)
        guard !running.isEmpty else { Playback.press(key); return }
        let command = switch key { case .play: "playpause"; case .next: "next track"; case .previous: "previous track" }
        DispatchQueue.global(qos: .userInitiated).async {
            let target = running.first { name in
                var error: NSDictionary?
                return NSAppleScript(source: "tell application \"\(name)\" to return (player state as text)")?
                    .executeAndReturnError(&error).stringValue == "playing"
            } ?? running[0]
            var error: NSDictionary?
            NSAppleScript(source: "tell application \"\(target)\" to \(command)")?.executeAndReturnError(&error)
        }
    }
}
