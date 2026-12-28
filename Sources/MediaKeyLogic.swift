/// NX_KEYTYPE codes of the media playback keys.
enum PlaybackKey: Int32 { case play = 16, next = 17, previous = 18 }

enum MediaKey { case volumeUp, volumeDown, mute, brightnessUp, brightnessDown }

/// Decodes `data1` of an NX_SYSDEFINED (subtype 8) event into a media key and its down state.
func mediaKey(data1: Int) -> (key: MediaKey, down: Bool)? {
    let down = (data1 & 0xFF00) >> 8 == 0x0A
    switch (data1 & 0xFFFF0000) >> 16 {
    case 0: return (.volumeUp, down)       // NX_KEYTYPE_SOUND_UP
    case 1: return (.volumeDown, down)     // NX_KEYTYPE_SOUND_DOWN
    case 2: return (.brightnessUp, down)   // NX_KEYTYPE_BRIGHTNESS_UP
    case 3: return (.brightnessDown, down) // NX_KEYTYPE_BRIGHTNESS_DOWN
    case 7: return (.mute, down)           // NX_KEYTYPE_MUTE
    default: return nil
    }
}

/// HID usages (page << 32 | usage) the volume, mute and brightness keys send.
private let mediaKeyUsages: Set<UInt64> = [
    0x7_0000_007F, 0x7_0000_0080, 0x7_0000_0081,                               // keyboard page: mute, volume up / down
    0xC_0000_00E2, 0xC_0000_00E9, 0xC_0000_00EA, 0xC_0000_006F, 0xC_0000_0070, // consumer page, with brightness up / down
    0xFF_0000_0004, 0xFF_0000_0005, 0xFF01_0000_0020, 0xFF01_0000_0021,        // Apple's own brightness up / down
]

/// Whether a keyboard's UserKeyMapping turns a volume or brightness key into some other key, so the media event never arrives.
func remapsMediaKeys(_ mapping: [[String: UInt64]]) -> Bool {
    mapping.contains { entry in
        guard let from = entry["HIDKeyboardModifierMappingSrc"], let to = entry["HIDKeyboardModifierMappingDst"] else { return false }
        return mediaKeyUsages.contains(from) && !mediaKeyUsages.contains(to)
    }
}

/// Next level on the same grid macOS uses: 16 steps, 64 with Shift+Option.
func stepped(_ level: Float, up: Bool, fine: Bool) -> Float {
    let step: Float = fine ? 1 / 64 : 1 / 16
    return min(1, max(0, ((level / step).rounded() + (up ? 1 : -1)) * step))
}

/// SF Symbol for an audio output, from its name and connection kind ("builtin", "bluetooth", "display", "airplay", other).
func outputSymbol(name: String, kind: String) -> String {
    let n = name.lowercased()
    if n.contains("airpods") { return n.contains("max") ? "airpods.max" : n.contains("pro") ? "airpods.pro" : "airpods" }
    if n.contains("beats") || n.contains("headphone") || n.contains("buds") { return "headphones" }
    switch kind {
    case "builtin": return "laptopcomputer"
    case "display": return "display"
    case "airplay": return "airplay.audio"
    case "bluetooth": return "headphones"
    default: return "hifispeaker.fill"
    }
}

/// Speaker the Music app can play to over AirPlay.
struct AirPlayDevice: Equatable { let name: String; let symbol: String; let selected: Bool }

/// Music's reply, one "name<tab>kind<tab>selected" line per speaker.
func airPlayDevices(_ reply: String) -> [AirPlayDevice] {
    reply.split(separator: "\n").compactMap { line in
        let f = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
        guard f.count == 3, !f[0].isEmpty else { return nil }
        let symbol = switch f[1] {
        case "HomePod": "homepod.fill"
        case "Apple TV": "appletv.fill"
        case "TV": "tv"
        case "computer": "laptopcomputer"
        case "Bluetooth device": "headphones"
        default: "hifispeaker.fill"
        }
        return AirPlayDevice(name: f[0], symbol: symbol, selected: f[2] == "true")
    }
}

/// Text as an AppleScript string literal.
func appleScriptString(_ text: String) -> String {
    "\"" + text.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
}

/// Track line from a player's reply; empty or bare separator means nothing is loaded.
func trackText(_ reply: String) -> String? {
    let t = reply.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !t.isEmpty, t != "-" else { return nil }
    if t.hasPrefix("- ") { return String(t.dropFirst(2)) }   // no artist (e.g. a podcast)
    return t
}

/// Track to show from the players' "playing<tab>track" / "paused<tab>track" replies: a playing one first, else the first paused one.
func currentTrack(_ replies: [String]) -> String? {
    let tracks = replies.compactMap { reply -> (playing: Bool, text: String)? in
        let parts = reply.split(separator: "\t", maxSplits: 1).map(String.init)
        guard parts.count == 2, let text = trackText(parts[1]) else { return nil }
        return (parts[0] == "playing", text)
    }
    return (tracks.first(where: \.playing) ?? tracks.first)?.text
}
