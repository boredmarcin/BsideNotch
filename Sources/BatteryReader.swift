import AppKit
import IOKit
import IOKit.ps

/// Battery levels of this Mac, Apple Bluetooth accessories (IOKit) and other connected Bluetooth devices.
enum BatteryReader {
    @concurrent nonisolated static func read() async -> [DeviceBattery] {
        var list = macBattery().map { [$0] } ?? []
        list += appleAccessories()
        list += otherBluetooth().filter { other in !list.contains { $0.name == other.name } }
        // Symbols missing on this macOS version fall back to a generic battery.
        return list.map { b in
            var b = b
            if NSImage(systemSymbolName: b.symbol, accessibilityDescription: nil) == nil { b.symbol = "battery.75percent" }
            return b
        }
    }

    nonisolated private static func macBattery() -> DeviceBattery? {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return nil }
        for source in sources {
            guard let d = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
                  d[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
                  let current = d[kIOPSCurrentCapacityKey] as? Int, let max = d[kIOPSMaxCapacityKey] as? Int, max > 0
            else { continue }
            return DeviceBattery(name: "Mac", percent: Double(current * 100 / max), symbol: "laptopcomputer")
        }
        return nil
    }

    nonisolated private static func appleAccessories() -> [DeviceBattery] {
        var iterator = io_iterator_t()
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("AppleDeviceManagementHIDEventService"), &iterator) == KERN_SUCCESS
        else { return [] }
        defer { IOObjectRelease(iterator) }
        var list: [DeviceBattery] = []
        while case let service = IOIteratorNext(iterator), service != 0 {
            defer { IOObjectRelease(service) }
            func property(_ key: String) -> Any? { IORegistryEntryCreateCFProperty(service, key as CFString, nil, 0)?.takeRetainedValue() }
            guard let percent = property("BatteryPercent") as? Int, let name = property("Product") as? String else { continue }
            list.append(DeviceBattery(name: name, percent: Double(percent), symbol: batterySymbol(name: name, kind: "")))
        }
        return list
    }

    nonisolated private static func otherBluetooth() -> [DeviceBattery] {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/system_profiler")
        process.arguments = ["SPBluetoothDataType", "-json"]
        let output = Pipe()
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return [] }
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return bluetoothBatteries(json: data)
    }
}
