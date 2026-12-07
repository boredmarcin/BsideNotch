import AppKit
import AudioToolbox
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
