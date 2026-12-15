// SPDX-License-Identifier: GPL-3.0-or-later
// What a form field on a web page says besides its name, role and states (NVDA: getControlFieldSpeech): whether it is read
// only, the text in it or its placeholder, and why the page rejects what it holds.
import Foundation
import ApplicationServices
import TurnOverAX

@MainActor
package enum WebFieldDetails {
    /// A long text is read in focus mode; its line on the page says how it starts.
    static let textLimit = 500

    /// The words of a field's line, from what any object says of itself, in NVDA's order: the text after the states, the
    /// reason it is invalid last.
    package static func fields(of obj: TurnOverObject, label: String, described: [String]) -> [String] {
        let error = errorMessage(obj)
        var fields = described.filter { $0 != error && $0 != State.readOnly.displayString }
        if isReadOnly(obj) { fields.append(State.readOnly.displayString) }
        if let text = text(obj), text != label { fields.append(text) }
        if let error { fields.append(error) }
        return fields
    }

    /// The text typed in it, or the placeholder while it is empty. Never a password's.
    private static func text(_ obj: TurnOverObject) -> String? {
        guard obj.role != .passwordEdit, obj.hasNavigableText || obj.role == .comboBox else { return nil }
        let words = { (s: String?) -> String? in
            let t = (s ?? "").split(whereSeparator: \.isWhitespace).joined(separator: " ")
            return t.isEmpty ? nil : t.count > textLimit ? String(t.prefix(textLimit)) + "…" : t
        }
        if let held = words(obj.element.string(kAXValueAttribute)) { return obj.hasNavigableText ? held : nil }   // a combo box's value is said already
        return words(obj.placeholder)
    }

    /// A field whose text can be read and not changed. Never the page itself, which is always so.
    static func isReadOnly(_ obj: TurnOverObject) -> Bool {
        ["AXTextField", "AXTextArea"].contains(obj.axRole) && !obj.states.contains(.unavailable) && obj.element.attributeSettableResult(kAXValueAttribute).value == false
    }

    /// aria-errormessage, while the page marks the field invalid.
    package static func errorMessage(_ obj: TurnOverObject) -> String? {
        guard obj.states.contains(.invalidEntry) else { return nil }
        let words = obj.element.elements("AXErrorMessageElements").map { e in
            e.role == "AXStaticText" ? (e.string(kAXValueAttribute) ?? "") : ObjectFactory.make(e).contentText(limit: 10)
        }.filter { !$0.isEmpty }
        return words.isEmpty ? nil : words.joined(separator: ", ")
    }

    /// A named group of fields ("Size", its radio buttons): its name, unless its first words are that name (a legend), and
    /// "grouping".
    static func group(_ el: AXUIElement) -> String? {
        let name = el.string(kAXTitleAttribute).flatMap { $0.isEmpty ? nil : $0 } ?? el.string(kAXDescriptionAttribute) ?? ""
        guard !name.isEmpty else { return nil }
        var first = el.elements(kAXChildrenAttribute).first, hops = 0
        while let x = first, x.role != "AXStaticText", hops < 4 { first = x.elements(kAXChildrenAttribute).first; hops += 1 }
        let legend = first?.string(kAXValueAttribute)?.trimmingCharacters(in: .whitespacesAndNewlines)
        return legend == name ? Role.groupBox.displayString : "\(name), \(Role.groupBox.displayString)"
    }
}
