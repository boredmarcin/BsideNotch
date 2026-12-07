import Foundation

struct DeviceBattery: Equatable {
    var name: String
    var percent: Double
    var symbol: String
}

/// Connected Bluetooth devices with a battery level from `system_profiler SPBluetoothDataType -json`.
/// Earbuds report left/right separately; the lower one is shown.
func bluetoothBatteries(json: Data) -> [DeviceBattery] {
    guard let root = try? JSONSerialization.jsonObject(with: json) as? [String: Any],
          let sections = root["SPBluetoothDataType"] as? [[String: Any]] else { return [] }
    let devices = sections.flatMap { ($0["device_connected"] as? [[String: Any]]) ?? [] }.flatMap { $0 }
    return devices.compactMap { entry in
        guard let info = entry.value as? [String: Any] else { return nil }
        let levels = ["device_batteryLevelMain", "device_batteryLevelLeft", "device_batteryLevelRight"]
            .compactMap { (info[$0] as? String).flatMap { Double($0.replacingOccurrences(of: "%", with: "")) } }
        guard let lowest = levels.min() else { return nil }
        return DeviceBattery(name: entry.key, percent: lowest,
                             symbol: batterySymbol(name: entry.key, kind: info["device_minorType"] as? String ?? ""))
    }
}

func batterySymbol(name: String, kind: String) -> String {
    let text = "\(name) \(kind)".lowercased()
    let map: [(String, String)] = [
        ("trackpad", "rectangle.and.hand.point.up.left.fill"), ("mouse", "magicmouse.fill"),
        ("keyboard", "keyboard.fill"), ("airpods max", "airpods.max"), ("airpods", "airpods"),
        ("headphone", "headphones"), ("headset", "headphones"), ("speaker", "hifispeaker.fill"),
    ]
    return map.first { text.contains($0.0) }?.1 ?? "battery.75percent"
}
