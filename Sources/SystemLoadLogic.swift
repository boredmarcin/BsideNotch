/// Share of processor time spent working between two readings of the tick counters (user, system, idle, nice), 0...100.
/// Nil when no time passed between them.
func cpuLoad(from old: [UInt32], to new: [UInt32]) -> Double? {
    guard old.count == 4, new.count == 4 else { return nil }
    let delta = zip(new, old).map { Double($0 &- $1) }   // the counters wrap around
    let total = delta.reduce(0, +)
    guard total > 0 else { return nil }
    return (total - delta[2]) / total * 100
}

struct NetBytes: Equatable {
    var down: UInt32
    var up: UInt32
}

/// Bytes per second down and up between two readings, over the network cards (en*) present in both: a VPN's tunnel (utun*)
/// carries bytes that also pass through a card. Nil under a second: too short to tell.
func networkRate(from old: [String: NetBytes], to new: [String: NetBytes], seconds: Double) -> (down: Double, up: Double)? {
    guard seconds >= 1 else { return nil }
    var down = 0.0, up = 0.0
    for (name, now) in new where name.hasPrefix("en") {
        guard let before = old[name] else { continue }
        down += Double(now.down &- before.down)   // the counters wrap around
        up += Double(now.up &- before.up)
    }
    return (down / seconds, up / seconds)
}

/// A rate short enough to fit under an icon: "0K", "850K", "1.2M", "12M".
func shortRate(_ bytesPerSecond: Double) -> String {
    let kilo = bytesPerSecond / 1000
    if kilo < 1000 { return "\(Int(kilo.rounded()))K" }
    let mega = kilo / 1000
    return mega < 10 ? String(format: "%.1fM", mega) : "\(Int(mega.rounded()))M"
}

/// Memory in use the way Activity Monitor counts it: app memory (internal less purgeable), wired and compressed pages.
func memoryUsed(internalPages: UInt64, purgeable: UInt64, wired: UInt64, compressed: UInt64, pageSize: UInt64) -> UInt64 {
    (internalPages - min(purgeable, internalPages) + wired + compressed) * pageSize
}
