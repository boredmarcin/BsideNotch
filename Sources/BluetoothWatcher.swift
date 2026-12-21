import CoreBluetooth
import IOBluetooth

/// Bluetooth connect/disconnect events as they happen (the battery list only notices them on its next read).
/// Classic Bluetooth only (AirPods, Magic accessories); BLE-only devices are left to the battery polling.
/// IOBluetooth calls back on a background queue, so the callbacks are nonisolated and hop to the main actor.
final class BluetoothWatcher: NSObject, @unchecked Sendable {
    typealias Handler = @MainActor (_ name: String, _ symbol: String, _ connected: Bool) -> Void
    private let handler: Handler
    private var connectNotification: IOBluetoothUserNotification?
    nonisolated(unsafe) private var started: Date?   // when Bluetooth access was there and watching began

    init(handler: @escaping Handler) {
        self.handler = handler
        super.init()
    }

    /// The first call asks macOS for Bluetooth access.
    func start() {
        guard connectNotification == nil else { return }
        connectNotification = IOBluetoothDevice.register(forConnectNotifications: self, selector: #selector(connected(_:device:)))
        // While the access prompt is open nothing is news; the two seconds below count from the answer.
        Task { @MainActor in
            while CBManager.authorization == .notDetermined { try? await Task.sleep(for: .milliseconds(200)) }
            started = Date()
        }
    }

    @objc nonisolated private func connected(_ note: IOBluetoothUserNotification, device: IOBluetoothDevice) {
        device.register(forDisconnectNotification: self, selector: #selector(disconnected(_:device:)))
        // Devices already connected are reported right after registering; only later ones are news.
        guard let started, Date().timeIntervalSince(started) > 2 else { return }
        report(device, connected: true)
    }

    @objc nonisolated private func disconnected(_ note: IOBluetoothUserNotification, device: IOBluetoothDevice) {
        note.unregister()
        report(device, connected: false)
    }

    nonisolated private func report(_ device: IOBluetoothDevice, connected: Bool) {
        // Nameless or unpaired links (system services reconnecting every few minutes) are not accessories.
        guard let name = device.name, !name.isEmpty, device.isPaired() else { return }
        let audio = device.deviceClassMajor == BluetoothDeviceClassMajor(kBluetoothDeviceClassMajorAudio)
        let symbol = batterySymbol(name: name, kind: audio ? "headphones" : "")
        let handler = handler
        DispatchQueue.main.async { MainActor.assumeIsolated { handler(name, symbol, connected) } }
    }
}
