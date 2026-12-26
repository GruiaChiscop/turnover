// SPDX-License-Identifier: GPL-3.0-or-later
// Gesture control: the trackpad (the roadmap core 1; named "gesture control" for people so the layer's G fits, 14 Oct; a tester, asked for again since). Where TurnOver leads, VoiceOver is off,
// and its Trackpad Commander goes with it. The fingers are read by Trackpad gestures' open program (helpers/
// trackpad-gestures in the plugins repository: Apple's private multitouch reading, kept out of TurnOver so a macOS
// change can't harm the reader); TurnOver turns its gestures into the same commands as the keys, so every app and
// both keyboard styles behave as they do from the keyboard.
//
// On and off as VoiceOver's: hold the TurnOver key and turn two fingers clockwise (on) or anticlockwise (off); in
// the Windows style also NVDA's NVDA+Control+Alt+T; the TurnOver layer's G; and the TurnOver menu. While on, the trackpad drives TurnOver only:
// pointer moves, clicks, scrolling and the Mac's trackpad gestures are held back (an event tap), and the pointer
// stays put. Measured 14 Oct 2026: 3,001 moves, 92 scrolls and every swipe held back; no desktop switched.
//
// The Windows style follows NVDA's touch gestures instead (its Commands Quick Reference, 2026.2): a three-finger tap
// switches object and text mode; object mode flicks right/left next/previous, up to the container, down into it;
// text mode flicks up/down by line, left/right by character, two-finger left/right by word, three-finger down reads
// all; double tap activates, two-finger tap stops speech, two-finger double tap opens the menu; on and off with
// NVDA+Control+Alt+T. Not yet: tap and hold (right click), two-finger flick up/down (review modes).
//
// The Mac style's gestures (VoiceOver's Trackpad Commander):
//   tap                           the item under the finger, or a blank area's sound
//   flick right / left            next / previous item
//   double tap, double click      activate (the item explored to, else the item)
//   split tap                     activate: one finger resting on an item, another tapping
//   one finger resting, moving    explore: what is under it, the trackpad standing for the window
//   two-finger turn               the rotor: characters, words, lines, window spots; on a page the
//                                 headings, links, form controls, tables, landmarks and frames it has
//   flick down / up               next / previous by the rotor, moving the cursor only; on a slider or stepper,
//                                 less / more
//   the turn with a key held      Control: the voice's rate; Option: its pitch; Command: its volume (speechTurn)
//   two-finger flick down / up    read all / read the window
//   two-finger tap                stop speaking
//   two-finger scrub              Escape
//   three-finger flick up / down  scroll to the next / previous page: the content goes with the fingers, as on an iPhone
//   three-finger flick left/right the same sideways
//   Shift and a drag              one line only, across or down, whichever way the finger set off (TouchLine)
// With Shift, Control, Option or Command held the other gestures above are not VoiceOver's (its own table on macOS 27.3
// gives Shift the drag alone), so they do nothing: Shift and a flick down moved by the rotor (26 Dec 2026).
// Not yet: Control and Command held while touching (the app's areas, how much text is read).
// Haptics (rhythm, since the waveforms feel alike): a tick per rotor step and per item crossed while exploring, a
// double tap for a heading, three at an edge.
import Foundation
import AppKit
import ApplicationServices

