import Foundation

/// Warning level for devices that do not report their own (`Low Warn Level`).
let defaultLowBattery: Double = 10

/// Two names of one device: equal, or one is the other plus an owner suffix ("AirPods Max" / "AirPods Max (Marcin)").
func sameDevice(_ a: String, _ b: String) -> Bool {
    a == b || a.hasPrefix(b + " (") || b.hasPrefix(a + " (")
}

struct DeviceBattery: Equatable {
    var name: String
    var percent: Double
    var symbol: String
    var charging = false
    var low = false   // at or below the device's own warning level and not charging
    var connection: String? = nil   // changes on every reconnect (power source id); nil = unknown, the name is used
    var warnAt: Double? = nil       // the device's own warning level, when it reports one
    var external = false            // runs on external power (the Mac on its adapter): never low
}

/// Low = not charging, not on external power and at or below the warning level.
func isLow(_ b: DeviceBattery, fallback: Double, useDeviceLevel: Bool) -> Bool {
    !b.charging && !b.external && b.percent <= (useDeviceLevel ? b.warnAt ?? fallback : fallback)
}

/// Accessory power sources (what `pmset -g accps` lists). Earbuds report Left/Right/Case under one
/// Group Identifier; they become one entry with the lower earbud level (the case is skipped).
func accessoryBatteries(_ sources: [[String: Any]]) -> [DeviceBattery] {
    var order: [String] = []
    var groups: [String: [[String: Any]]] = [:]
    for d in sources where d["Type"] as? String == "Accessory Source" && d["Is Present"] as? Bool != false {
        guard let name = d["Name"] as? String else { continue }
        let key = d["Group Identifier"] as? String ?? name
        if groups[key] == nil { order.append(key) }
        groups[key, default: []].append(d)
    }
    return order.compactMap { key in
        let parts = groups[key]!
        let buds = parts.filter { $0["Part Identifier"] as? String != "Case" }
        let levels = (buds.isEmpty ? parts : buds).compactMap { d -> Double? in
            guard let cur = (d["Current Capacity"] as? NSNumber)?.doubleValue,
                  let max = (d["Max Capacity"] as? NSNumber)?.doubleValue, max > 0, cur > 0 else { return nil }   // 0 while (re)connecting
            return cur * 100 / max
        }
        guard let lowest = levels.min(), let name = parts[0]["Name"] as? String else { return nil }
        let charging = parts.contains { $0["Is Charging"] as? Bool == true }
        let ownLevel = (parts[0]["Low Warn Level"] as? NSNumber)?.doubleValue
        let warnAt = ownLevel ?? defaultLowBattery
        return DeviceBattery(name: name, percent: lowest,
                             symbol: batterySymbol(name: name, kind: parts[0]["Accessory Category"] as? String ?? ""),
                             charging: charging, low: !charging && lowest <= warnAt,
                             connection: parts.compactMap { ($0["Power Source ID"] as? NSNumber)?.stringValue }.min(),
                             warnAt: ownLevel)
    }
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
            .filter { $0 > 0 }
        guard let lowest = levels.min() else { return nil }
        return DeviceBattery(name: entry.key, percent: lowest,
                             symbol: batterySymbol(name: entry.key, kind: info["device_minorType"] as? String ?? ""),
                             low: lowest <= defaultLowBattery)
    }
}

func batterySymbol(name: String, kind: String) -> String {
    let text = "\(name) \(kind)".lowercased()
    // Name words come before the category, so "Ulanzi Dial" (category Mouse) gets a dial.
    let map: [(String, String)] = [
        ("airpods max", "airpods.max"), ("airpods pro", "airpods.pro"), ("airpods", "airpods"), ("beats", "beats.headphones"),
        ("trackpad", "rectangle.and.hand.point.up.left.fill"), ("dial", "dial.medium.fill"),
        ("pencil", "applepencil"), ("watch", "applewatch"), ("controller", "gamecontroller.fill"), ("gamepad", "gamecontroller.fill"),
        ("keyboard", "keyboard.fill"), ("mouse", "magicmouse.fill"),
        ("headphone", "headphones"), ("headset", "headphones"), ("speaker", "hifispeaker.fill"),
    ]
    return map.first { text.contains($0.0) }?.1 ?? "battery.75percent"
}
