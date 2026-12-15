// SPDX-License-Identifier: GPL-3.0-or-later
// A web page's date and time fields: one field, its day, month, year, hours and minutes inside it.
import Foundation
import ApplicationServices
import TurnOverAX

/// Chromium gives a date as it is stored ("2026-12-15") on an AXDateField or AXTimeField; Safari gives an AXDateTimeArea
/// that holds a moment even while the field is empty (Brave and Safari, macOS 27.2, 15 Dec 2026). In both the parts inside
/// are AXIncrementors, and those have what is shown: the field's value is said from them.
package final class WebDateField: TurnOverObject {
    static let roles: Set<String> = ["AXDateField", "AXTimeField", "AXDateTimeArea"]

    /// The field a part belongs to, or nil for any other stepper.
    static func field(of part: AXUIElement) -> AXUIElement? {
        guard part.role == "AXIncrementor" else { return nil }
        var parent = part.element(kAXParentAttribute)
        for _ in 0..<4 {
            guard let x = parent else { return nil }
            if roles.contains(x.role) { return x }
            parent = x.element(kAXParentAttribute)
        }
        return nil
    }

    /// The parts and the text between them, in order.
    private static func pieces(of field: AXUIElement) -> [AXUIElement] {
        var out: [AXUIElement] = []
        func walk(_ e: AXUIElement, _ depth: Int) {
            for child in e.elements(kAXChildrenAttribute) where out.count < 20 {
                switch child.role {
                case "AXIncrementor", "AXStaticText": out.append(child)
                case "AXGroup" where child.string(kAXSubroleAttribute) == "AXApplicationGroup": break   // the open calendar
                case "AXGroup" where depth < 3: walk(child, depth + 1)
                default: break   // Chromium's button that opens the calendar
                }
            }
        }
        walk(field, 0)
        return out
    }
    static func parts(of field: AXUIElement) -> [AXUIElement] { pieces(of: field).filter { $0.role == "AXIncrementor" } }

    /// Chromium's "Show date picker", which NVDA has on the page after the date; Safari has none (15 Dec 2026).
    package static func calendarButton(of field: AXUIElement) -> AXUIElement? {
        field.elements(kAXChildrenAttribute).first { $0.role == "AXPopUpButton" }
    }

    /// The open calendar or lists of hours and minutes, or nil while it is closed.
    package static func picker(of field: AXUIElement) -> AXUIElement? {
        field.elements(kAXChildrenAttribute).first { $0.string(kAXSubroleAttribute) == "AXApplicationGroup" }
    }

    /// Inside the calendar or the lists of hours and minutes that button opens: a group of its own inside the field.
    static func isInPicker(_ element: AXUIElement) -> Bool {
        var x: AXUIElement? = element
        for _ in 0..<12 {
            guard let e = x, e.role != "AXWebArea" else { return false }
            let parent = e.element(kAXParentAttribute)
            if e.string(kAXSubroleAttribute) == "AXApplicationGroup", let parent, roles.contains(parent.role) { return true }
            x = parent
        }
        return false
    }

    private lazy var pieces = Self.pieces(of: element)
    private lazy var parts = pieces.filter { $0.role == "AXIncrementor" }.map { WebDatePart(element: $0) }

    package override var role: Role {
        guard axRole == "AXDateTimeArea" else { return super.role }
        return isSafariTime ? .timeEditor : .dateEditor
    }

    /// Safari puts a time on the first day of 1970, whose year is not among the parts.
    private lazy var isSafariTime: Bool = {
        guard let held = element.attr(kAXValueAttribute) as? Date else { return false }
        return abs(held.timeIntervalSince1970) < 2 * 86_400 && !raw.contains("1970")
    }()

    /// What each part says, its zeros included.
    private lazy var raw = parts.map { $0.element.string("AXValueDescription") ?? "" }

    /// Whether a part of Safari's that says "0" holds it; an empty one says the same.
    func holdsZero(_ part: AXUIElement) -> Bool {
        guard let at = parts.firstIndex(where: { $0.element.isSame(part) }) else { return false }
        return Self.zeroIsHeld(at: at, shown: raw, isTime: isSafariTime, moment: element.attr(kAXValueAttribute) as? Date)
    }
    /// No day, month or year is 0. An hour or a minute is when another part of the time is filled (an empty one beside it
    /// is then said as 0 too: nothing tells them apart), or when the field holds midnight.
    package static func zeroIsHeld(at index: Int, shown: [String], isTime: Bool, moment: Date?) -> Bool {
        let firstOfTime = isTime ? 0 : 3
        guard index >= firstOfTime else { return false }
        if shown.dropFirst(firstOfTime).contains(where: { $0 != "0" && !$0.isEmpty }) { return true }
        guard let moment else { return false }
        let c = Calendar(identifier: .gregorian).dateComponents([.hour, .minute], from: moment)
        return c.hour == 0 && c.minute == 0
    }

    /// The focus goes to a part: which field it is in is said first.
    package override var isPresentableFocusAncestor: Bool { true }

    package override var value: String? {
        guard !parts.isEmpty else { return axRole == "AXDateTimeArea" ? nil : super.value }
        let shown = parts.compactMap(\.shown)
        if shown.isEmpty { return Phrases.blank }
        if shown.count < parts.count { return parts.map { "\($0.name) \($0.shown ?? Phrases.blank)" }.joined(separator: ", ") }
        return dateFromParts ?? safariDate(shown) ?? words(of: pieces)
    }

    private func words(of pieces: some Sequence<AXUIElement>) -> String {
        pieces.map { $0.role == "AXStaticText" ? ($0.string(kAXValueAttribute) ?? "") : (WebDatePart(element: $0).shown ?? "") }
            .joined().trimmingCharacters(in: .whitespaces)
    }

    /// Chromium's date in the reader's language ("15 December 2026"), and the time after it as shown. From the parts: a
    /// date typed with the keyboard stays out of the field's own value (Brave, 15 Dec 2026). Their limits tell the day,
    /// the month and the year apart, in any language. Nil for a time, a month or a week, which are said as shown.
    private var dateFromParts: String? {
        func part(_ matches: (Int) -> Bool) -> (at: Int, value: Int)? {
            for (at, piece) in pieces.enumerated() where piece.role == "AXIncrementor" {
                guard let limit = piece.attr(kAXMaxValueAttribute) as? NSNumber, limit.doubleValue < 1_000_000, matches(limit.intValue),
                      let value = piece.attr(kAXValueAttribute) as? NSNumber else { continue }
                return (at, value.intValue)
            }
            return nil
        }
        // A time's 12 hours come after the month.
        guard let day = part({ $0 == 31 }), let month = part({ $0 == 12 }), let year = part({ $0 > 999 }) else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        guard let date = calendar.date(from: DateComponents(year: year.value, month: month.value, day: day.value)) else { return nil }
        let format = DateFormatter()
        format.timeZone = .gmt
        format.dateStyle = .long
        format.timeStyle = .none
        let time = words(of: pieces.dropFirst(max(day.at, month.at, year.at) + 1)).trimmingCharacters(in: CharacterSet(charactersIn: ",. "))
        return time.isEmpty ? format.string(from: date) : "\(format.string(from: date)), \(time)"
    }

    private func safariDate(_ shown: [String]) -> String? {
        guard let moment = element.attr(kAXValueAttribute) as? Date else { return nil }
        return Self.words(for: moment, shown: shown)
    }

    /// Safari's moment in words, only when it is the one shown: its time zone is the browser's business.
    package static func words(for moment: Date, shown: [String]) -> String? {
        guard [2, 3, 5].contains(shown.count) else { return nil }   // a time, a date, both
        let c = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day, .hour, .minute], from: moment)
        let numbers = shown.count == 2 ? [c.hour, c.minute] : shown.count == 3 ? [c.year, c.month, c.day] : [c.year, c.month, c.day, c.hour, c.minute]
        guard numbers.compactMap({ $0 }).sorted() == shown.compactMap({ Int($0) }).sorted() else { return nil }
        let format = DateFormatter()
        format.dateStyle = shown.count == 2 ? .none : .long
        format.timeStyle = shown.count == 3 ? .none : .short
        return format.string(from: moment)
    }
}

/// The day, month, year, hours or minutes of a date or time field.
final class WebDatePart: TurnOverObject {
    /// Up and Down reach a real 0 (Safari's midnight); only deleting empties a part.
    var changedByArrow = false
    /// What it shows; nil while it is empty. Then Chromium has no words for it, or just "0" after Backspace (midnight's
    /// hours are "00"), and Safari says "0" for an empty part and for a real one (15 Dec 2026).
    var shown: String? {
        guard let words = element.string("AXValueDescription"), !words.isEmpty else { return nil }
        guard words == "0" else { return words }
        if changedByArrow, (placeholder ?? "").isEmpty { return words }
        guard (placeholder ?? "").isEmpty, let field = WebDateField.field(of: element) else { return nil }
        return WebDateField(element: field).holdsZero(element) ? words : nil
    }
    override var value: String? { shown ?? Phrases.blank }

    /// Chromium adds the field's name to each part's ("Day Date of birth"): that is said on entering the field.
    override var name: String {
        let own = super.name
        guard let field = WebDateField.field(of: element)?.string(kAXTitleAttribute), !field.isEmpty, own.hasSuffix(" " + field) else { return own }
        return String(own.dropLast(field.count + 1))
    }
}
