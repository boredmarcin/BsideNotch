import AppKit

/// Takes icons off the menu bar on every display: the "System & App Protection Override" icon (macOS never moves it
/// out with the others) and the icons folded by MenuBarHider. Uses the menu bar's assessment mode from the private
/// MenuBarClientCore framework (macOS 27): while an assertion is held, the bar shows only the listed system items and
/// the listed apps' icons. Every running app is listed except the hidden ones. The system releases the assertion
/// when the app quits.
@MainActor final class MenuBarRestriction: NSObject {
    static let shared = MenuBarRestriction()

    private static let overrideOwner = "com.apple.accessibility.AXVisualSupportAgent"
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

    /// Folding can use this: the private classes answer and the app runs from /Applications.
    static var usable: Bool { supported && inApplications && !Demo.on }

    /// The private classes exist and answer the calls made here.
    static var supported: Bool {
        guard let configuration, let assertionClass else { return false }
        return configuration.instancesRespond(to: makeConfiguration) && assertionClass.instancesRespond(to: activate)
            && assertionClass.instancesRespond(to: invalidate)
    }

    private var assertion: NSObject?
    private var listed: Set<String> = []
    private var observation: NSKeyValueObservation?
    private var folded: (apps: Set<String>, items: Set<Int>) = ([], [])

    /// Apps and numbered system items to take off the bar while MenuBarHider is folded; empty sets bring them back.
    func fold(apps: Set<String>, items: Set<Int>) {
        folded = (apps, items)
        apply()
    }

    func foldMore(apps: Set<String>, items: Set<Int>) {
        fold(apps: folded.apps.union(apps), items: folded.items.union(items))
    }

    private var hiddenOwners: Set<String> {
        folded.apps.union(Prefs.bool(Prefs.hideOverrideIcon) ? [Self.overrideOwner] : [])
    }

    func apply() {
        guard !hiddenOwners.isEmpty || !folded.items.isEmpty, Self.usable else { return release() }
        if observation == nil {
            // An app started later is not on the list yet and would lose its icon. didLaunchApplicationNotification
            // skips menu bar-only apps, so this watches the running list itself.
            observation = NSWorkspace.shared.observe(\.runningApplications) { _, _ in
                DispatchQueue.main.async { MenuBarRestriction.shared.appsChanged() }
            }
        }
        hold()
    }

    private func appsChanged() {
        guard assertion != nil else { return }
        let running = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
        guard !running.isSubset(of: listed) else { return }
        hold()
        MenuBarHider.shared.appStarted()
    }

    /// Holds a new assertion for the apps running now; the one before it is let go once the new one is active.
    private func hold() {
        guard let configuration = Self.configuration, let assertionClass = Self.assertionClass else { return }
        let hidden = hiddenOwners
        let apps = NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier).filter { !hidden.contains($0) }
        listed = Set(apps).union(hidden)
        // System items are numbered (0 battery, 2 clock, 6 Wi-Fi, 8 Control Center...).
        let items = (0..<32).filter { !folded.items.contains($0) }.map { NSNumber(value: $0) }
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