public enum Trackpad {
    static var ownSetup: Bool { UserDefaults.standard.bool(forKey: "trackpad") }
    public private(set) static var byPlugin = false
    /// The helper is in the bundle (Contents/Helpers) in the product: available without a default or a plugin.
    public static var available: Bool { ownSetup || byPlugin || bundled }
    static var bundled: Bool { Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/trackpad-gestures").path.withCString { access($0, X_OK) == 0 } }
    public private(set) static var controlOn = false
    private static var helper: HelperProgram?

    // MARK: Switched on by the plugin

    public static func provides(_ plugins: [LoadedPlugin]) -> Bool {
        plugins.contains { p in
            guard p.manifest?.provides == "trackpad", let r = PluginLibrary.receipt(p.folder) else { return false }
            return r.level == "Official" && r.id == p.manifest?.id
        }
    }

    public static func pluginsChanged(_ plugins: [LoadedPlugin]) {
        let on = provides(plugins)
        guard on != byPlugin else { return }
        byPlugin = on
        Log.info("trackpad: \(on ? "available" : "removed") by the Trackpad gestures plugin")
        if on { startIfWanted() } else if !ownSetup { stop() }
    }

    public static func startIfWanted() {
        guard available, helper == nil else { return }
        let h = HelperProgram(name: "trackpad-gestures") { line in received(line) }
        h.onGiveUp = { setControl(false, announce: true) }
        helper = h
        h.start()
    }

    static func stop() {
        setControl(false, announce: false)
        helper?.stop(); helper = nil
    }

    // MARK: On and off

    public static func toggle() { setControl(!controlOn, announce: true) }
    public static func set(_ on: Bool) { setControl(on, announce: true) }

    static func setControl(_ on: Bool, announce: Bool) {
        // Said as VoiceOver says it (17 Oct 2026: "trackpad commands on, trackpad commands off, as it does in VoiceOver").
        // Coexisting, VoiceOver sees the same gesture and says it where it reads; TurnOver says it where it reads.
        let say = announce && (!Coexist.on || Core.active)
        guard on != controlOn else { if say { Speech.speakMessage(String(localized: "trackpad commands \(Phrases.onOff(on))", comment: "Gesture control turned on or off")) }; return }
        if on, helper?.isRunning != true { if announce { Speech.speakMessage(String(localized: "the trackpad can't be read now", comment: "Spoken message")) }; return }
        controlOn = on; exploring = false
        PointerHold.set(on)
        Log.info("trackpad: control \(on ? "on" : "off")")
        // VoiceOver's sound for it, then the words (the sound as VoiceOver's own; the file is the one it plays for its
        // keyboard toggles, to confirm by ear, 17 Oct 2026).
        if say { VoiceOverSounds.play(on ? "TrackingOn.aiff" : "TrackingOff.aiff"); Speech.speakMessage(String(localized: "trackpad commands \(Phrases.onOff(on))", comment: "Gesture control turned on or off")) }   // VoiceOver's, by ear (17 Oct 2026)
    }

    // MARK: Gestures

    /// Where a rotor kind is offered: `found` only where the page or document has one, `window` only off a page.
    nonisolated public enum RotorPlace: Sendable { case everywhere, found, window }
    /// VoiceOver's rotor on the trackpad: what flick down and up move by.
    nonisolated static let rotor: [(name: String, next: String, previous: String, place: RotorPlace)] = [
        ("characters", "rightArrow", "leftArrow", .everywhere),
        ("words", "option+rightArrow", "option+leftArrow", .everywhere),
        ("lines", "downArrow", "upArrow", .everywhere),
        ("headings", "turnover+command+h", "turnover+command+shift+h", .found),
        ("links", "turnover+command+l", "turnover+command+shift+l", .found),
        ("form controls", "turnover+command+j", "turnover+command+shift+j", .found),
        ("tables", "turnover+command+t", "turnover+command+shift+t", .found),
        ("landmarks", "", "", .found),   // no key of VoiceOver's: moveByLandmark
        ("frames", "turnover+command+f", "turnover+command+shift+f", .found),
        ("window spots", "turnover+]", "turnover+[", .window),
    ]
    nonisolated private static func offers(_ kind: String, onPage: Bool, has: (String) -> Bool) -> Bool {
        switch rotor.first(where: { $0.name == kind })?.place {
        case .everywhere: return true
        case .window: return !onPage
        case .found: return has(kind)
        case nil: return false
        }
    }
    /// The kind in use: the one chosen, or lines where that one isn't offered (window spots, on a page). Pure.
    nonisolated public static func rotorKind(chosen: String, onPage: Bool, has: (String) -> Bool) -> String {
        offers(chosen, onPage: onPage, has: has) ? chosen : "lines"
    }
    /// The kind one step of a turn on, past those there are none of here. `has` is asked only as far as the turn goes. Pure.
    nonisolated public static func rotorStep(from chosen: String, clockwise: Bool, onPage: Bool, has: (String) -> Bool) -> String {
        let kinds = rotor.map(\.name)
        var at = kinds.firstIndex(of: rotorKind(chosen: chosen, onPage: onPage, has: has)) ?? 0
        for _ in kinds {
            at = (at + (clockwise ? 1 : kinds.count - 1)) % kinds.count
            if offers(kinds[at], onPage: onPage, has: has) { break }
        }
        return kinds[at]
    }
    /// Kept when the place doesn't offer it, so going back to a page finds it again.
    private static var rotorChosen = "lines"
    private static var onPage: Bool { API.focusTreeInterceptor != nil }

    /// Whether there is one of these to go to (26 Dec 2026: headings, links and tables were offered in windows with
    /// none). On a page the page is asked (under a millisecond a kind); one that doesn't answer keeps the kind. Off a
    /// page only a document with its own commands for them (Word), as VoiceOver's rotor has them only on the web.
    private static func hasHere(_ kind: String) -> Bool {
        let kinds = ["headings": ("AXHeadingSearchKey", "nextHeading"), "links": ("AXLinkSearchKey", "nextLink"), "form controls": ("AXControlSearchKey", "nextFormField"),
                     "tables": ("AXTableSearchKey", "nextTable"), "landmarks": ("AXLandmarkSearchKey", ""), "frames": ("AXFrameSearchKey", "")]
        guard let (searchKey, script) = kinds[kind] else { return false }
        guard let page = API.focusTreeInterceptor else { return !script.isEmpty && ScriptHandler.findScript(named: script) != nil }
        return page.pageSilent || page.bridge.contains(key: searchKey) != false
    }

    /// A flick down or up by the rotor.
    private static func moveByRotor(forward: Bool) {
        let kind = rotorKind(chosen: rotorChosen, onPage: onPage, has: hasHere)
        if kind == "landmarks" { moveByLandmark(forward: forward); return }
        // VO-Down and VO-Up: the line in text or on a page, elsewhere the item below or above. An arrow sent to the
        // app moved the selection in a list and opened folders in a tree (26 Dec 2026); VoiceOver's only moves its cursor.
        if kind == "lines" { press(forward ? "turnover+downArrow" : "turnover+upArrow"); return }
        if kind == "characters" || kind == "words", !inText { readItem(byWord: kind == "words", forward: forward); return }
        if kind == "characters" || kind == "words" {
            let landed = !steppingInText
            steppingInText = true
            if landed, forward, let page = API.focusTreeInterceptor, !page.passThrough, ObjectNavigator.shared.isWithin(page.webArea),
               readHere(page, kind == "words" ? .word : .character) { return }
        }
        guard let r = rotor.first(where: { $0.name == kind }) else { return }
        press(forward ? r.next : r.previous)
    }

    /// The cursor is in text that arrows move through: a page being browsed, or the text the keyboard is in.
    private static var inText: Bool {
        if let page = API.focusTreeInterceptor, !page.passThrough, ObjectNavigator.shared.isWithin(page.webArea) { return true }
        guard let f = API.focusObject, f.hasNavigableText else { return false }
        return ObjectNavigator.shared.element == nil || ObjectNavigator.shared.isWithin(f.element)
    }

    /// Whether the last gesture went through characters or words; any other one lands the cursor afresh.
    private static var steppingInText = false

    /// The first flick down on a page after landing on something reads its first word or character: it went on to the
    /// second one, and the first was never heard (26 Dec 2026). False where there is none here, and the flick moves on.
    package static func readHere(_ page: BrowseModeDocument, _ unit: TextUnit) -> Bool {
        guard let here = page.caretInfo() else { return false }
        here.expand(unit)
        guard !here.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
        SayAll.stop()
        Speech.cancel()
        page.speakUnit(unit)
        return true
    }

    /// An item's own text, without its role and states ("Send", not "Send, button"), as the words of it are gone through.
    package static func ownText(_ e: AXUIElement) -> String {
        let item = ObjectFactory.make(e)
        let secure = e.string(kAXSubroleAttribute) == "AXSecureTextField"
        var parts: [String] = []
        for part in [item.name, secure ? "" : item.value ?? ""] where !part.isEmpty && !parts.contains(part) { parts.append(part) }
        return parts.isEmpty ? ObjectNavigator.words(e) : parts.joined(separator: " ")
    }

    private static var itemText: (element: AXUIElement, text: ItemText)?

    /// The characters or words of the item in the cursor, which stays on it: the next flick right goes on to the next item.
    private static func readItem(byWord: Bool, forward: Bool) {
        guard let e = ObjectNavigator.shared.element else { Tones.edge(); return }
        let words = ownText(e)
        var at = itemText.flatMap { CFEqual($0.element, e) && $0.text.string == words ? $0.text : nil } ?? ItemText(words)
        let unit = at.step(byWord: byWord, forward: forward)
        itemText = (e, at)
        guard let unit else { Tones.edge(); return }
        Speech.cancel()
        if byWord { Speech.speakText(unit) } else { Speech.speakSpelling(unit) }
    }

    private static func moveByLandmark(forward: Bool) {
        guard let page = API.focusTreeInterceptor, let kind = BrowseModeDocument.quickNav.first(where: { $0.name == "Landmark" }) else { Tones.edge(); return }
        if page.passThrough { page.setPassThrough(false, announce: true) }
        page.quickNav(kind, forward: forward)
    }

    /// A rotor kind as spoken (the kinds stay English: they are the table's keys).
    static func rotorName(_ kind: String) -> String {
        switch kind {
        case "characters": return String(localized: "characters", comment: "A trackpad rotor kind")
        case "words": return String(localized: "words", comment: "A trackpad rotor kind")
        case "lines": return String(localized: "lines", comment: "A trackpad rotor kind")
        case "headings": return String(localized: "headings", comment: "A trackpad rotor kind")
        case "links": return String(localized: "links", comment: "A trackpad rotor kind")
        case "form controls": return String(localized: "form controls", comment: "A trackpad rotor kind")
        case "tables": return String(localized: "tables", comment: "A trackpad rotor kind")
        case "landmarks": return String(localized: "landmarks", comment: "A rotor kind")
        case "frames": return String(localized: "frames", comment: "A trackpad rotor kind")
        case "window spots": return String(localized: "window spots", comment: "A trackpad rotor kind: the parts of a window, such as its sidebar and toolbar")
        default: return kind
        }
    }

    /// NVDA's touch modes (the Windows style): what one-finger flicks move by.
    nonisolated(unsafe) static var textMode = false

    /// The key a gesture stands for, in this keyboard style (nil: handled here, or nothing). Pure.
    nonisolated public static func key(for gesture: String, windows: Bool, textMode: Bool = false) -> String? {
        if windows {
            switch gesture {
            case "G double-tap 1": return "turnover+enter"
            case "G flick-down 3": return "turnover+a"
            case "G flick-right 1": return textMode ? "rightArrow" : "turnover+shift+rightArrow"
            case "G flick-left 1": return textMode ? "leftArrow" : "turnover+shift+leftArrow"
            case "G flick-up 1": return textMode ? "upArrow" : "turnover+shift+upArrow"
            case "G flick-down 1": return textMode ? "downArrow" : "turnover+shift+downArrow"
            case "G flick-right 2": return textMode ? "option+rightArrow" : nil
            case "G flick-left 2": return textMode ? "option+leftArrow" : nil
            default: return nil
            }
        }
        // VoiceOver's standard trackpad gestures (Apple's guide, vo27992; rebuilt 17 Oct 2026).
        switch gesture {
        case "G flick-right 1": return "turnover+rightArrow"          // next item
        case "G flick-left 1": return "turnover+leftArrow"            // previous item
        case "G flick-right 2": return "turnover+shift+downArrow"     // start interacting
        case "G flick-left 2": return "turnover+shift+upArrow"        // stop interacting
        case "G flick-down 2": return "turnover+a"                    // read from the cursor to the end
        case "G scrub": return "escape"
        case "G double-tap 1": return "turnover+space"                // select
        case "G triple-tap 1": return "turnover+f3"                   // describe the item
        case "G triple-tap 3": return "turnover+shift+f11"            // screen curtain
        default: return nil
        }
    }

    /// A line from the helper as the gesture (its name and fingers) and where it was, for the taps that carry it. Pure.
    nonisolated public static func parse(_ line: String) -> (gesture: String, place: CGPoint?) {
        let parts = line.split(separator: " ")
        guard line.hasPrefix("G "), parts.count == 5, let x = Double(parts[3]), let y = Double(parts[4]) else { return (line, nil) }
        return (parts[0..<3].joined(separator: " "), CGPoint(x: x, y: y))
    }

    /// The action a flick up or down asks of an item with a value (VoiceOver's: up is more, down is less); nil for any
    /// other item, where the flick moves by the rotor. Pure.
    nonisolated public static func adjustment(for gesture: String, role: String, actions: [String]) -> String? {
        guard ["AXSlider", "AXIncrementor", "AXSplitter", "AXValueIndicator"].contains(role) else { return nil }
        let action = gesture == "G flick-up 1" ? kAXIncrementAction : gesture == "G flick-down 1" ? kAXDecrementAction : ""
        return actions.contains(action) ? action : nil
    }

    private static var explored: AXUIElement?
    private static var touchLine = TouchLine()


    /// What a gesture does with modifiers held in the Mac style. Pure.
    nonisolated public enum Held: Sendable { case asUsual, alongLine, nothing }
    nonisolated public static func meaning(of gesture: String, shift: Bool, other: Bool) -> Held {
        if gesture == "E end" || !(shift || other) { return .asUsual }
        let drag = gesture.hasPrefix("E ") || (gesture.hasPrefix("G flick-") && gesture.hasSuffix(" 1"))
        if shift, !other { return drag ? .alongLine : .nothing }
        return gesture.hasPrefix("E ") ? .asUsual : .nothing
    }

    /// The voice's setting a two-finger turn changes with one key held, a step at a time, clockwise for more. As in
    /// VoiceOver's own table (macOS 27.3, read 27 Dec 2026): Control the rate, Option the pitch, Command the volume of
    /// the voice, not the Mac's. Two keys together are none of them. Pure.
    nonisolated public static func speechTurn(_ line: String, held: CGEventFlags) -> (setting: String, by: Int)? {
        guard let by = ["R cw": 1, "R ccw": -1][line] else { return nil }
        switch held.intersection([.maskControl, .maskAlternate, .maskCommand, .maskShift]) {
        case .maskControl: return ("rate", by)
        case .maskAlternate: return ("pitch", by)
        case .maskCommand: return ("volume", by)
        default: return nil
        }
    }

    private static var toggledAt = Date.distantPast
    static func received(_ raw: String) {
        // The helper puts where a one-finger tap or a double-tap was after it.
        let (line, place) = parse(raw)
        // The toggle works whether control is on or off: the TurnOver key held and a two-finger turn. One turn is one
        // toggle: the helper reports a step every 30 degrees, and each step toggled again ("flaky", 17 Oct 2026).
        if line.hasPrefix("R "), KeyboardGesture.turnOverHeld?() == true {
            if Date().timeIntervalSince(toggledAt) < 1.5 { return }
            toggledAt = Date()
            setControl(line == "R cw", announce: true); return
        }
        guard controlOn else { return }
        // VoiceOver reading this app: its own Trackpad Commander is there; TurnOver keeps out of it. Coexisting,
        // VoiceOver is always on: TurnOver being active for the app in front is the test.
        if Coexist.on ? !Core.active : NSWorkspace.shared.isVoiceOverEnabled { return }
        // Each gesture in the log (not the exploring finger's moves): the Mail session of 19 Oct 2026 could only be
        // read back from the keys the gestures pressed.
        if !line.hasPrefix("E ") { Log.io("trackpad: \(line)") }
        let windows = config.general.windowsKeys
        if windows {
            switch line {
            case "G tap 3":
                textMode.toggle()
                Speech.cancel(); Speech.speakMessage(textMode ? String(localized: "text mode", comment: "Spoken message") : String(localized: "object mode", comment: "Spoken message"))
            case "G tap 2": Speech.cancel()
            case "G double-tap 2": TurnOverMenu.shared.open()
            case "G double-tap 1" where explored != nil: ObjectNavigator.shared.activate()
            case "E end", "R cw", "R ccw": break
            default:
                if line.hasPrefix("E "), let p = point(line) { explore(p); return }
                if let k = key(for: line, windows: true, textMode: textMode) { press(k) }
                else { Log.io("trackpad: \(line) does nothing in the Windows style") }
            }
            return
        }
        let held = HeldModifiers.now(), keys = HeldModifiers.kinds(held)
        if keys.shift || keys.other { HeldModifiers.usedByGesture.value = true }
        if let turn = speechTurn(line, held: held) {
            Speech.cancel()   // only the newest value, while the fingers go on turning
            SynthRing.change(turn.setting, by: turn.by)
            return
        }
        switch meaning(of: line, shift: keys.shift, other: keys.other) {
        case .asUsual: touchLine = TouchLine()
        case .nothing: Log.io("trackpad: \(line) does nothing with these modifiers held"); return
        case .alongLine:
            if let p = point(line) {
                if !exploring, Date().timeIntervalSince(clickedAt) < 0.6 { return }
                exploring = true
                explore(touchLine.follow(p))
            } else if let place { explore(place) }   // a quick drag: where it ended
            return
        }
        if line != "G flick-down 1", line != "G flick-up 1" { steppingInText = false; itemText = nil }
        switch line {
        case "R cw", "R ccw":
            rotorChosen = rotorStep(from: rotorChosen, clockwise: line == "R cw", onPage: onPage, has: hasHere)
            Speech.cancel()
            Tones.rotorMoved(forward: line == "R cw")
            // Outside text the lines are the items above and below, which VoiceOver's rotor calls Navigation.
            Speech.speakMessage(rotorChosen == "lines" && !inText ? String(localized: "navigation", comment: "A group of commands in the key list") : rotorName(rotorChosen))
        case "G flick-down 1", "G flick-up 1":
            if !ObjectNavigator.shared.adjust(line) { moveByRotor(forward: line == "G flick-down 1") }
        case "G flick-up 3", "G flick-down 3", "G flick-left 3", "G flick-right 3":
            if let to = scrolling(for: line) { scroll(sideways: to.sideways, forward: to.forward) }
        case "G tap 1":
            if let place { explore(place, tapped: true) }
        case "G tap 2":
            Speech.togglePause()                                       // pause or resume speaking
        case "G flick-up 2", "G tap 3":
            ObjectNavigator.shared.readWindow()                        // the page from the top; the current scroll page
        case "G double-tap 3":
            let off = Speech.mode != .off                              // mute or unmute
            if off { Speech.speakMessage(String(localized: "speech off", comment: "Spoken message")); DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { Speech.mode = .off } }
            else { Speech.mode = .talk; Speech.speakMessage(String(localized: "speech on", comment: "Spoken message")) }
        case "G double-tap 1":
            activate()
        case "G split-tap 1":
            ObjectNavigator.shared.activate()
        case "E end":
            exploring = false
        default:
            // A two-finger double-tap by where it was: near the top the menu bar, near the bottom the Dock, on the
            // left the Application Chooser, on the right the Window Chooser (VoiceOver's).
            if line == "G double-tap 2" {
                let x = place?.x ?? 0.5, y = place?.y ?? 0.5
                if y > 0.8 { press("turnover+m") }
                else if y < 0.2 { press("turnover+d") }
                else if x < 0.2 { press("turnover+f1"); press("turnover+f1") }
                else if x > 0.8 { press("turnover+f2"); press("turnover+f2") }
                else { Log.io("trackpad: a two-finger double-tap in the middle does nothing (VoiceOver's are by edge)") }
                return
            }
            if line.hasPrefix("E "), let p = point(line) {
                if !exploring, Date().timeIntervalSince(clickedAt) < 0.6 { return }   // a press, not exploring
                exploring = true
                explore(p); return
            }
            if let k = key(for: line, windows: windows) { press(k) }
            else { Log.io("trackpad: \(line) does nothing yet") }
        }
    }

    private static func press(_ key: String) {
        guard let g = KeyboardGesture(identifier: normalizeGestureIdentifier("kb:" + key)) else { return }
        KeyboardGesture.typedPoster?(g)
    }

    /// Where haptics are felt (14 Oct 2026: "a bit much; they have a place, not sure where yet"): off, the
    /// rotor's steps only (the default), or everywhere (items crossed while exploring, headings, edges, on and off).
    public enum HapticLevel: String, CaseIterable, Sendable {
        case off, rotor, everywhere
        public var name: String { self == .off ? State.off.displayString : self == .rotor ? String(localized: "rotor only", comment: "Where haptics are felt") : String(localized: "everywhere", comment: "Where haptics are felt") }
    }
    /// Off for now (17 Oct 2026: "remove the haptic stuff, we don't want it for now"); the code stays.
    public static var hapticLevel: HapticLevel {
        get { .off }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: "trackpadHaptics") }
    }

    // MARK: Exploring by touch

    private static func point(_ line: String) -> CGPoint? {
        let parts = line.split(separator: " ")
        guard parts.count == 3, let x = Double(parts[1]), let y = Double(parts[2]) else { return nil }
        return CGPoint(x: x, y: y)
    }

    /// The trackpad stands for the front window: its left edge the window's, its top the window's top.
    /// A tap says what is there even when the finger was last on the same thing.
    private static func explore(_ p: CGPoint, tapped: Bool = false) {
        // The fingers that turned control on are still on the pad: their touch is not exploring, and must not cut
        // "trackpad commands on" short (the on was never heard, the off always, 17 Oct 2026).
        if Date().timeIntervalSince(toggledAt) < 1.2 { return }
        guard let app = NSWorkspace.shared.frontmostApplication else { return }
        let ax = AXUIElementCreateApplication(app.processIdentifier)
        guard let w = ax.element(kAXFocusedWindowAttribute) ?? ax.element(kAXMainWindowAttribute),
              let frame = TurnOverObject.frame(w) else { return }
        let screen = CGPoint(x: frame.minX + p.x * frame.width, y: frame.minY + (1 - p.y) * frame.height)
        var hit: AXUIElement?
        guard AXUIElementCopyElementAtPosition(AXUIElementCreateSystemWide(), Float(screen.x), Float(screen.y), &hit) == .success, let hit else {
            if explored != nil || tapped { explored = nil; VoiceOverSounds.play("EmptySpace.aiff") }   // a blank area, as VoiceOver marks it
            return
        }
        if !tapped, let e = explored, CFEqual(e, hit) { return }
        explored = hit
        Speech.cancel()
        ObjectNavigator.shared.moveTo(hit)
    }

    // MARK: Scrolling, three fingers

    /// Which way a three-finger flick scrolls. The content goes with the fingers, as on an iPhone: up or left brings
    /// what comes next. Pure.
    nonisolated public static func scrolling(for gesture: String) -> (sideways: Bool, forward: Bool)? {
        switch gesture {
        case "G flick-up 3": return (false, true)
        case "G flick-down 3": return (false, false)
        case "G flick-left 3": return (true, true)
        case "G flick-right 3": return (true, false)
        default: return nil
        }
    }

    /// How far one page is along a scroll bar (0 to 1), a tenth of what was showing kept in view; a quarter where the
    /// sizes aren't known. Pure.
    nonisolated public static func pageStep(showing: Double?, content: Double?) -> Double {
        guard let showing, let content, showing > 0, content > showing else { return 0.25 }
        return min(1, showing * 0.9 / (content - showing))
    }

    /// The nearest area round the cursor that scrolls that way, a page along, and where that is. Up and down where no
    /// scroll bar takes it (some pages): the Page Down or Page Up key.
    private static func scroll(sideways: Bool, forward: Bool) {
        let otherwise = { if sideways { Tones.edge() } else { press(forward ? "pageDown" : "pageUp") } }
        let orientation = sideways ? "AXHorizontalOrientation" : "AXVerticalOrientation"
        var at = ObjectNavigator.shared.element, hops = 0
        while let x = at, hops < 25 {
            let kids = x.role == "AXScrollArea" ? x.elements(kAXChildrenAttribute) : []
            if let bar = kids.first(where: { $0.role == "AXScrollBar" && $0.string(kAXOrientationAttribute) == orientation }),
               let value = (bar.attr(kAXValueAttribute) as? NSNumber)?.doubleValue {
                let size = { (e: AXUIElement?) in e.flatMap { TurnOverObject.frame($0) }.map { Double(sideways ? $0.width : $0.height) } }
                let step = pageStep(showing: size(x), content: size(kids.first { $0.role != "AXScrollBar" }))
                let to = max(0, min(1, value + (forward ? step : -step)))
                guard abs(to - value) > 0.0001 else { Tones.edge(); return }
                guard bar.set(kAXValueAttribute, NSNumber(value: to)) == .success else { otherwise(); return }
                // Some bars take the value and don't move: asked again a moment later.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                    let now = (bar.attr(kAXValueAttribute) as? NSNumber)?.doubleValue ?? value
                    Log.io("trackpad: scrolled \(value) → \(now)")
                    guard abs(now - value) > 0.0001 else { otherwise(); return }
                    Speech.cancel()
                    Speech.speakMessage(Phrases.percent(Int((now * 100).rounded())))
                }
                return
            }
            at = x.element(kAXParentAttribute); hops += 1
        }
        otherwise()
    }

    // MARK: Pressing the trackpad

    private static var clickedAt = Date.distantPast, activatedAt = Date.distantPast
    private static var exploring = false

    /// The trackpad pressed (PointerHold holds the click itself back). A double click activates the item in the
    /// cursor, as a double tap does. A press rests the finger long enough to read as exploring: that must not move the
    /// cursor off the item about to be activated.
    static func clicked(count: Int64) {
        guard controlOn, !config.general.windowsKeys else { return }
        clickedAt = Date()
        if count == 2 { Log.io("trackpad: double click"); activate() }
    }

    /// Once for one gesture: a double click whose fingers also lift is a double tap too.
    private static func activate() {
        guard Date().timeIntervalSince(activatedAt) > 0.7 else { return }
        activatedAt = Date()
        if explored != nil { ObjectNavigator.shared.activate() } else { press("turnover+space") }
    }
}

