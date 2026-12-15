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
    /// A held key has been let go when no repeat has come for this long: longer than the gap between two of them.
    nonisolated private static let heldGap: TimeInterval = 0.15
    nonisolated private static let step: TimeInterval = 0.01
    /// Core Audio and the display can be slow to answer, so they are asked here and never on main.
    nonisolated private static let queue = DispatchQueue(label: "turnover.system-levels", qos: .userInitiated)

    private static var latest: [Level: Int] = [:]
    private static var said: [Level: Int] = [:]
    /// While a key is held: when the number being said was started, until it has been said.
    private static var numberSince: Date?
    private static var numbers = 0
    /// Tests give levels of their own.
    nonisolated package static let read = Locked<@Sendable (Level) -> Int?>({ $0 == .volume ? outputVolume() : DisplayBrightness.percent() })
    /// One step up or down, and the level it gave. Tests change no real volume.
    nonisolated package static let changeVolume = Locked<@Sendable (Bool) -> Int?>({ stepOutputVolume(up: $0) })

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
        onMain { if let key = key(of: data) { pressed(key.level, isRepeat: key.isRepeat) } }
    }

    nonisolated public static func keyDown(_ event: CGEvent) {
        guard let level = level(keyCode: event.getIntegerValueField(.keyboardEventKeycode), flags: event.flags) else { return }
        let isRepeat = event.getIntegerValueField(.keyboardEventAutorepeat) != 0
        onMain { pressed(level, isRepeat: isRepeat) }
    }

    package static func key(of data: Data) -> (level: Level, isRepeat: Bool)? {
        guard let copy = CGEvent(withDataAllocator: nil, data: data as CFData), copy.type.rawValue == eventType,
              let event = NSEvent(cgEvent: copy),
              let level = level(subtype: Int(event.subtype.rawValue), data1: event.data1, flags: copy.flags) else { return nil }
        return (level, event.data1 & 1 != 0)
    }

    // MARK: - Saying it

    /// When a pressed key's level is said: as soon as it has changed and stands still. Waiting a fixed quarter of a second
    /// was heard as slow, though a read takes 0.1 ms and the voice starts in 15 (the owner, 15 Dec 2026).
    nonisolated package struct Wait: Sendable {
        /// No change by then: the level is at its end, or was changed before the first read.
        package static let unchanged: TimeInterval = 0.12
        /// Still moving by then: said as it is.
        package static let moving: TimeInterval = 0.25
        /// Said, then looked at once more, for an output slow to take the change.
        package static let lastLook: TimeInterval = 0.4
        private var first: Int?, previous: Int?
        package init() {}
        package mutating func shouldSay(_ percent: Int, after elapsed: TimeInterval) -> Bool {
            defer { previous = percent }
            guard let first else { self.first = percent; return false }
            if percent != first, percent == previous { return true }
            return elapsed >= (percent == first ? Self.unchanged : Self.moving)
        }
    }

    package static func pressed(_ level: Level, isRepeat: Bool = false) {
        commanded = false
        guard announces else { return }
        let request = (latest[level] ?? 0) + 1
        latest[level] = request
        if isRepeat {
            sayHeld(level)
            look(level, request, after: heldGap, held: true)
        } else {
            numberSince = nil
            let start = DispatchTime.now()
            queue.async { follow(level, request, since: start, Wait()) }
        }
    }

    /// VoiceOver's VO-= and VO-Hyphen: the Mac's volume, a volume key's step up or down. They were bound to nothing and
    /// made the low tone (the owner, 15 Dec 2026). VoiceOver hears no key it would say a level for, so this always does.
    public static func stepVolume(up: Bool, isRepeat: Bool) {
        commanded = true
        let request = (latest[.volume] ?? 0) + 1
        latest[.volume] = request
        if !isRepeat { numberSince = nil }
        queue.async {
            let percent = changeVolume.value(up)
            onMain {
                guard let percent else {
                    Log.io("volume command: this output has no volume to change")
                    if !isRepeat { Speech.speakMessage(String(localized: "The volume can't be changed for this output", comment: "VO-= or VO-Hyphen, where the sound goes to a display or device without a volume of its own")) }
                    return
                }
                if !isRepeat { say(.volume, percent, for: request) }
            }
        }
        if isRepeat {
            sayHeld(.volume)
            look(.volume, request, after: heldGap, held: true)
        }
    }

    /// On `queue`: reads until the level is ready to be said. Bounded by Wait's limits.
    nonisolated private static func follow(_ level: Level, _ request: Int, since start: DispatchTime, _ wait: Wait) {
        guard let percent = read.value(level) else { Log.io("\(level) key: no level to read"); return }
        var wait = wait
        let elapsed = Double(DispatchTime.now().uptimeNanoseconds - start.uptimeNanoseconds) / 1_000_000_000
        guard wait.shouldSay(percent, after: elapsed) else {
            queue.asyncAfter(deadline: .now() + step) { [wait] in follow(level, request, since: start, wait) }
            return
        }
        Log.io("\(level) key: level known after \(Int(elapsed * 1000)) ms")
        onMain {
            guard say(level, percent, for: request) else { return }
            look(level, request, after: Wait.lastLook)
        }
    }

    /// A key held down: the level it passes, all the way (the owner, 15 Dec 2026: "don't wait for me to lift my finger").
    /// Its repeats come faster than words, so only the number is said, and the next one, the level by then, once that has
    /// been heard. Reading on leaves no room between its lines: there only the level it ends at is said.
    private static func sayHeld(_ level: Level) {
        func free() -> Bool { numberSince.map { Date().timeIntervalSince($0) > 1 } ?? true }
        guard free(), !SayAll.isRunning else { return }
        queue.async {
            guard let percent = read.value(level) else { return }
            onMain {
                guard free(), announces, said[level] != percent else { return }
                said[level] = percent
                sayNumber(percent)
            }
        }
    }

    private static func sayNumber(_ percent: Int) {
        numbers += 1
        let number = numbers
        if !SayAll.isRunning { Speech.cancel() }
        numberSince = Date()
        Speech.speakMessage("\(percent)") { _ in onMain { if numbers == number { numberSince = nil } } }
    }

    /// The level once more after a while, said only if it isn't the one said last.
    private static func look(_ level: Level, _ request: Int, after delay: TimeInterval, held: Bool = false) {
        queue.asyncAfter(deadline: .now() + delay) {
            guard let percent = read.value(level) else { return }
            onMain { if said[level] != percent { say(level, percent, for: request, held: held) } }
        }
    }

    @discardableResult
    private static func say(_ level: Level, _ percent: Int, for request: Int, held: Bool = false) -> Bool {
        // A newer press says its own level, and the reader may have changed meanwhile.
        guard latest[level] == request, announces else { return false }
        said[level] = percent
        if held { sayNumber(percent); return true }
        // As any key does, it cuts off what is being said, the level before it too; but reading on is not stopped by
        // turning the volume.
        if !SayAll.isRunning { Speech.cancel() }
        Speech.speakMessage(words(level, percent))
        return true
    }

    /// The level is changing by TurnOver's own command, not by a key VoiceOver hears too.
    private static var commanded = false

    /// Tests stand in for the app having taken the reading.
    package static var turnOverReads: () -> Bool = { Core.turnOverReads }

    /// VoiceOver says these keys itself wherever its voice is heard.
    private static var announces: Bool {
        commanded || announces(turnOverReads: turnOverReads(), voiceOverVoice: Speech.usesVoiceOverVoice,
                  voiceOverOn: Speech.voiceOverEnabledForOutput() && !Speech.voiceOverGoneForOutput)
    }
    nonisolated package static func announces(turnOverReads: Bool, voiceOverVoice: Bool, voiceOverOn: Bool) -> Bool {
        turnOverReads && !(voiceOverVoice && voiceOverOn)
    }

    package static func words(_ level: Level, _ percent: Int) -> String {
        switch level {
        case .volume: return String(localized: "volume \(percent) percent", comment: "The Mac's volume key was pressed: %lld is the percentage")
        case .brightness: return String(localized: "brightness \(percent) percent", comment: "The Mac's screen brightness key was pressed: %lld is the percentage")
        }
    }

    nonisolated package static func percent(_ value: Float) -> Int? {
        guard value.isFinite, value >= 0 else { return nil }
        return Int((min(1, value) * 100).rounded())
    }

    /// The next of the volume keys' sixteen steps. A level between two steps goes to the nearest one that way.
    nonisolated package static func stepped(_ volume: Float, up: Bool) -> Float {
        let steps = volume * 16
        let next = up ? (steps + 0.01).rounded(.down) + 1 : (steps - 0.01).rounded(.up) - 1
        return min(16, max(0, next)) / 16
    }

    nonisolated private static func outputAddress(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)
    }

    nonisolated private static func outputDevice() -> AudioObjectID? {
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                                                 mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var device = AudioObjectID(kAudioObjectUnknown), size = UInt32(MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &device) == noErr,
              device != kAudioObjectUnknown else { return nil }
        return device
    }

    /// As the menu bar's slider has it. Nil where the output has none (some HDMI displays).
    nonisolated private static func volume(of device: AudioObjectID) -> Float? {
        var address = outputAddress(kAudioHardwareServiceDeviceProperty_VirtualMainVolume)
        var volume: Float32 = -1, size = UInt32(MemoryLayout<Float32>.size)
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &volume) == noErr else { return nil }
        return volume
    }

    nonisolated private static func outputVolume() -> Int? {
        outputDevice().flatMap { volume(of: $0) }.flatMap { percent($0) }
    }

    nonisolated private static func stepOutputVolume(up: Bool) -> Int? {
        guard let device = outputDevice(), let now = volume(of: device), percent(now) != nil else { return nil }
        var address = outputAddress(kAudioHardwareServiceDeviceProperty_VirtualMainVolume)
        var settable: DarwinBoolean = false
        guard AudioObjectIsPropertySettable(device, &address, &settable) == noErr, settable.boolValue else { return nil }
        var next = Float32(stepped(now, up: up))
        guard AudioObjectSetPropertyData(device, &address, 0, nil, UInt32(MemoryLayout<Float32>.size), &next) == noErr else { return nil }
        // Louder is heard again, as with the volume key. An output without a mute only refuses this.
        if up {
            var mute = outputAddress(kAudioDevicePropertyMute), off: UInt32 = 0
            if AudioObjectHasProperty(device, &mute) { AudioObjectSetPropertyData(device, &mute, 0, nil, UInt32(MemoryLayout<UInt32>.size), &off) }
        }
        return percent(next)
    }
}
