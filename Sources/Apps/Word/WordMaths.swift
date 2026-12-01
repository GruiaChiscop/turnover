// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

/// Word's equations as its text reports them. Word 16.115.2 (macOS 27.2, 1 Dec 2026) gives an equation's text as its
/// own maths speech ("cap A. to the 2") and marks that text with an AXAnnotation labelled "Maths". TurnOver read the
/// annotation after the line, so every equation was said twice: "cap A. to the 2, Maths: cap A. to the 2".
/// The mark says only that the words are an equation, so it is said once, as "equation", before them.
package enum WordMaths {
    /// Word's label for an equation's text. "Maths" was measured (English UI, British spelling); "Math" is assumed
    /// for the US spelling. Another UI language gives another label, and that is still read as before.
    package static func isMathsLabel(_ label: String) -> Bool {
        let l = label.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return l == "maths" || l == "math"
    }

    /// The annotations to read after a line: Word's maths mark left out (its words are the line itself).
    package static func lineAnnotations(_ marks: [(label: String, text: String)]) -> [(label: String, text: String)] {
        marks.filter { !isMathsLabel($0.label) }
    }

    /// The annotation labels of a range, split into the equation mark and the rest (grammar and the like).
    package static func split(labels: [String]) -> (isEquation: Bool, others: [String]) {
        (labels.contains(where: isMathsLabel), labels.filter { !isMathsLabel($0) })
    }

    /// The caret is in an equation's range, or just after it (Word keeps the accessibility caret at its end).
    package static func touches(caret: Int, ranges: [NSRange]) -> Bool {
        ranges.contains { caret >= $0.location && caret <= $0.location + $0.length }
    }

    /// Said before an equation's words in the page; not inside the equation's own text area, whose name says it.
    package static func equationPrefix(areaDescription: String?) -> String? {
        areaDescription == "Equation" ? nil : String(localized: "equation", comment: "Before a Word equation's words as a line is read")
    }
}

/// An equation's shape as Word's AppleScript reports it, for saying where the caret is inside it.
///
/// Inside an equation Word keeps the accessibility caret at the equation's end whatever the arrows do (Word 16.115.2,
/// 1 Dec 2026), but AppleScript's `selection start` moves one step per arrow, and the equation's math functions give
/// each structure and part as a range in the same positions. "A² + x/y": superscript 0-6 (base 1-3, superscript 4-5),
/// text 6-7, fraction 7-14 (numerator 8-10, denominator 11-13). Positions count UTF-16 units of the equation's text,
/// in which every structure boundary is a character 13.
nonisolated package struct WordEquation: Equatable, Sendable {
    package struct Part: Equatable, Sendable {
        package let kind: String
        package let start: Int
        package let end: Int
        package init(kind: String, start: Int, end: Int) { self.kind = kind; self.start = start; self.end = end }
    }
    package struct Structure: Equatable, Sendable {
        package let kind: String
        package let start: Int
        package let end: Int
        package let parts: [Part]
        package init(kind: String, start: Int, end: Int, parts: [Part]) { self.kind = kind; self.start = start; self.end = end; self.parts = parts }
    }
    package let start: Int
    package let end: Int
    /// The equation's text from Word, as UTF-16 units from `start`; 13 marks a structure's boundary.
    package let text: [UInt16]
    package let structures: [Structure]

    package init(start: Int, end: Int, text: String, structures: [Structure]) {
        self.start = start; self.end = end; self.text = Array(text.utf16); self.structures = structures
    }

    /// The equation's structures from the structure script's lines: "kind|start|end|part:start:end,part:start:end".
    package static func structures(from lines: String) -> [Structure] {
        lines.split(whereSeparator: \.isNewline).compactMap { line in
            let f = line.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
            guard f.count >= 3, let s = Int(f[1]), let e = Int(f[2]) else { return nil }
            let parts: [Part] = f.count > 3 ? f[3].split(separator: ",").compactMap { p in
                let x = p.split(separator: ":").map(String.init)
                guard x.count == 3, let a = Int(x[1]), let b = Int(x[2]) else { return nil }
                return Part(kind: x[0], start: a, end: b)
            } : []
            return Structure(kind: kind(ofFunctionType: f[0]), start: s, end: e, parts: parts)
        }
    }

    /// Word's function type ("math fraction type") as the structure's kind ("fraction").
    package static func kind(ofFunctionType t: String) -> String {
        var k = t.lowercased().trimmingCharacters(in: .whitespaces)
        if k.hasPrefix("math ") { k.removeFirst(5) }
        if k.hasSuffix(" type") { k.removeLast(5) }
        return k
    }

    /// What to say with the caret at `caret`: the structure or part it has reached, then the character after it.
    /// Empty words and no character on a boundary that has nothing to name.
    package func describe(caret: Int) -> (words: [String], character: Character?) {
        if caret >= end { return ([Self.name(endOf: "equation")], nil) }
        var words: [String] = []
        let structure = structures.first { $0.start <= caret && caret < $0.end }
        if let st = structure, let part = st.parts.first(where: { $0.start <= caret && caret <= $0.end }) {
            if caret == part.start { words.append(Self.name(of: part.kind)) }
            if caret == part.end { words.append(Self.name(endOf: part.kind)) }
        } else if let st = structure, caret == st.start, st.kind != "text", st.kind != "normal text", st.kind != "literal text" {
            words.append(Self.name(of: st.kind))
        }
        return (words, character(at: caret))
    }

    /// The character after the caret, or nil on a boundary. Word's maths letters (𝑥, U+1D465) are read as letters.
    package func character(at caret: Int) -> Character? {
        let i = caret - start
        guard i >= 0, i < text.count, text[i] != 13 else { return nil }
        let units = UTF16.isLeadSurrogate(text[i]) && i + 1 < text.count ? [text[i], text[i + 1]] : [text[i]]
        guard let c = String(decoding: units, as: UTF16.self).precomposedStringWithCompatibilityMapping.first else { return nil }
        return c
    }

    /// The words for a structure or part kind.
    package static func name(of kind: String) -> String {
        switch kind {
        case "fraction": String(localized: "fraction", comment: "A Word equation's structure, as the caret reaches it")
        case "numerator": String(localized: "numerator", comment: "A part of a fraction in a Word equation, as the caret enters it")
        case "denominator": String(localized: "denominator", comment: "A part of a fraction in a Word equation, as the caret enters it")
        case "base": String(localized: "base", comment: "The part of a Word equation that carries a superscript or subscript, as the caret enters it")
        case "superscript": String(localized: "superscript", comment: "A superscript in a Word equation, as the caret enters it")
        case "subscript": String(localized: "subscript", comment: "A subscript in a Word equation, as the caret enters it")
        case "sub superscript": String(localized: "subscript and superscript", comment: "A Word equation's structure, as the caret reaches it")
        case "equation": String(localized: "equation", comment: "Before a Word equation's words as a line is read")
        default: kind
        }
    }
    /// "end of numerator", as the caret reaches the end of a part.
    package static func name(endOf kind: String) -> String {
        String(localized: "end of \(name(of: kind))", comment: "The caret reached the end of a part of a Word equation: %@ is the part")
    }
}
