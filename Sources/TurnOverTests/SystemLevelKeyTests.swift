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
        check(SystemLevelKeys.level(of: data) == .brightness, "brightness down")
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
    test("System level keys: a held key is said once, with the level it ended at, and each level on its own") {
        let sink = Speech.sink, read = SystemLevelKeys.read.value, reads = SystemLevelKeys.turnOverReads
        let coexisting = Speech.coexistingForOutput
        defer {
            Speech.sink = sink; SystemLevelKeys.read.value = read; SystemLevelKeys.turnOverReads = reads
            Speech.coexistingForOutput = coexisting
        }
        var said: [String] = []
        Speech.sink = { said.append($0) }
        Speech.coexistingForOutput = { false }
        SystemLevelKeys.turnOverReads = { true }
        SystemLevelKeys.read.value = { $0 == .volume ? 62 : 0 }
        for _ in 0..<5 { SystemLevelKeys.pressed(.volume) }
        SystemLevelKeys.pressed(.brightness)
        let limit = Date().addingTimeInterval(3)
        while said.count < 2, Date() < limit { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
        RunLoop.main.run(until: Date().addingTimeInterval(0.1))
        expect(said.sorted(), ["brightness 0 percent", "system volume 62 percent"])

        said = []
        SystemLevelKeys.read.value = { _ in nil }
        SystemLevelKeys.pressed(.volume)
        RunLoop.main.run(until: Date().addingTimeInterval(0.5))
        expect(said, [], "an output without a volume")
    }
}
