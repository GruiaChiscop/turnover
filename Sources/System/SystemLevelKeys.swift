// SPDX-License-Identifier: GPL-3.0-or-later
// The Mac's volume and brightness keys (F1, F2, F11 and F12 unless they are standard function keys): the new level is
// said. VoiceOver says it through its own bezel services, so where TurnOver read alone nobody did (15 Dec 2026).
//
// Only a key press is announced, never a level that changes by itself (automatic brightness, an app, a slider, which is
// read as a slider). The keys always go on to macOS untouched.
import AppKit
import CoreAudio
import AudioToolbox

public enum SystemLevelKeys {
    nonisolated public enum Level: Sendable { case volume, brightness }

    /// NSEvent.EventType.systemDefined, which CGEventType has no name for.
    nonisolated public static let eventType: UInt32 = 14
    /// Long enough for macOS to act on the key, and for a held key's repeats to become one announcement.
    nonisolated private static let settle: TimeInterval = 0.25
    /// Core Audio and the display can be slow to answer, so they are asked here and never on main.
    nonisolated private static let queue = DispatchQueue(label: "turnover.system-levels", qos: .userInitiated)

    private static var latest: [Level: Int] = [:]
    /// Tests give levels of their own.
    nonisolated package static let read = Locked<@Sendable (Level) -> Int?>({ $0 == .volume ? outputVolume() : DisplayBrightness.percent() })

    // MARK: - Which key

    /// A media key going down, from a system-defined event's subtype and data1 (IOKit's ev_keymap.h: the key in the high
    /// 16 bits, 0xA in bits 8 to 15 for down, with bit 0 set for a repeat).
    nonisolated package static func level(subtype: Int, data1: Int, flags: CGEventFlags) -> Level? {
        guard subtype == 8, (data1 >> 8) & 0xFF == 0xA else { return nil }
        switch (data1 >> 16) & 0xFFFF {
        case 0, 1: return changesLevel(flags) ? .volume : nil       // NX_KEYTYPE_SOUND_UP, SOUND_DOWN
        case 2, 3: return changesLevel(flags) ? .brightness : nil   // NX_KEYTYPE_BRIGHTNESS_UP, BRIGHTNESS_DOWN
        default: return nil
        }
    }

    /// The same keys where a keyboard sends them as ordinary key codes.
    nonisolated package static func level(keyCode: Int64, flags: CGEventFlags) -> Level? {
        switch keyCode {
        case 72, 73: return changesLevel(flags) ? .volume : nil
        case 144, 145: return changesLevel(flags) ? .brightness : nil
        default: return nil
        }
    }

    /// Option alone opens the Sound or Displays settings; Option with Shift is a quarter step.
    nonisolated private static func changesLevel(_ flags: CGEventFlags) -> Bool {
        !flags.contains(.maskAlternate) || flags.contains(.maskShift)
    }

    // MARK: - From the keyboard thread

    /// A system-defined event: sent to main as data, since AppKit's event is needed to read it and a CGEvent can't cross.
    nonisolated public static func systemEvent(_ event: CGEvent) {
        guard let data = event.data as Data? else { return }
        onMain { if let level = level(of: data) { pressed(level) } }
    }

    nonisolated public static func keyDown(_ event: CGEvent) {
        guard let level = level(keyCode: event.getIntegerValueField(.keyboardEventKeycode), flags: event.flags) else { return }
        onMain { pressed(level) }
    }

    package static func level(of data: Data) -> Level? {
        guard let copy = CGEvent(withDataAllocator: nil, data: data as CFData), copy.type.rawValue == eventType,
              let event = NSEvent(cgEvent: copy) else { return nil }
        return level(subtype: Int(event.subtype.rawValue), data1: event.data1, flags: copy.flags)
    }

    // MARK: - Saying it

    package static func pressed(_ level: Level) {
        guard announces else { return }
        let request = (latest[level] ?? 0) + 1
        latest[level] = request
        queue.asyncAfter(deadline: .now() + settle) {
            let percent = read.value(level)
            onMain {
                // A newer press says its own level, and the reader may have changed meanwhile.
                guard latest[level] == request, announces else { return }
                guard let percent else { Log.io("\(level) key: no level to read"); return }
                Speech.speakMessage(words(level, percent))
            }
        }
    }

    /// Tests stand in for the app having taken the reading.
    package static var turnOverReads: () -> Bool = { Core.turnOverReads }

    /// VoiceOver says these keys itself wherever its voice is heard.
    private static var announces: Bool {
        // No speech through VoiceOver's voice on this base yet: Speech.usesVoiceOverVoice once upstream's #535 is merged in.
        announces(turnOverReads: turnOverReads(), voiceOverVoice: false,
                  voiceOverOn: Speech.voiceOverEnabledForOutput() && !Speech.voiceOverGoneForOutput)
    }
    nonisolated package static func announces(turnOverReads: Bool, voiceOverVoice: Bool, voiceOverOn: Bool) -> Bool {
        turnOverReads && !(voiceOverVoice && voiceOverOn)
    }

    package static func words(_ level: Level, _ percent: Int) -> String {
        switch level {
        case .volume: return String(localized: "system volume \(percent) percent", comment: "The Mac's volume key was pressed: %lld is the percentage")
        case .brightness: return String(localized: "brightness \(percent) percent", comment: "The Mac's screen brightness key was pressed: %lld is the percentage")
        }
    }

    nonisolated package static func percent(_ value: Float) -> Int? {
        guard value.isFinite, value >= 0 else { return nil }
        return Int((min(1, value) * 100).rounded())
    }

    /// The default output's volume, as the menu bar's slider has it. Nil where the output has none (some HDMI displays).
    nonisolated private static func outputVolume() -> Int? {
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                                                 mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var device = AudioObjectID(kAudioObjectUnknown), size = UInt32(MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &device) == noErr,
              device != kAudioObjectUnknown else { return nil }
        address.mSelector = kAudioHardwareServiceDeviceProperty_VirtualMainVolume
        address.mScope = kAudioObjectPropertyScopeOutput
        var volume: Float32 = -1
        size = UInt32(MemoryLayout<Float32>.size)
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &volume) == noErr else { return nil }
        return percent(volume)
    }
}
