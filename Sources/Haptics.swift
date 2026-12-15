import AppKit

/// Light taps on a Force Touch trackpad (felt only while a finger rests on it; mice feel nothing).
enum Haptics {
    /// Strip opens, a file lands: a single firm tap.
    static func bump() { perform(.generic) }
    /// Pointer moves onto another icon or a file is dragged over a strip.
    static func tick() { perform(.alignment) }
    /// Scroll moves to another card.
    static func step() { perform(.levelChange) }

    /// An agent changed state: asks = two taps, finished = one, failed = three. Felt only if a finger is on the trackpad then.
    static func agent(_ status: AgentStatus) {
        guard Prefs.bool(Prefs.agentHaptics) else { return }
        let taps = switch status { case .waiting: 2; case .done: 1; case .failed: 3; case .renewed: 0 }
        for n in 0..<taps {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.14 * Double(n)) { perform(.generic) }
        }
    }

    private static func perform(_ pattern: NSHapticFeedbackManager.FeedbackPattern) {
        guard Prefs.bool(Prefs.haptics) else { return }
        NSHapticFeedbackManager.defaultPerformer.perform(pattern, performanceTime: .now)
    }
}
