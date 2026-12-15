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
                case "AXGroup" where depth < 3: walk(child, depth + 1)
                default: break   // Chromium's button that opens the calendar
                }
            }
        }
        walk(field, 0)
        return out
    }
    static func parts(of field: AXUIElement) -> [AXUIElement] { pieces(of: field).filter { $0.role == "AXIncrementor" } }

    private lazy var pieces = Self.pieces(of: element)
    private lazy var parts = pieces.filter { $0.role == "AXIncrementor" }.map { WebDatePart(element: $0) }

    package override var role: Role {
        guard axRole == "AXDateTimeArea" else { return super.role }
        return isSafariTime ? .timeEditor : .dateEditor
    }

    /// Safari puts a time on the first day of 1970, whose year is not among the parts.
    private lazy var isSafariTime: Bool = {
        guard let held = element.attr(kAXValueAttribute) as? Date else { return false }
        return abs(held.timeIntervalSince1970) < 2 * 86_400 && !parts.contains { $0.shown == "1970" }
    }()

    /// The focus goes to a part: which field it is in is said first.
    package override var isPresentableFocusAncestor: Bool { true }

    package override var value: String? {
        guard !parts.isEmpty else { return axRole == "AXDateTimeArea" ? nil : super.value }
        let shown = parts.compactMap(\.shown)
        if shown.isEmpty { return Phrases.blank }
        if shown.count < parts.count { return parts.map { "\($0.name) \($0.shown ?? Phrases.blank)" }.joined(separator: ", ") }
        return dateInWords(shown) ?? pieces.map { $0.role == "AXStaticText" ? ($0.string(kAXValueAttribute) ?? "") : (WebDatePart(element: $0).shown ?? "") }
            .joined().trimmingCharacters(in: .whitespaces)
    }

    /// "15 December 2026" in the reader's language. Nil for a time or a week, which are said as shown.
    private func dateInWords(_ shown: [String]) -> String? {
        if let stored = element.string(kAXValueAttribute) {
            let reader = DateFormatter(), format = DateFormatter()
            reader.locale = Locale(identifier: "en_US_POSIX")
            reader.timeZone = TimeZone(identifier: "UTC")
            format.timeZone = reader.timeZone
            for (pattern, template) in [("yyyy-MM-dd", nil), ("yyyy-MM-dd'T'HH:mm", nil), ("yyyy-MM", "yMMMM")] as [(String, String?)] where pattern.filter({ $0 != "'" }).count == stored.count {
                reader.dateFormat = pattern
                guard let date = reader.date(from: stored) else { continue }
                format.dateStyle = .long
                format.timeStyle = stored.contains("T") ? .short : .none
                if let template { format.setLocalizedDateFormatFromTemplate(template) }
                return format.string(from: date)
            }
            return nil
        }
        guard !isSafariTime, let moment = element.attr(kAXValueAttribute) as? Date else { return nil }
        return Self.words(for: moment, shown: shown)
    }

    /// Safari's moment in words, only when it is the one shown: its time zone is the browser's business.
    package static func words(for moment: Date, shown: [String]) -> String? {
        guard shown.count == 3 || shown.count == 5 else { return nil }
        let c = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day, .hour, .minute], from: moment)
        let numbers = shown.count == 3 ? [c.year, c.month, c.day] : [c.year, c.month, c.day, c.hour, c.minute]
        guard numbers.compactMap({ $0 }).sorted() == shown.compactMap({ Int($0) }).sorted() else { return nil }
        let format = DateFormatter()
        format.dateStyle = .long
        format.timeStyle = shown.count == 3 ? .none : .short
        return format.string(from: moment)
    }
}

/// The day, month, year, hours or minutes of a date or time field.
final class WebDatePart: TurnOverObject {
    /// What it shows; nil while it is empty, when Chromium's value is 0 and neither browser has words for it. Just
    /// emptied with Backspace, Chromium says "0" for a moment; midnight's hours are "00" (Chromium, 15 Dec 2026).
    var shown: String? {
        guard let words = element.string("AXValueDescription"), !words.isEmpty else { return nil }
        return words == "0" && !(placeholder ?? "").isEmpty ? nil : words
    }
    override var value: String? { shown ?? Phrases.blank }

    /// Chromium adds the field's name to each part's ("Day Date of birth"): that is said on entering the field.
    override var name: String {
        let own = super.name
        guard let field = WebDateField.field(of: element)?.string(kAXTitleAttribute), !field.isEmpty, own.hasSuffix(" " + field) else { return own }
        return String(own.dropLast(field.count + 1))
    }
}
