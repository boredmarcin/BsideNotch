import AppKit
import AudioToolbox
import CoreMediaIO
import IOKit.pwr_mgt
import CoreGraphics
import Foundation

/// Default output device volume and mute via CoreAudio. nil = device has no software volume (e.g. HDMI).
enum Volume {
    private static func device() -> AudioObjectID? {
        var id = AudioObjectID()
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                                              mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        let status = AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &id)
        return status == noErr ? id : nil
    }

    private static func address(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioDevicePropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)
    }

    private static func read<T: BitwiseCopyable>(_ selector: AudioObjectPropertySelector, _ initial: T) -> T? {
        guard let dev = device() else { return nil }
        var addr = address(selector), value = initial, size = UInt32(MemoryLayout<T>.size)
        guard AudioObjectHasProperty(dev, &addr), AudioObjectGetPropertyData(dev, &addr, 0, nil, &size, &value) == noErr else { return nil }
        return value
    }

    private static func write<T: BitwiseCopyable>(_ selector: AudioObjectPropertySelector, _ value: T) {
        guard let dev = device() else { return }
        var addr = address(selector), value = value
        AudioObjectSetPropertyData(dev, &addr, 0, nil, UInt32(MemoryLayout<T>.size), &value)
    }

    static var level: Float? { read(kAudioHardwareServiceDeviceProperty_VirtualMainVolume, Float32(0)) }
    static func setLevel(_ v: Float) { write(kAudioHardwareServiceDeviceProperty_VirtualMainVolume, Float32(v)) }
    static var muted: Bool { (read(kAudioDevicePropertyMute, UInt32(0)) ?? 0) != 0 }
    static func setMuted(_ m: Bool) { write(kAudioDevicePropertyMute, UInt32(m ? 1 : 0)) }
}

/// Mute of the default input device via CoreAudio; inputs without a mute switch stay as they are.
enum Microphone {
    private static func device() -> AudioObjectID? {
        var id = AudioObjectID(), size = UInt32(MemoryLayout<AudioObjectID>.size)
        var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultInputDevice,
                                              mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        return AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &id) == noErr ? id : nil
    }

    private static var mute: AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyMute, mScope: kAudioDevicePropertyScopeInput, mElement: kAudioObjectPropertyElementMain)
    }

    static var muted: Bool {
        guard let dev = device() else { return false }
        var addr = mute, value: UInt32 = 0, size = UInt32(MemoryLayout<UInt32>.size)
        return AudioObjectGetPropertyData(dev, &addr, 0, nil, &size, &value) == noErr && value != 0
    }

    static func setMuted(_ muted: Bool) {
        guard let dev = device() else { return }
        var addr = mute, value: UInt32 = muted ? 1 : 0
        AudioObjectSetPropertyData(dev, &addr, 0, nil, UInt32(MemoryLayout<UInt32>.size), &value)
    }
}

/// Built-in display brightness through the private DisplayServices framework. nil = no built-in display or API missing.
enum Brightness {
    private typealias GetFn = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    private typealias SetFn = @convention(c) (CGDirectDisplayID, Float) -> Int32
    nonisolated(unsafe) private static let lib = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_LAZY)
    private static let getFn = lib.flatMap { dlsym($0, "DisplayServicesGetBrightness") }.map { unsafeBitCast($0, to: GetFn.self) }
    private static let setFn = lib.flatMap { dlsym($0, "DisplayServicesSetBrightness") }.map { unsafeBitCast($0, to: SetFn.self) }

    private static var builtIn: CGDirectDisplayID? {
        var ids = [CGDirectDisplayID](repeating: 0, count: 16), count: UInt32 = 0
        CGGetActiveDisplayList(16, &ids, &count)
        return ids.prefix(Int(count)).first { CGDisplayIsBuiltin($0) != 0 }
    }

    static var level: Float? {
        var v: Float = 0
        guard let getFn, let id = builtIn, getFn(id, &v) == 0 else { return nil }
        return v
    }
    static func setLevel(_ v: Float) {
        guard let setFn, let id = builtIn else { return }
        _ = setFn(id, v)
    }
}

/// Sends a media playback key (as the keyboard would), so the current player - Spotify, Music, a browser - reacts.
enum Playback {
    static func press(_ key: PlaybackKey) {
        for down in [true, false] {
            let flags = NSEvent.ModifierFlags(rawValue: down ? 0xa00 : 0xb00)
            let data1 = Int((key.rawValue << 16) | ((down ? 0xa : 0xb) << 8))
            NSEvent.otherEvent(with: .systemDefined, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0,
                               context: nil, subtype: 8, data1: data1, data2: -1)?.cgEvent?.post(tap: .cghidEventTap)
        }
    }
}

/// Audio output devices and switching the default one (like the Sound menu). Virtual and aggregate devices are left out.
enum AudioOutputs {
    struct Device: Equatable { let id: AudioObjectID; let name: String; let symbol: String }

    private static func address(_ selector: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    static var current: AudioObjectID? {
        if Demo.on { return Demo.outputs[0].id }
        var id = AudioObjectID(), size = UInt32(MemoryLayout<AudioObjectID>.size)
        var addr = address(kAudioHardwarePropertyDefaultOutputDevice)
        return AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &id) == noErr ? id : nil
    }

