// SPDX-License-Identifier: GPL-3.0-or-later
// 15 Dec 2026: the Mac's volume and brightness keys changed the level and TurnOver said nothing.
import AppKit
import Foundation
import TurnOverCore

func systemLevelKeyTests() {
    func data1(_ key: Int, down: Bool = true, isRepeat: Bool = false) -> Int {
        key << 16 | (down ? 0xA : 0xB) << 8 | (isRepeat ? 1 : 0)
    }
    func level(_ key: Int, subtype: Int = 8, down: Bool = true, isRepeat: Bool = false, flags: CGEventFlags = []) -> SystemLevelKeys.Level? {
        SystemLevelKeys.level(subtype: subtype, data1: data1(key, down: down, isRepeat: isRepeat), flags: flags)
    }
    test("System level keys: volume and brightness keys are known going down, and held") {
        check(level(0) == .volume && level(1) == .volume, "volume up and down")
        check(level(2) == .brightness && level(3) == .brightness, "brightness up and down")
        check(level(0, isRepeat: true) == .volume, "held")
        check(level(0, down: false) == nil, "the release says nothing")
        check(level(16) == nil, "play is not a level")
        check(level(0, subtype: 7) == nil, "a mouse button's system event is not a key")
    }
    test("System level keys: Option alone opens settings and is not a change; Option Shift is a quarter step") {
        check(level(1, flags: .maskAlternate) == nil, "Option")
        check(level(1, flags: [.maskAlternate, .maskShift]) == .volume, "Option Shift")
    }
    test("System level keys: keyboards that send them as key codes; F1 as a standard function key is not one") {
        check(SystemLevelKeys.level(keyCode: 144, flags: []) == .brightness, "brightness up")
        check(SystemLevelKeys.level(keyCode: 145, flags: []) == .brightness, "brightness down")
        check(SystemLevelKeys.level(keyCode: 72, flags: []) == .volume, "volume up")
        for code: Int64 in [122, 120, 103, 111] { check(SystemLevelKeys.level(keyCode: code, flags: []) == nil, "F key \(code)") }
    }
    test("System level keys: a real system event is read after crossing from the keyboard thread") {
        let event = NSEvent.otherEvent(with: .systemDefined, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0,
                                       context: nil, subtype: 8, data1: data1(3), data2: -1)
        guard let cg = event?.cgEvent, let data = cg.data as Data? else { check(false, "no event"); return }
        expect(cg.type.rawValue, SystemLevelKeys.eventType)
        let key = SystemLevelKeys.key(of: data)
        check(key?.level == .brightness && key?.isRepeat == false, "brightness down")
    }
    test("System level keys: the percentage is the slider's") {
        expect(SystemLevelKeys.percent(0), 0)
        expect(SystemLevelKeys.percent(0.5625), 56)
        expect(SystemLevelKeys.percent(1), 100)
        check(SystemLevelKeys.percent(-1) == nil && SystemLevelKeys.percent(.nan) == nil, "no level")
    }
    test("System level keys: silent where VoiceOver's own voice says them, or TurnOver isn't reading") {
        check(SystemLevelKeys.announces(turnOverReads: true, voiceOverVoice: false, voiceOverOn: false), "TurnOver alone")
        check(SystemLevelKeys.announces(turnOverReads: true, voiceOverVoice: false, voiceOverOn: true), "VoiceOver kept quiet")
        check(SystemLevelKeys.announces(turnOverReads: true, voiceOverVoice: true, voiceOverOn: false), "VoiceOver gone")
        check(!SystemLevelKeys.announces(turnOverReads: true, voiceOverVoice: true, voiceOverOn: true), "VoiceOver's voice")
        check(!SystemLevelKeys.announces(turnOverReads: false, voiceOverVoice: false, voiceOverOn: true), "VoiceOver reads")
    }
    test("System level keys: the level is said as soon as it has changed and stands still") {
        var wait = SystemLevelKeys.Wait()
        check(!wait.shouldSay(50, after: 0), "before macOS has acted")
        check(!wait.shouldSay(50, after: 0.01), "not yet changed")
        check(!wait.shouldSay(53, after: 0.02), "changing")
        check(!wait.shouldSay(56, after: 0.03), "still changing")
        check(wait.shouldSay(56, after: 0.04), "there")
        wait = .init()
        _ = wait.shouldSay(100, after: 0)
        check(!wait.shouldSay(100, after: 0.05) && wait.shouldSay(100, after: 0.12), "at its end")
        wait = .init()
        _ = wait.shouldSay(10, after: 0)
        check(!wait.shouldSay(20, after: 0.2) && wait.shouldSay(30, after: 0.25), "never still")
    }
    test("System level keys: VO-= and VO-Hyphen are the Mac's volume, in the volume keys' steps") {
        let style = config.general.keyboardStyle
        defer { config.general.keyboardStyle = style; KeySettings.refresh() }
        config.general.keyboardStyle = "mac"
        KeySettings.refresh()
        let keys = VoiceOverKeysPlugin()
        for (key, name) in [("kb:turnover+=", "vo_volumeUp"), ("kb:turnover+shift+=", "vo_volumeUp"), ("kb:turnover+-", "vo_volumeDown")] {
            expect(KeyboardGesture(identifier: key).flatMap { keys.script(for: $0)?.name }, name, key)
        }
        @MainActor func cut(_ code: Int64, isRepeat: Bool) -> Bool {
            let gesture = KeyboardGesture(keyCode: code, modifiers: .turnover, characters: "", timestamp: 0, isRepeat: isRepeat, flags: [])
            return !InputManager.repeatSparesSpeech(gesture, keys.script(for: gesture))
        }
        check(!cut(24, isRepeat: true) && !cut(27, isRepeat: true), "held, the number being said is heard out")
        check(cut(24, isRepeat: false) && cut(27, isRepeat: false), "a new press cuts speech off, as any key")
        check(cut(46, isRepeat: true), "other held keys still do")
        expect(SystemLevelKeys.stepped(0.5, up: true), 0.5625)
        expect(SystemLevelKeys.stepped(0.5, up: false), 0.4375)
        expect(SystemLevelKeys.stepped(0.53, up: true), 0.5625, "between two steps")
        expect(SystemLevelKeys.stepped(0.53, up: false), 0.5, "between two steps")
        check(SystemLevelKeys.stepped(1, up: true) == 1 && SystemLevelKeys.stepped(0, up: false) == 0, "the ends")
        var volume: Float = 0
        for _ in 0..<16 { volume = SystemLevelKeys.stepped(volume, up: true) }
        expect(volume, 1, "sixteen steps")
    }
    test("System level keys: a press is said at once, a held key all the way, and a late change is put right") {
        let sink = Speech.sink, read = SystemLevelKeys.read.value, change = SystemLevelKeys.changeVolume.value, reads = SystemLevelKeys.turnOverReads
        let coexisting = Speech.coexistingForOutput, driver = Speech.enqueueTestDriver
        defer {
            Speech.enqueueTestDriver = driver
            Speech.sink = sink; SystemLevelKeys.read.value = read; SystemLevelKeys.changeVolume.value = change; SystemLevelKeys.turnOverReads = reads
            Speech.coexistingForOutput = coexisting
        }
        var said: [String] = []
        let now = Locked(50)
        func run(_ seconds: Double) { RunLoop.main.run(until: Date().addingTimeInterval(seconds)) }
        func waitFor(_ count: Int) {
            let limit = Date().addingTimeInterval(3)
            while said.count < count, Date() < limit { run(0.01) }
        }
        var heard: (@Sendable (Bool) -> Void)?
        Speech.sink = nil
        Speech.enqueueTestDriver = { text, _, completion in said.append(text); heard = completion }
        Speech.coexistingForOutput = { false }
        SystemLevelKeys.turnOverReads = { true }
        SystemLevelKeys.read.value = { _ in now.value }

        SystemLevelKeys.pressed(.volume)
        waitFor(1)
        expect(said, ["volume 50 percent"], "the press")
        @MainActor func held(_ level: Int) { now.value = level; SystemLevelKeys.pressed(.volume, isRepeat: true); run(0.04) }
        held(56)
        expect(said, ["volume 50 percent", "56"], "held: the number, with the finger still down")
        held(62); held(69)
        expect(said.count, 2, "the number is heard out")
        heard?(true); run(0.02)
        held(75)
        expect(said, ["volume 50 percent", "56", "75"], "then the level it has got to")
        held(81)
        waitFor(4); run(0.2)
        expect(said, ["volume 50 percent", "56", "75", "81"], "let go: where it ended, without waiting for the one before")
        held(81); heard?(true); held(81); run(0.2)
        expect(said.count, 4, "the same level is not said again")
        now.value = 69

        said = []
        SystemLevelKeys.pressed(.brightness)
        waitFor(1)
        now.value = 75
        waitFor(2)
        expect(said, ["brightness 69 percent", "brightness 75 percent"], "a late change")

        // TurnOver's own command is said even where VoiceOver would say its keys.
        said = []
        now.value = 50
        SystemLevelKeys.turnOverReads = { false }
        SystemLevelKeys.changeVolume.value = { up in now.value += up ? 6 : -6; return now.value }
        SystemLevelKeys.stepVolume(up: true, isRepeat: false)
        waitFor(1)
        expect(said, ["volume 56 percent"], "VO-=")
        SystemLevelKeys.stepVolume(up: false, isRepeat: true)
        waitFor(2)
        expect(said, ["volume 56 percent", "50"], "held")
        run(0.2)
        expect(said.count, 2, "said once")
        said = []
        SystemLevelKeys.changeVolume.value = { _ in nil }
        SystemLevelKeys.stepVolume(up: true, isRepeat: false)
        waitFor(1)
        expect(said, ["The volume can't be changed for this output"], "no volume")
        SystemLevelKeys.turnOverReads = { true }

        said = []
        SystemLevelKeys.read.value = { _ in nil }
        SystemLevelKeys.pressed(.volume)
        run(0.3)
        expect(said, [], "an output without a volume")
    }
}
