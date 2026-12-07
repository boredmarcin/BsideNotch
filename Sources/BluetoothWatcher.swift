import IOBluetooth

/// Bluetooth connect/disconnect events as they happen (the battery list only notices them on its next read).
/// Classic Bluetooth only (AirPods, Magic accessories); BLE-only devices are left to the battery polling.
@MainActor final class BluetoothWatcher: NSObject {
    typealias Handler = (_ name: String, _ symbol: String, _ connected: Bool) -> Void
    private let handler: Handler
    private var connectNotification: IOBluetoothUserNotification?
    private var started = Date.distantFuture

    init(handler: @escaping Handler) {
        self.handler = handler
        super.init()
    }

    func start() {
        started = Date()
        connectNotification = IOBluetoothDevice.register(forConnectNotifications: self, selector: #selector(connected(_:device:)))
    }

    @objc private func connected(_ note: IOBluetoothUserNotification, device: IOBluetoothDevice) {
        device.register(forDisconnectNotification: self, selector: #selector(disconnected(_:device:)))
        // Devices already connected are reported right after registering; only later ones are news.
        guard Date().timeIntervalSince(started) > 2 else { return }
        handler(device.name ?? "Bluetooth device", symbol(device), true)
    }

    @objc private func disconnected(_ note: IOBluetoothUserNotification, device: IOBluetoothDevice) {
        note.unregister()
        handler(device.name ?? "Bluetooth device", symbol(device), false)
    }

    private func symbol(_ device: IOBluetoothDevice) -> String {
        let audio = device.deviceClassMajor == BluetoothDeviceClassMajor(kBluetoothDeviceClassMajorAudio)
        return batterySymbol(name: device.name ?? "", kind: audio ? "headphones" : "")
    }
}
