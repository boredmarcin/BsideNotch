import AppKit

/// Takes the "System & App Protection Override" icon off the menu bar. macOS never moves that icon out with the
/// others, so this uses the menu bar's assessment mode from the private MenuBarClientCore framework (macOS 27):
/// while an assertion is held, the bar shows only the listed system items and the listed apps' icons.
/// Every running app is listed except the icon's owner. The system releases the assertion when the app quits.
@MainActor final class MenuBarRestriction: NSObject {
    static let shared = MenuBarRestriction()

    private static let hiddenOwners = ["com.apple.accessibility.AXVisualSupportAgent"]
    private static let configuration: NSObject.Type? = {
        dlopen("/System/Library/PrivateFrameworks/MenuBarClientCore.framework/Versions/A/MenuBarClientCore", RTLD_NOW)
        return NSClassFromString("MBAssessmentModeConfiguration") as? NSObject.Type
    }()
    private static let assertionClass = NSClassFromString("MBAssessmentModeAssertion") as? NSObject.Type
    private static let makeConfiguration = NSSelectorFromString("initWithAllowedSystemItems:allowedBundleIdentifiers:")
    private static let activate = NSSelectorFromString("activateWithConfiguration:completionHandler:")
    private static let invalidate = NSSelectorFromString("invalidate")

    /// macOS keeps listed apps in the bar only when they run from /Applications; from anywhere else
    /// BsideNotch would hide its own icons, so the feature stays off there.
    static var inApplications: Bool { Bundle.main.bundlePath.hasPrefix("/Applications/") }

    /// The private classes exist and answer the calls made here.
    static var supported: Bool {
        guard let configuration, let assertionClass else { return false }
        return configuration.instancesRespond(to: makeConfiguration) && assertionClass.instancesRespond(to: activate)
            && assertionClass.instancesRespond(to: invalidate)
    }

    private var assertion: NSObject?
    private var observing = false

    func apply() {
        guard Prefs.bool(Prefs.hideOverrideIcon), Self.supported, Self.inApplications, !Demo.on else { return release() }
        if !observing {
            // An app started later is not on the list yet and would lose its icon.
            NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(appLaunched), name: NSWorkspace.didLaunchApplicationNotification, object: nil)
            observing = true
        }
        hold()
    }

    @objc private func appLaunched() { if Prefs.bool(Prefs.hideOverrideIcon) { hold() } }

    /// Holds a new assertion for the apps running now; the one before it is let go once the new one is active.
    private func hold() {
        guard let configuration = Self.configuration, let assertionClass = Self.assertionClass else { return }
        let apps = NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier).filter { !Self.hiddenOwners.contains($0) }
        // System items are numbered (0 battery, 2 clock, 6 Wi-Fi, 8 Control Center...); all of them stay.
        let items = (0..<32).map { NSNumber(value: $0) }
        guard let config = configuration.perform(NSSelectorFromString("alloc"))?.takeUnretainedValue()
            .perform(Self.makeConfiguration, with: items, with: apps)?.takeRetainedValue() else { return }
        let next = assertionClass.init()
        let previous = assertion
        assertion = next
        let done: @convention(block) (NSError?) -> Void = { error in
            DispatchQueue.main.async {
                log.info("menu bar restriction: \(apps.count) apps listed, error \(error?.localizedDescription ?? "none", privacy: .public)")
                _ = previous?.perform(Self.invalidate)
            }
        }
        _ = next.perform(Self.activate, with: config, with: unsafeBitCast(done, to: AnyObject.self))
    }

    private func release() {
        _ = assertion?.perform(Self.invalidate)
        assertion = nil
    }
}
