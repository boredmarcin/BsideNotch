import AppKit
import IOBluetooth
import IOKit.ps

/// Battery levels of this Mac, every accessory macOS tracks as a power source (Bluetooth / BLE headphones,
/// trackpads, keyboards, mice, controllers...) and, as a fallback, Bluetooth devices only system_profiler knows.
enum BatteryReader {
    /// Mac and accessory power sources: cheap IOKit calls, fine to poll every few seconds.
    @concurrent nonisolated static func powerSources() async -> [DeviceBattery] {
        let gone = disconnectedPaired()
        return validSymbols((macBattery().map { [$0] } ?? []) + accessoryBatteries(accessorySources()).filter { !gone.contains($0.name) })
    }

    /// Paired Bluetooth devices that are not connected: macOS keeps their last power source around
    /// (AirPods in the case, headphones switched to the iPhone), so they would show a stale level.
    nonisolated private static func disconnectedPaired() -> Set<String> {
        let paired = (IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice]) ?? []
        return Set(paired.filter { !$0.isConnected() }.compactMap(\.name))
    }

    /// Bluetooth devices from system_profiler (spawns a process), for those power sources do not list.
    @concurrent nonisolated static func bluetoothProfiler() async -> [DeviceBattery] {
        validSymbols(otherBluetooth())
    }

    /// Symbols missing on this macOS version fall back to a generic battery.
    nonisolated private static func validSymbols(_ list: [DeviceBattery]) -> [DeviceBattery] {
        list.map { b in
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
            let percent = Double(current * 100 / max)
            let onBattery = d[kIOPSPowerSourceStateKey] as? String == kIOPSBatteryPowerValue
            return DeviceBattery(name: "Mac", percent: percent, symbol: "laptopcomputer",
                                 charging: d[kIOPSIsChargingKey] as? Bool == true, low: onBattery && percent <= defaultLowBattery,
                                 external: !onBattery)
        }
        return nil
    }

    private typealias SourcesByType = @convention(c) (Int32) -> Unmanaged<CFTypeRef>?
    private static let sourcesByType = dlsym(dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_LAZY), "IOPSCopyPowerSourcesByType")
        .map { unsafeBitCast($0, to: SourcesByType.self) }

    /// Private IOKit call behind `pmset -g accps`; type 4 (kIOPSSourceAll) includes accessories. Missing = empty list.
    nonisolated private static func accessorySources() -> [[String: Any]] {
        guard let sourcesByType, let info = sourcesByType(4)?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return [] }
        return list.compactMap { IOPSGetPowerSourceDescription(info, $0)?.takeUnretainedValue() as? [String: Any] }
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
