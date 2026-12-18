// SPDX-License-Identifier: GPL-3.0-or-later
// Hints (VoiceOver's "speak hints"; 7 Oct 2026): after a pause on an item, what can be done with it. Any key
// cancels a hint not yet spoken. Preferences, Presentation, Hints turns them off.
import Foundation
import AppKit

public enum Hints {
    private static var generation = 0
    /// The silence before a hint, counted from the last word, not the first: after "Keep warm, check box, checked, Warm for
    /// an hour" the hint came with hardly a pause (16 Dec 2026). VoiceOver counts it the same way.
    public static var delay: Double { get { config.presentation.hintDelay } set { config.presentation.hintDelay = newValue } }
    private static var waiting: (() -> Void)?

    /// Run `say` once TurnOver has been quiet for `delay`, unless a key or another hint comes first. Speech that begins
    /// during the pause, or a pause with Control, puts it off again.
    private static func whenQuiet(_ g: Int, _ say: @escaping () -> Void) {
        guard g == generation else { return }
        if Speech.hasPendingOutput { if waiting != nil { Log.io("hint: an earlier one waiting for speech to end is replaced") }; waiting = { whenQuiet(g, say) }; return }
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
            guard g == generation else { return }
            if Speech.hasPendingOutput { whenQuiet(g, say) } else { say() }
        }
    }

    /// The last of what was being said has been heard, or cut off.
    static func speechEnded() {
        guard let w = waiting else { return }
        waiting = nil
        w()
    }

    /// Why a hint due after its pause was not said, for the log: one went missing as an app opened (18 Dec 2026).
    private static func dropped(_ why: String) { Log.io("hint not said: \(why)") }
    private static func readerAway() -> Bool {
        if Coexist.on, !Core.active { dropped("VoiceOver reads here"); return true }
        if SayAll.isRunning { dropped("say all is reading"); return true }
        return !config.presentation.speakHints
    }
    private static func focusMoved(from a: AXUIElement?) -> Bool {
        guard let a, let b = API.focusObject?.element, !CFEqual(a, b) else { return false }
        dropped("the focus moved from \(a.role) to \(b.role)")
        return true
    }

    /// Say the hint after the pause, unless a key comes first or hints are off.
    public static func schedule(_ text: String) {
        guard config.presentation.speakHints, !text.isEmpty else { return }
        generation += 1
        let g = generation
        let focusAt = API.focusObject?.element
        whenQuiet(g) {
            // Never over reading (a say all), and only for where the focus still is: a hint for the message list was
            // said as a message window came up (7 Oct 2026).
            // VoiceOver supplies its own hints while it leads in CoExist (10 Dec 2026).
            if readerAway() || focusMoved(from: focusAt) { return }
            Speech.speakText(text)
        }
    }

    /// The hint for an item, put together once the pause is over, so what the app says of it (one more question to the
    /// app) doesn't hold up the move itself. `atCursor`: TurnOver's cursor is on it, and the keyboard may be elsewhere.
    public static func schedule(for obj: TurnOverObject, atCursor: Bool = false) {
        guard config.presentation.speakHints else { return }
        generation += 1
        let g = generation
        let focusAt = API.focusObject?.element
        whenQuiet(g) {
            if readerAway() { return }
            if atCursor {
                guard let now = ObjectNavigator.shared.reviewElement, CFEqual(now, obj.element) else { dropped("the cursor moved"); return }
            } else if focusMoved(from: focusAt) { return }
            let text = atCursor ? forCursor(obj) : forObject(obj)
            if !text.isEmpty { Speech.speakText(text) } else { Log.io("hint: none for \(obj.element.role)") }
        }
    }

    /// A web page or message in browse mode.
    public static var page: String {
        String(localized: "Up and Down read. H moves by heading, K by link, F by form field; Tab moves through links and controls.", comment: "A hint on a web page")
            + (config.general.windowsKeys ? " " + String(localized: "TurnOver Space switches to typing into the page.", comment: "A hint on a web page, Windows style") : "")
    }

    /// For a control with focus: what its app says of it, then the keys that work it, as VoiceOver's hints say them; in
    /// the apps TurnOver knows, what that place is for. A place with a hint of "" has none, the app's neither.
    public static func forObject(_ obj: TurnOverObject) -> String {
        let place = ofPlace(obj)
        if place == "" { return "" }
        let keys = obj.states.contains(.unavailable) ? "" : place ?? ofControl(obj.role)
        return [fromApp(obj), keys, more(obj)].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " ")
    }

    /// For the item TurnOver's cursor is on. With the keyboard there too, as any control with focus; without it, Space
    /// would press something else, so the cursor's own key is said. (The Windows styles have other keys for it.)
    public static func forCursor(_ obj: TurnOverObject) -> String {
        if let f = API.focusObject, f.isSameElement(as: obj.element) { return forObject(f) }
        if ofPlace(obj) == "" { return "" }
        let pressed: Set<Role> = [.button, .toggleButton, .switchControl, .menuButton, .popUpButton, .checkBox, .radioButton, .link]
        let keys = pressed.contains(obj.role) && !obj.states.contains(.unavailable) && !config.general.windowsKeys
            ? String(localized: "VO Space presses it.", comment: "A hint, said after a pause on an item the cursor is on") : ""
        return [fromApp(obj), keys, more(obj)].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " ")
    }

    /// What the app itself says of an item: SwiftUI's accessibilityHint and help, AppKit's tool tip and
    /// accessibilityHelp, all of them AXHelp on the Mac. Said before TurnOver's own words, as VoiceOver does (macOS
    /// 27.2.1, 16 Dec 2026). Nil when it only repeats the name, as many tool tips do ("Hide Sidebar").
    static func fromApp(_ obj: TurnOverObject) -> String? {
        guard let help = obj.element.string(kAXHelpAttribute)?.trimmingCharacters(in: .whitespacesAndNewlines), !help.isEmpty else { return nil }
        let bare = { (s: String) in s.lowercased().trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters)) }
        let said = [obj.name, obj.value, obj.description].compactMap { $0 }.map(bare)
        if said.contains(bare(help)) { return nil }
        return help.last.map { ".!?…。".contains($0) } == true ? help : help + "."
    }

    /// That the app has more to say of the item than was said with its name (AdditionalContent), and the key that reads it.
    static func more(_ obj: TurnOverObject) -> String? {
        guard AdditionalContent.of(obj.element).contains(where: { !$0.important }) else { return nil }
        let there = String(localized: "More content available.", comment: "A hint: the app has further details of this item")
        return config.general.windowsKeys ? there
            : there + " " + String(localized: "VO Command Slash reads it.", comment: "A hint, after 'More content available.'")
    }

    /// The hint for this place in an app TurnOver knows; "" when it is to have none, nil when it is like any other.
    private static func ofPlace(_ obj: TurnOverObject) -> String? {
        if let hint = obj.appModule.hint(for: obj) { return hint }
        if let h = NSRunningApplication(processIdentifier: obj.pid)?.bundleIdentifier.flatMap({ forApp($0, obj) }) { return h }
        if obj is WebDatePart { return String(localized: "Up and Down change it; Left and Right move between the parts.", comment: "A hint on the day, month or hour of a date or time field") }
        return nil
    }

    private static func ofControl(_ role: Role) -> String {
        switch role {
        case .button, .toggleButton: return String(localized: "Space presses it.", comment: "A hint, said after a pause on an item")
        case .switchControl: return String(localized: "Space turns it on or off.", comment: "A hint, said after a pause on an item")
        case .menuButton, .popUpButton, .dropDownList: return String(localized: "Space opens the menu; Up and Down choose, Return picks.", comment: "A hint, said after a pause on an item")
        case .checkBox: return String(localized: "Space ticks or unticks it.", comment: "A hint, said after a pause on an item")
        case .radioButton: return String(localized: "Arrow keys move between the choices.", comment: "A hint, said after a pause on an item")
        case .link: return String(localized: "Return follows the link.", comment: "A hint, said after a pause on an item")
        case .comboBox: return String(localized: "Type, or Down for the choices.", comment: "A hint, said after a pause on an item")
        case .slider, .incrementor, .spinButton: return String(localized: "Up and Down, or Left and Right, change it.", comment: "A hint, said after a pause on an item")
        case .tab: return String(localized: "Left and Right move between tabs.", comment: "A hint, said after a pause on an item")
        case .disclosureTriangle: return String(localized: "Space opens or closes it.", comment: "A hint, said after a pause on an item")
        case .list, .table, .outline, .treeView: return String(localized: "Up and Down move through the items.", comment: "A hint, said after a pause on an item")
        default: return ""
        }
    }

    /// The approved apps' own places (7 Oct 2026: "tool tips in all approved apps").
    static func forApp(_ bundle: String, _ obj: TurnOverObject) -> String? {
        let role = obj.role
        let windows = config.general.windowsKeys
        switch bundle {
        case "com.apple.mail":
            if role == .table { return String(localized: "Up and Down move through the messages. Return opens one; Tab goes to the message and the mailboxes. Delete deletes.", comment: "A hint, said after a pause on an item") }
            if role == .outline { return String(localized: "Up and Down move through the mailboxes; Tab goes to the messages.", comment: "A hint, said after a pause on an item") }
            if obj.axRole == "AXWebArea" || role == .document, obj.states.contains(.editable) { return String(localized: "Command Shift D sends the message.", comment: "A hint, said after a pause on an item") }
        case "com.apple.Safari", "com.google.Chrome", "com.brave.Browser", "com.microsoft.edgemac":
            if role == .searchField || role == .comboBox || (role == .editableText && obj.name.lowercased().contains("address")) { return "" }
        case "com.apple.Terminal", "com.googlecode.iterm2":
            if role == .terminal || role == .editableText { return String(localized: "New output is read as it comes. Up and Down go back through earlier commands.", comment: "A hint, said after a pause on an item") }
        case "com.apple.finder":
            if [.outline, .list, .table, .browser].contains(role) {
                return (windows ? String(localized: "Return opens the item, F2 renames it.", comment: "A hint, said after a pause on an item") : String(localized: "Command Down opens the item, Return renames it.", comment: "A hint, said after a pause on an item")) + " " + String(localized: "Space shows a preview; Command Up goes to the folder above.", comment: "A hint in Finder")
            }
            if role == .searchField { return String(localized: "Tab goes to the results.", comment: "A hint, said after a pause on an item") }
        case "com.anthropic.claudefordesktop":
            if role == .editableText || role == .searchField { return String(localized: "Shift Tab goes back to the conversation.", comment: "A hint, said after a pause on an item") }
        case "com.apple.MobileSMS", "net.whatsapp.WhatsApp":
            if ["messageBodyField", "ChatBar_ComposerTextView"].contains(obj.element.string(kAXIdentifierAttribute) ?? "") {
                return String(localized: "Tab goes to the messages, Shift Tab to the conversations. TurnOver 1 reads the newest message.", comment: "A hint, said after a pause on an item")
            }
        case "com.apple.TextEdit":
            if role == .editableText || role == .document { return "" }
        default: break
        }
        return nil
    }

    /// A key or handover invalidates the waiting hint immediately on the main actor (10 Dec 2026).
    public static func cancel() { generation += 1 }
}
