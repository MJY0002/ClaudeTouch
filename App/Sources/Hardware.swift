// Helligkeit, Lautstärke und Stumm direkt steuern, ohne Berechtigungen:
// Helligkeit über DisplayServices (privat, per dlsym), Ton über CoreAudio.

import AppKit
import CoreAudio
import AudioToolbox

enum Hardware {
    private typealias GetB = @convention(c) (UInt32, UnsafeMutablePointer<Float>) -> Int32
    private typealias SetB = @convention(c) (UInt32, Float) -> Int32
    private static let ds = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_NOW)
    private static let getB: GetB? = ds.flatMap { dlsym($0, "DisplayServicesGetBrightness") }.map { unsafeBitCast($0, to: GetB.self) }
    private static let setB: SetB? = ds.flatMap { dlsym($0, "DisplayServicesSetBrightness") }.map { unsafeBitCast($0, to: SetB.self) }

    /// Eingebautes Display (sonst Hauptdisplay)
    private static var display: CGDirectDisplayID {
        var ids = [CGDirectDisplayID](repeating: 0, count: 8); var n: UInt32 = 0
        CGGetActiveDisplayList(8, &ids, &n)
        return ids.prefix(Int(n)).first { CGDisplayIsBuiltin($0) != 0 } ?? CGMainDisplayID()
    }

    static var brightness: Float {
        get { var b: Float = 0; _ = getB?(display, &b); return b }
        set { _ = setB?(display, min(1, max(0, newValue))) }
    }

    private static var outputDevice: AudioDeviceID {
        var dev = AudioDeviceID(0); var sz = UInt32(MemoryLayout<AudioDeviceID>.size)
        var a = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                                           mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &a, 0, nil, &sz, &dev)
        return dev
    }
    private static var volAddr = AudioObjectPropertyAddress(mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
                                                             mScope: kAudioDevicePropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)
    private static var muteAddr = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyMute,
                                                              mScope: kAudioDevicePropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)

    static var volume: Float {
        get { var v = Float32(0); var sz = UInt32(4); AudioObjectGetPropertyData(outputDevice, &volAddr, 0, nil, &sz, &v); return v }
        set {
            var v = Float32(min(1, max(0, newValue)))
            AudioObjectSetPropertyData(outputDevice, &volAddr, 0, nil, 4, &v)
            if v > 0, muted { muted = false }
        }
    }

    static var muted: Bool {
        get { var m = UInt32(0); var sz = UInt32(4); AudioObjectGetPropertyData(outputDevice, &muteAddr, 0, nil, &sz, &m); return m != 0 }
        set { var m = UInt32(newValue ? 1 : 0); AudioObjectSetPropertyData(outputDevice, &muteAddr, 0, nil, 4, &m) }
    }
}