/// While trackpad control is on: the pointer, clicks, scrolling and the Mac's trackpad gestures held back, and the
/// pointer kept where it is. The keyboard is never touched. Everything returns the moment it's off (or TurnOver
/// quits: the tap and the hold go with the process).
enum PointerHold {
    nonisolated(unsafe) private static var tap: CFMachPort?
    nonisolated(unsafe) private static var source: CFRunLoopSource?

    static func set(_ on: Bool) {
        if on {
            if tap == nil {
                var mask: CGEventMask = 0
                for t: UInt32 in [1, 2, 3, 4, 5, 6, 7, 22, 25, 26, 27, 29, 30, 31] { mask |= CGEventMask(1) << CGEventMask(t) }
                let callback: CGEventTapCallBack = { _, type, event, _ in
                    if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                        if let t = PointerHold.tap { CGEvent.tapEnable(tap: t, enable: true) }
                        return Unmanaged.passUnretained(event)
                    }
                    // VoiceOver reading the app in front: its own trackpad, untouched. TurnOver's own clicks (the App
                    // Store opens an app by its icon) go through.
                    if PointerHold.voiceOverOn || event.getIntegerValueField(.eventSourceUnixProcessID) == Int64(getpid()) { return Unmanaged.passUnretained(event) }
                    if type == .leftMouseDown {
                        let count = event.getIntegerValueField(.mouseEventClickState)
                        DispatchQueue.main.async { Trackpad.clicked(count: count) }
                    }
                    return nil
                }
                tap = CGEvent.tapCreate(tap: .cghidEventTap, place: .headInsertEventTap, options: .defaultTap, eventsOfInterest: mask, callback: callback, userInfo: nil)
                guard let tap else { Log.warning("trackpad: the pointer couldn't be held (no event tap)"); return }
                source = CFMachPortCreateRunLoopSource(nil, tap, 0)
                CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
            }
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            CGAssociateMouseAndMouseCursorPosition(0)
            watchVoiceOver()
        } else {
            if let tap { CGEvent.tapEnable(tap: tap, enable: false) }
            CGAssociateMouseAndMouseCursorPosition(1)
            voiceOverTimer?.invalidate(); voiceOverTimer = nil
        }
    }

    nonisolated(unsafe) static var voiceOverOn = false
    private static var voiceOverTimer: Timer?
    private static func watchVoiceOver() {
        voiceOverOn = Coexist.on ? !Core.active : NSWorkspace.shared.isVoiceOverEnabled
        voiceOverTimer?.invalidate()
        voiceOverTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in
            MainActor.assumeIsolated {
                let vo = Coexist.on ? !Core.active : NSWorkspace.shared.isVoiceOverEnabled   // coexisting: VoiceOver's trackpad where TurnOver isn't reading
                if vo != voiceOverOn { voiceOverOn = vo; CGAssociateMouseAndMouseCursorPosition(vo ? 1 : 0) }
            }
        }
    }
}

