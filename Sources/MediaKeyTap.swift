import AppKit
import IOKit.hidsystem

/// Active event tap on volume/brightness keys. Needs Accessibility; a swallowed key never reaches the system HUD.
@MainActor final class MediaKeyTap {
    /// Returns true when the key was handled and must be swallowed.
    typealias Handler = (_ key: MediaKey, _ down: Bool, _ fine: Bool) -> Bool
    private let handler: Handler
    private var tap: CFMachPort?

    init(handler: @escaping Handler) { self.handler = handler }

    /// Another app has remapped the keys below the level of event taps, so this tap never sees them.
    static var keysTaken: Bool {
        let client = IOHIDEventSystemClientCreateSimpleClient(kCFAllocatorDefault)
        let services = IOHIDEventSystemClientCopyServices(client) as? [IOHIDServiceClient] ?? []
        return services.contains {
            remapsMediaKeys(IOHIDServiceClientCopyProperty($0, "UserKeyMapping" as CFString) as? [[String: UInt64]] ?? [])
        }
    }

    func start() -> Bool {
        if tap != nil { return true }
        let mask = CGEventMask(1 << 14) // NX_SYSDEFINED
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap, eventsOfInterest: mask,
            callback: { _, type, event, info in
                let me = Unmanaged<MediaKeyTap>.fromOpaque(info!).takeUnretainedValue()
                let swallow = MainActor.assumeIsolated { me.shouldSwallow(type, event) }
                return swallow ? nil : Unmanaged.passUnretained(event)
            },
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else { return false }
        CFRunLoopAddSource(CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(nil, tap, 0), .commonModes)
        self.tap = tap
        return true
    }

    private func shouldSwallow(_ type: CGEventType, _ event: CGEvent) -> Bool {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return false
        }
        guard type.rawValue == 14, let ns = NSEvent(cgEvent: event), ns.subtype.rawValue == 8,
              let (key, down) = mediaKey(data1: ns.data1) else { return false }
        return handler(key, down, ns.modifierFlags.contains([.shift, .option]))
    }
}