    static func select(_ id: AudioObjectID) {
        guard !Demo.on else { return }
        var addr = address(kAudioHardwarePropertyDefaultOutputDevice), id = id
        AudioObjectSetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, UInt32(MemoryLayout<AudioObjectID>.size), &id)
    }

    /// Calls `handler` on the main queue with the name of the Bluetooth device that just became the default output:
    /// headphones put on while already linked to the Mac (macOS shows its "Connected" banner then, with no new Bluetooth link).
    static func watchBluetooth(_ handler: @escaping @MainActor (String) -> Void) {
        var addr = address(kAudioHardwarePropertyDefaultOutputDevice)
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &addr, .main) { _, _ in
            MainActor.assumeIsolated {
                guard let id = current else { return }
                var transport = address(kAudioDevicePropertyTransportType), kind: UInt32 = 0, size = UInt32(MemoryLayout<UInt32>.size)
                AudioObjectGetPropertyData(id, &transport, 0, nil, &size, &kind)
                guard kind == kAudioDeviceTransportTypeBluetooth || kind == kAudioDeviceTransportTypeBluetoothLE,
                      let name = list().first(where: { $0.id == id })?.name else { return }
                handler(name)
            }
        }
    }

    static func list() -> [Device] {
        if Demo.on { return Demo.outputs }
        var addr = address(kAudioHardwarePropertyDevices), size: UInt32 = 0
        let system = AudioObjectID(kAudioObjectSystemObject)
        guard AudioObjectGetPropertyDataSize(system, &addr, 0, nil, &size) == noErr else { return [] }
        var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &addr, 0, nil, &size, &ids) == noErr else { return [] }
        return ids.compactMap { id in
            var streams = address(kAudioDevicePropertyStreams, kAudioDevicePropertyScopeOutput), streamSize: UInt32 = 0
            guard AudioObjectGetPropertyDataSize(id, &streams, 0, nil, &streamSize) == noErr, streamSize > 0 else { return nil }
            var transport = address(kAudioDevicePropertyTransportType), kindValue: UInt32 = 0, kindSize = UInt32(MemoryLayout<UInt32>.size)
            AudioObjectGetPropertyData(id, &transport, 0, nil, &kindSize, &kindValue)
            if kindValue == kAudioDeviceTransportTypeVirtual || kindValue == kAudioDeviceTransportTypeAggregate { return nil }
            var nameAddr = address(kAudioObjectPropertyName), name: Unmanaged<CFString>?, nameSize = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
            guard AudioObjectGetPropertyData(id, &nameAddr, 0, nil, &nameSize, &name) == noErr, let cf = name?.takeRetainedValue() else { return nil }
            let kind = switch kindValue {
            case kAudioDeviceTransportTypeBuiltIn: "builtin"
            case kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE: "bluetooth"
            case kAudioDeviceTransportTypeDisplayPort, kAudioDeviceTransportTypeHDMI: "display"
            case kAudioDeviceTransportTypeAirPlay: "airplay"
            default: "other"
            }
            return Device(id: id, name: cf as String, symbol: outputSymbol(name: cf as String, kind: kind))
        }
    }
}

/// Keeps the Mac and its display from idle sleep while on - e.g. during long agent runs.
enum KeepAwake {
    nonisolated(unsafe) private static var assertion: IOPMAssertionID = 0

    static var on: Bool { assertion != 0 }

    static func set(_ on: Bool) {
        if on, assertion == 0 {
            var id: IOPMAssertionID = 0
            if IOPMAssertionCreateWithName(kIOPMAssertPreventUserIdleDisplaySleep as CFString, IOPMAssertionLevel(kIOPMAssertionLevelOn),
                                           "BsideNotch Keep Awake" as CFString, &id) == kIOReturnSuccess { assertion = id }
        } else if !on, assertion != 0 {
            IOPMAssertionRelease(assertion)
            assertion = 0
        }
    }
}

/// Whether any app is using a microphone or a camera right now (the same signal as the menu bar's privacy dots).
enum Sensors {
    static var micInUse: Bool {
        audioDevices().contains { id in
            var streams = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyStreams, mScope: kAudioDevicePropertyScopeInput, mElement: kAudioObjectPropertyElementMain)
            var size: UInt32 = 0
            guard AudioObjectGetPropertyDataSize(id, &streams, 0, nil, &size) == noErr, size > 0 else { return false }
            var running = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyDeviceIsRunningSomewhere, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
            var value: UInt32 = 0, valueSize = UInt32(MemoryLayout<UInt32>.size)
            return AudioObjectGetPropertyData(id, &running, 0, nil, &valueSize, &value) == noErr && value != 0
        }
    }

    static var cameraInUse: Bool {
        var devices = CMIOObjectPropertyAddress(mSelector: CMIOObjectPropertySelector(kCMIOHardwarePropertyDevices),
                                                mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal), mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain))
        let system = CMIOObjectID(kCMIOObjectSystemObject)
        var size: UInt32 = 0
        guard CMIOObjectGetPropertyDataSize(system, &devices, 0, nil, &size) == 0, size > 0 else { return false }
        var ids = [CMIOObjectID](repeating: 0, count: Int(size) / MemoryLayout<CMIOObjectID>.size), used: UInt32 = 0
        guard CMIOObjectGetPropertyData(system, &devices, 0, nil, size, &used, &ids) == 0 else { return false }
        return ids.contains { id in
            var running = CMIOObjectPropertyAddress(mSelector: CMIOObjectPropertySelector(kCMIODevicePropertyDeviceIsRunningSomewhere),
                                                    mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal), mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain))
            var value: UInt32 = 0, got: UInt32 = 0
            return CMIOObjectGetPropertyData(id, &running, 0, nil, UInt32(MemoryLayout<UInt32>.size), &got, &value) == 0 && value != 0
        }
    }

    private static func audioDevices() -> [AudioObjectID] {
        var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDevices, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        let system = AudioObjectID(kAudioObjectSystemObject)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &addr, 0, nil, &size) == noErr else { return [] }
        var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        return AudioObjectGetPropertyData(system, &addr, 0, nil, &size, &ids) == noErr ? ids : []
    }
}