/// Shift held: the finger's place kept to the line it set off along.
public struct TouchLine {
    /// How far (of the trackpad, 0 to 1) the finger goes before its way is known.
    static var settles: CGFloat { 0.04 }
    private var start: CGPoint?
    private var across: Bool?

    public init() {}

    public mutating func follow(_ p: CGPoint) -> CGPoint {
        guard let s = start else { start = p; return p }
        if across == nil {
            let dx = abs(p.x - s.x), dy = abs(p.y - s.y)
            guard max(dx, dy) >= Self.settles else { return s }
            across = dx >= dy
        }
        return across == true ? CGPoint(x: p.x, y: s.y) : CGPoint(x: s.x, y: p.y)
    }
}

/// Going through an item's own words a character or a word at a time, without a key sent to the app.
nonisolated public struct ItemText {
    public let string: String
    private var at: Range<String.Index>?

    public init(_ string: String) { self.string = string }

    /// The next or previous one, or nil at the end (the place is kept).
    public mutating func step(byWord: Bool, forward: Bool) -> String? {
        let units = byWord ? string.split(whereSeparator: \.isWhitespace).map { $0.startIndex..<$0.endIndex }
                           : string.indices.map { $0..<string.index(after: $0) }
        let next: Range<String.Index>?
        if let at { next = forward ? units.first { $0.lowerBound >= at.upperBound } : units.last { $0.upperBound <= at.lowerBound } }
        else { next = forward ? units.first : nil }
        guard let next else { return nil }
        at = next
        return String(string[next])
    }
}

