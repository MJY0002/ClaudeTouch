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

    /// false z. B. bei reinem HDMI-Ausgang ohne Helligkeitssteuerung
    static var brightnessAvailable: Bool {
        var b: Float = 0
        guard let getB else { return false }
        return getB(display, &b) == 0
    }

    static var brightness: Float {
        get {
            var b: Float = 0
            guard let getB, getB(display, &b) == 0 else { return 0 }
            return b
        }
        set {
            guard let setB else { return }
            _ = setB(display, min(1, max(0, newValue)))
        }
    }

    private static var outputDevice: AudioDeviceID {
        var dev = AudioDeviceID(0); var sz = UInt32(MemoryLayout<AudioDeviceID>.size)
        var a = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                                           mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        let err = AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &a, 0, nil, &sz, &dev)
        return err == noErr ? dev : 0
    }
    private static var volAddr = AudioObjectPropertyAddress(mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
                                                             mScope: kAudioDevicePropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)
    private static var muteAddr = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyMute,
                                                              mScope: kAudioDevicePropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)

    /// false, wenn das Ausgabegerät keine Lautstärke meldet
    static var volumeAvailable: Bool {
        let dev = outputDevice
        guard dev != 0 else { return false }
        var v = Float32(0); var sz = UInt32(4)
        return AudioObjectGetPropertyData(dev, &volAddr, 0, nil, &sz, &v) == noErr
    }

    static var volume: Float {
        get {
            var v = Float32(0); var sz = UInt32(4)
            guard AudioObjectGetPropertyData(outputDevice, &volAddr, 0, nil, &sz, &v) == noErr else { return 0 }
            return v
        }
        set {
            var v = Float32(min(1, max(0, newValue)))
            guard AudioObjectSetPropertyData(outputDevice, &volAddr, 0, nil, 4, &v) == noErr else { return }
            if v > 0, muted { muted = false }
        }
    }

    static var muted: Bool {
        get {
            var m = UInt32(0); var sz = UInt32(4)
            guard AudioObjectGetPropertyData(outputDevice, &muteAddr, 0, nil, &sz, &m) == noErr else { return false }
            return m != 0
        }
        set {
            var m = UInt32(newValue ? 1 : 0)
            _ = AudioObjectSetPropertyData(outputDevice, &muteAddr, 0, nil, 4, &m)
        }
    }
}
