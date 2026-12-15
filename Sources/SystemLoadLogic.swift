/// Share of processor time spent working between two readings of the tick counters (user, system, idle, nice), 0...100.
/// Nil when no time passed between them.
func cpuLoad(from old: [UInt32], to new: [UInt32]) -> Double? {
    guard old.count == 4, new.count == 4 else { return nil }
    let delta = zip(new, old).map { Double($0 &- $1) }   // the counters wrap around
    let total = delta.reduce(0, +)
    guard total > 0 else { return nil }
    return (total - delta[2]) / total * 100
}

/// Memory in use the way Activity Monitor counts it: app memory (internal less purgeable), wired and compressed pages.
func memoryUsed(internalPages: UInt64, purgeable: UInt64, wired: UInt64, compressed: UInt64, pageSize: UInt64) -> UInt64 {
    (internalPages - min(purgeable, internalPages) + wired + compressed) * pageSize
}
