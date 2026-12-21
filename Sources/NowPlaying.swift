import AppKit

/// Current track from Spotify or Music, asked over Apple Events. Only apps already running are asked,
/// so nothing gets launched; macOS asks once per app for permission.
enum NowPlaying {
    private static let players = [("com.spotify.client", "Spotify"), ("com.apple.Music", "Music")]

    /// "Artist - Title" of the player that is playing, else of a paused one; nil when neither player is running or allowed. Runs off the main thread.
    static func fetch(_ done: @escaping @MainActor (String?) -> Void) {
        if Demo.on { DispatchQueue.main.async { MainActor.assumeIsolated { done(Demo.track) } }; return }
        let running = players.filter { p in NSRunningApplication.runningApplications(withBundleIdentifier: p.0).isEmpty == false }
        DispatchQueue.global(qos: .userInitiated).async {
            var replies: [String] = []
            for (_, name) in running {
                let source = """
                tell application "\(name)"
                    if player state is stopped then return ""
                    set mark to "paused"
                    if player state is playing then set mark to "playing"
                    return mark & tab & (artist of current track) & " - " & (name of current track)
                end tell
                """
                var error: NSDictionary?
                if let out = NSAppleScript(source: source)?.executeAndReturnError(&error).stringValue { replies.append(out) }
            }
            let text = currentTrack(replies)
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

extension NowPlaying {
    private static var musicRunning: Bool { !NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.Music").isEmpty }

    /// Speakers the Music app can play to; empty when Music is not running (it is never launched for this).
    static func airPlay(_ done: @escaping @MainActor ([AirPlayDevice]) -> Void) {
        guard musicRunning, !Demo.on else { DispatchQueue.main.async { MainActor.assumeIsolated { done([]) } }; return }
        DispatchQueue.global(qos: .userInitiated).async {
            let source = """
            tell application "Music"
                set out to ""
                repeat with d in AirPlay devices
                    set out to out & (name of d) & tab & (kind of d as text) & tab & (selected of d as text) & linefeed
                end repeat
                return out
            end tell
            """
            var error: NSDictionary?
            let devices = airPlayDevices(NSAppleScript(source: source)?.executeAndReturnError(&error).stringValue ?? "")
            DispatchQueue.main.async { MainActor.assumeIsolated { done(devices) } }
        }
    }

    /// Adds the speaker to, or takes it out of, the ones Music plays to.
    static func setAirPlay(_ name: String, selected: Bool, then done: @escaping @MainActor () -> Void) {
        guard musicRunning else { return }
        DispatchQueue.global(qos: .userInitiated).async {
            var error: NSDictionary?
            NSAppleScript(source: "tell application \"Music\" to set selected of (first AirPlay device whose name is \(appleScriptString(name))) to \(selected)")?
                .executeAndReturnError(&error)
            DispatchQueue.main.async { MainActor.assumeIsolated { done() } }
        }
    }
}
