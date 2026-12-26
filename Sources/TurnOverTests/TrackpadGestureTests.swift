// SPDX-License-Identifier: GPL-3.0-or-later
// The trackpad's gestures in the Mac style, as VoiceOver has them: what a line from the helper means. Telling the
// gestures apart is the helper's own self-test.
import Foundation
import CoreGraphics
import TurnOverCore
import TurnOverAX
import AXFixtures

func trackpadGestureTests() {
    test("trackpad: a tap and a double-tap carry where they were, other lines are left as they are") {
        let tap = Trackpad.parse("G tap 1 0.250 0.400")
        expect(tap.gesture, "G tap 1", "the gesture")
        check(tap.place == CGPoint(x: 0.25, y: 0.4), "the place: \(String(describing: tap.place))")
        expect(Trackpad.parse("G double-tap 2 0.512 0.930").gesture, "G double-tap 2", "a double-tap")
        for line in ["G tap 2", "G split-tap 1", "G scrub", "R cw", "E 0.500 0.500", "E end"] {
            expect(Trackpad.parse(line).gesture, line, "unchanged")
            check(Trackpad.parse(line).place == nil, "\(line) has no place")
        }
    }
    test("trackpad: a flick up or down changes an item with a value, and only that") {
        let both = ["AXIncrement", "AXDecrement"]
        expect(Trackpad.adjustment(for: "G flick-up 1", role: "AXSlider", actions: both), "AXIncrement", "up is more")
        expect(Trackpad.adjustment(for: "G flick-down 1", role: "AXIncrementor", actions: both), "AXDecrement", "down is less")
        expect(Trackpad.adjustment(for: "G flick-right 1", role: "AXSlider", actions: both), nil, "right is the next item")
        expect(Trackpad.adjustment(for: "G flick-up 1", role: "AXStaticText", actions: both), nil, "text moves by the rotor")
        expect(Trackpad.adjustment(for: "G flick-up 1", role: "AXSlider", actions: ["AXPress"]), nil, "a slider that cannot be changed")
    }
    test("trackpad: three fingers scroll as on an iPhone, the content going with them, a page at a time") {
        let way = { (g: String) in Trackpad.scrolling(for: g).map { "\($0.sideways ? "sideways" : "down the page") \($0.forward ? "on" : "back")" } }
        expect(way("G flick-up 3"), "down the page on", "up")
        expect(way("G flick-down 3"), "down the page back", "down")
        expect(way("G flick-left 3"), "sideways on", "left")
        expect(way("G flick-right 3"), "sideways back", "right")
        expect(way("G flick-up 1"), nil, "one finger doesn't scroll")
        check(abs(Trackpad.pageStep(showing: 100, content: 1000) - 0.1) < 0.0001, "a tenth of the way: \(Trackpad.pageStep(showing: 100, content: 1000))")
        expect(Trackpad.pageStep(showing: 100, content: 110), 1, "a little more than a page: to the end")
        expect(Trackpad.pageStep(showing: nil, content: 1000), 0.25, "a size not known")
        expect(Trackpad.pageStep(showing: 100, content: 100), 0.25, "nothing more than what shows")
    }
    test("trackpad: one finger right and left are the next and previous item") {
        expect(Trackpad.key(for: "G flick-right 1", windows: false), "turnover+rightArrow", "right")
        expect(Trackpad.key(for: "G flick-left 1", windows: false), "turnover+leftArrow", "left")
    }
    test("trackpad: the rotor offers only what is there, and a turn goes round") {
        func turn(_ clockwise: Bool, onPage: Bool, _ here: Set<String>) -> [String] {
            var at = "lines", seen: [String] = []
            repeat { at = Trackpad.rotorStep(from: at, clockwise: clockwise, onPage: onPage) { here.contains($0) }; seen.append(at) } while at != "lines" && seen.count < 20
            return seen
        }
        expect(turn(true, onPage: false, []), ["window spots", "characters", "words", "lines"], "a window")
        expect(turn(false, onPage: false, []), ["words", "characters", "window spots", "lines"], "a window, the other way")
        expect(turn(true, onPage: true, ["links", "headings"]), ["headings", "links", "characters", "words", "lines"], "a page with headings and links")
        expect(turn(true, onPage: true, []), ["characters", "words", "lines"], "a page of plain text")
        expect(turn(true, onPage: true, ["headings", "links", "form controls", "tables", "landmarks", "frames"]).count, 9, "a page with everything")
        expect(Trackpad.rotorKind(chosen: "headings", onPage: false) { _ in false }, "lines", "headings chosen on a page, then a window without them")
        expect(Trackpad.rotorKind(chosen: "headings", onPage: true) { $0 == "headings" }, "headings", "and back on the page")
        expect(Trackpad.rotorKind(chosen: "window spots", onPage: true) { _ in true }, "lines", "window spots, on a page")
    }
    test("trackpad: with Shift a drag keeps to a line, and no gesture is the rotor's") {
        for flick in ["G flick-down 1", "G flick-up 1", "G flick-left 1", "G flick-right 1", "E 0.500 0.500"] {
            check(Trackpad.meaning(of: flick, shift: true, other: false) == .alongLine, "Shift, \(flick)")
            check(Trackpad.meaning(of: flick, shift: false, other: false) == .asUsual, "nothing held, \(flick)")
        }
        for other in ["R cw", "G flick-down 3", "G flick-right 2", "G double-tap 1"] {
            check(Trackpad.meaning(of: other, shift: true, other: false) == .nothing, "Shift, \(other)")
        }
        check(Trackpad.meaning(of: "G flick-down 1", shift: false, other: true) == .nothing, "Command and a flick")
        check(Trackpad.meaning(of: "E 0.500 0.500", shift: false, other: true) == .asUsual, "Command and a drag")
        check(Trackpad.meaning(of: "E end", shift: true, other: false) == .asUsual, "the finger lifted")
        expect(Trackpad.parse("G flick-down 1 0.300 0.400").gesture, "G flick-down 1", "a flick with its place")
    }
    test("trackpad: a turn with Control is the voice's rate, with Option its pitch, with Command its volume") {
        func turn(_ line: String, _ held: CGEventFlags) -> String? { Trackpad.speechTurn(line, held: held).map { "\($0.setting) \($0.by)" } }
        expect(turn("R cw", .maskControl), "rate 1", "Control, clockwise")
        expect(turn("R ccw", .maskControl), "rate -1", "Control, anticlockwise")
        expect(turn("R cw", .maskAlternate), "pitch 1", "Option")
        expect(turn("R ccw", .maskCommand), "volume -1", "Command")
        expect(turn("R cw", []), nil, "nothing held: the rotor")
        expect(turn("R cw", .maskShift), nil, "Shift")
        expect(turn("R cw", [.maskControl, .maskCommand]), nil, "two keys")
        expect(turn("R cw", [.maskControl, .maskAlternate]), nil, "Control and Option turn the commands on and off")
        expect(turn("G flick-right 1", .maskControl), nil, "a flick")
    }
    test("trackpad: a turn with a key held says the value, then what it is, as VoiceOver does") {
        expect(SynthRing.announcement("rate", value: "55", named: true), "55 percent, rate", "VoiceOver's command")
        expect(SynthRing.announcement("volume", value: "100", named: true), "100 percent, volume", "the volume")
        expect(SynthRing.announcement("rate", value: "55", named: false), "55", "the ring, which named it already")
    }
    test("trackpad: the line is the one the finger set off along") {
        var line = TouchLine()
        let at = { (x: Double, y: Double) in CGPoint(x: x, y: y) }
        expect(line.follow(at(0.2, 0.5)), at(0.2, 0.5), "where it began")
        expect(line.follow(at(0.21, 0.52)), at(0.2, 0.5), "not far enough to know the way")
        expect(line.follow(at(0.22, 0.3)), at(0.2, 0.3), "down: the place across is kept")
        expect(line.follow(at(0.6, 0.2)), at(0.2, 0.2), "still down")
        line = TouchLine()
        _ = line.follow(at(0.2, 0.5))
        expect(line.follow(at(0.4, 0.55)), at(0.4, 0.5), "across: the height is kept")
    }
    test("trackpad: a modifier of a key TurnOver posted is not one the hand holds") {
        let posted = HeldModifiers.held(pressed: [], system: .maskAlternate)
        check(!posted.shift && !posted.other, "Option left behind by Option Right Arrow")
        let shift = HeldModifiers.held(pressed: .maskShift, system: .maskShift)
        check(shift.shift && !shift.other, "Shift held")
        check(HeldModifiers.held(pressed: .maskShift, system: [.maskShift, .maskAlternate]).other == false, "Shift held, Option left behind")
        check(HeldModifiers.held(pressed: .maskCommand, system: []).other == false, "a release that was missed")
    }
    test("trackpad: the rotor reads an item's words and characters, and stops at its ends") {
        var text = ItemText("New Folder, group")
        expect(text.step(byWord: true, forward: false), nil, "nothing before the start")
        expect([true, true, true, true, false].map { text.step(byWord: true, forward: $0) }, ["New", "Folder,", "group", nil, "Folder,"], "words")
        expect(text.step(byWord: false, forward: false), " ", "the character before the word")
        expect(text.step(byWord: false, forward: false), "w", "and on")
        var empty = ItemText("")
        expect(empty.step(byWord: false, forward: true), nil, "no words")
    }
    test("trackpad: words on a page start with the first one of what the cursor landed on") {
        AXReplay.load(.init(app: "Words", bundle: "test.trackpad.words", recorded: "synthetic", root: 0, application: nil, focus: 0, nodes: [
            .init(id: 0, attrs: ["AXRole": .string("AXWebArea"), "AXURL": .url("https://example.com/words"), "AXChildren": .elements([1, 2])]),
            .init(id: 1, attrs: ["AXRole": .string("AXStaticText"), "AXValue": .string("Alpha beta"), "AXParent": .element(0)]),
            .init(id: 2, attrs: ["AXRole": .string("AXStaticText"), "AXValue": .string("Gamma delta"), "AXParent": .element(0)]),
        ]))
        let sink = Speech.sink
        var said: [String] = []
        Speech.sink = { said.append($0) }
        defer { Speech.sink = sink; AXReplay.unload() }
        let root = AXReplay.element(0)
        let buffer = WebBuffer(webArea: root)
        let page = BrowseModeDocument(webArea: root, buffer: buffer)
        waitForBuffer(buffer)
        BrowseModeHandler.shared.adopt(page)
        API.setFocusObject(ObjectFactory.make(root), ancestors: [], interceptor: page)
        defer { API.setFocusObject(nil, ancestors: []); BrowseModeHandler.shared.forget(pid: root.pid) }
        page.position = buffer.text.range(of: "Gamma").location
        check(Trackpad.readHere(page, .word), "a word is there")
        expect(said.last?.trimmingCharacters(in: .whitespaces), "Gamma", "the first word, not the second")
        expect(page.position, buffer.text.range(of: "Gamma").location, "the place is kept, so the next flick is the second word")
    }
    test("trackpad: an item's words are its text, not its role, and never a password") {
        AXReplay.load(.init(app: "Items", bundle: "test.trackpad.items", recorded: "synthetic", root: 0, application: nil, focus: 0, nodes: [
            .init(id: 0, attrs: ["AXRole": .string("AXWindow"), "AXChildren": .elements([1, 2, 3])]),
            .init(id: 1, attrs: ["AXRole": .string("AXButton"), "AXTitle": .string("Send now"), "AXParent": .element(0)]),
            .init(id: 2, attrs: ["AXRole": .string("AXStaticText"), "AXValue": .string("New Folder"), "AXParent": .element(0)]),
            .init(id: 3, attrs: ["AXRole": .string("AXTextField"), "AXSubrole": .string("AXSecureTextField"), "AXTitle": .string("Password"), "AXValue": .string("hidden"), "AXParent": .element(0)]),
        ]))
        defer { AXReplay.unload() }
        expect(Trackpad.ownText(AXReplay.element(1)), "Send now", "a button")
        expect(Trackpad.ownText(AXReplay.element(2)), "New Folder", "a text")
        check(!Trackpad.ownText(AXReplay.element(3)).contains("hidden"), "a password field")
    }
}