/// The modifiers the hand holds. The system's own state isn't enough: after a key TurnOver posts for a gesture (Option
/// Right Arrow for the next word) it says Option is held until a real key is pressed, and every flick after it was
/// ignored (26 Dec 2026). So a modifier counts only when its own key was seen going down as well.
public enum HeldModifiers {
    /// The flags of the last modifier key pressed or released, written on the keyboard's thread.
    nonisolated public static let pressed = Locked<UInt64>(0)

    /// A gesture was made with a modifier held, so letting go of it is not that key pressed alone: Control's release
    /// paused the new rate as it was being said. Set on main, taken by the keyboard's thread at the next modifier event.
    nonisolated public static let usedByGesture = Locked(false)

    static func now() -> CGEventFlags {
        CGEventFlags(rawValue: pressed.value).intersection(CGEventSource.flagsState(.hidSystemState))
    }
    static func kinds(_ held: CGEventFlags) -> (shift: Bool, other: Bool) { self.held(pressed: held, system: held) }

    /// Pure.
    nonisolated public static func held(pressed: CGEventFlags, system: CGEventFlags) -> (shift: Bool, other: Bool) {
        let both = pressed.intersection(system)
        return (both.contains(.maskShift), !both.intersection([.maskControl, .maskAlternate, .maskCommand]).isEmpty)
    }
}
