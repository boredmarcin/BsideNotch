import AppKit
import SwiftUI

@main
struct BsideNotchApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate
    var body: some Scene { Settings { EmptyView() } }
}

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate {
    private var edges: [EdgeController] = []
    private var monitors: [Any] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        edges = [EdgeController(edge: .left), EdgeController(edge: .right)]

        // Global monitor sees moves over other apps, local one over our own panels.
        monitors += [
            NSEvent.addGlobalMonitorForEvents(matching: .mouseMoved) { [weak self] _ in
                MainActor.assumeIsolated { self?.trackMouse() }
            } as Any,
            NSEvent.addLocalMonitorForEvents(matching: .mouseMoved) { [weak self] event in
                MainActor.assumeIsolated { self?.trackMouse() }
                return event
            } as Any,
        ]
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.edges.forEach { $0.reposition() } }
        }
    }

    private func trackMouse() {
        let point = NSEvent.mouseLocation
        edges.forEach { $0.mouseMoved(to: point) }
    }
}
