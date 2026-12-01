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
        /// "numerator", "cell 1 2" (row, column), "item 2 3" (the second of three), "line 1".
        package let kind: String
        package let start: Int
        package let end: Int
        package init(kind: String, start: Int, end: Int) { self.kind = kind; self.start = start; self.end = end }
    }
    package struct Structure: Equatable, Sendable {
        package let kind: String
        /// The operator of an integral or sum, the opening character of brackets, as a code point.
        package let detail: Int?
        package let start: Int
        package let end: Int
        package let parts: [Part]
        package init(kind: String, detail: Int? = nil, start: Int, end: Int, parts: [Part]) {
            self.kind = kind; self.detail = detail; self.start = start; self.end = end; self.parts = parts
        }
    }
    package let start: Int
    package let end: Int
    /// The equation's text as UTF-16 units from `start`, one for each caret position; 13 marks a structure's boundary.
    package let text: [UInt16]
    /// The text as Word gave it, to tell whether the equation changed.
    package let source: String
    /// Every structure, nested ones too, outermost first.
    package let structures: [Structure]

    /// An empty part (a square root's hidden index) holds a caret position but no character in Word's text: the
    /// radical at 18-25 gave 6 units, its index 19:19 missing, and every character after it came one early (1 Dec
    /// 2026). A boundary mark goes in at each empty part, while the text is short of the range.
    package init(start: Int, end: Int, text: String, structures: [Structure]) {
        self.start = start; self.end = end; self.source = text; self.structures = structures
        var units = Array(text.utf16)
        let empty = Set(structures.flatMap(\.parts).filter { $0.start == $0.end }.map(\.start)).sorted()
        for p in empty where units.count < end - start {
            let i = p - start
            if i >= 0, i <= units.count { units.insert(13, at: i) }
        }
        self.text = units
    }

    /// The equation's structures from the structure script's lines: "kind[#code]|start|end|part:start:end,…". The
    /// first line, "equation|start|end", names the equation described and is no structure.
    package static func structures(from lines: String) -> [Structure] {
        lines.split(whereSeparator: \.isNewline).compactMap { line in
            let f = line.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
            guard f.count >= 3, f[0] != "equation", let s = Int(f[1]), let e = Int(f[2]) else { return nil }   // the header
            let parts: [Part] = f.count > 3 ? f[3].split(separator: ",").compactMap { p in
                let x = p.split(separator: ":").map(String.init)
                guard x.count == 3, let a = Int(x[1]), let b = Int(x[2]) else { return nil }
                return Part(kind: x[0], start: a, end: b)
            } : []
            let type = f[0].split(separator: "#", maxSplits: 1).map(String.init)
            return Structure(kind: kind(ofFunctionType: type[0]), detail: type.count > 1 ? Int(type[1]) : nil, start: s, end: e, parts: parts)
        }
    }

    /// Word's function type ("math fraction type") as the structure's kind ("fraction").
    package static func kind(ofFunctionType t: String) -> String {
        var k = t.lowercased().trimmingCharacters(in: .whitespaces)
        if k.hasPrefix("math ") { k.removeFirst(5) }
        if k.hasSuffix(" type") { k.removeLast(5) }
        return k
    }

    /// Where an arrow left the caret. Word keeps two places at each end of an equation, at one index: inside it and
    /// outside it. Right at the end of an equation goes out of it, Left there comes back in, and the same at its start;
    /// the index does not change (Word 16.115.2, 1 Dec 2026), so an unmoved caret at an end is no edge. Typing in the
    /// place after an equation writes after it.
    package enum Place: Equatable { case inside, before, after, edge }

    /// `previous` is the caret before the arrow; `wasInside` whether it was in the equation then, nil if unknown.
    package func place(caret c: Int, previous p: Int?, wasInside: Bool?, forward: Bool) -> Place {
        guard end > start else { return p == c ? .edge : .inside }
        if c == start {
            if forward, let p, p < start { return .before }
            if !forward, let p, p > start { return .inside }
            guard p == c else { return .inside }
            if forward { return wasInside == true ? .edge : .inside }
            return wasInside == false ? .edge : .before
        }
        if c == end {
            if !forward, let p, p > end { return .after }
            if forward, let p, p < end { return .inside }
            guard p == c else { return .inside }
            if forward { return wasInside == false ? .edge : .after }
            return wasInside == true ? .edge : .inside
        }
        return p == c ? .edge : .inside
    }

    /// "before equation", "after equation": the places outside an equation's ends.
    package static func name(of place: Place) -> String? {
        switch place {
        case .before: return String(localized: "before equation", comment: "The caret is just before a Word equation, outside it: typing there writes before it")
        case .after: return String(localized: "after equation", comment: "The caret is just after a Word equation, outside it: typing there writes after it")
        case .inside, .edge: return nil
        }
    }

    /// What to say with the caret at `caret`: the parts it leaves (innermost first), the structures and parts it
    /// enters (outermost first), then the character after it. A part's words are Word's own on Windows, which
    /// Narrator says: "start base, r", "end base" (Microsoft 365 Insider blog, 30 Jan 2026). Nothing to name and no character: a bare boundary.
    /// Outermost is the script's order (each structure, then its parts, nested structures after): a fraction in an
    /// exponent has the exponent's very range (98-105 both, e to the a over b: 1 Dec 2026), so sizes cannot order them.
    package func describe(caret: Int) -> (words: [String], character: Character?) {
        if caret >= end { return ([Self.name(endOf: "equation")], nil) }
        var entering: [String] = [], leaving: [String] = []
        if caret == start { entering.append(Self.start(of: Self.name(of: "equation"))) }
        for st in structures {
            if st.start == caret, let n = Self.name(of: st) { entering.append(n) }   // before its first part
            for part in st.parts where part.end > part.start {   // an empty part (a hidden root index) is never reached
                let n = Self.name(of: part.kind)
                guard !n.isEmpty else { continue }
                if part.start == caret { entering.append(Self.start(of: n)) }
                if part.end == caret { leaving.append(Self.name(endOf: part.kind)) }
            }
            // Brackets with one item name no item: the end of that item is the end of the brackets. Silence came
            // there, the caret before the closing parenthesis of (a+b) (1 Dec 2026).
            if st.parts.count == 1, let only = st.parts.first, only.end == caret, Self.name(of: only.kind).isEmpty,
               let n = Self.name(of: st) { leaving.append(Self.end(of: n)) }
        }
        return (leaving.reversed() + entering, character(at: caret))
    }

    /// The character after the caret, or nil on a boundary. Word's maths letters (𝑥, U+1D465) are read as letters.
    package func character(at caret: Int) -> Character? {
        let i = caret - start
        guard i >= 0, i < text.count, text[i] != 13 else { return nil }
        let units = UTF16.isLeadSurrogate(text[i]) && i + 1 < text.count ? [text[i], text[i + 1]] : [text[i]]
        guard let c = String(decoding: units, as: UTF16.self).precomposedStringWithCompatibilityMapping.first else { return nil }
        return c
    }

    /// A structure's words: "fraction", "integral", "parentheses". nil for plain text, which has no name.
    package static func name(of st: Structure) -> String? {
        switch st.kind {
        case "text", "normal text", "literal text": return nil
        case "nary operator":
            switch st.detail {
            case 0x222B: return String(localized: "integral", comment: "A Word equation's structure, as the caret reaches it")
            case 0x222C: return String(localized: "double integral", comment: "A Word equation's structure, as the caret reaches it")
            case 0x222D: return String(localized: "triple integral", comment: "A Word equation's structure, as the caret reaches it")
            case 0x222E: return String(localized: "contour integral", comment: "A Word equation's structure, as the caret reaches it")
            case 0x2211: return String(localized: "sum", comment: "A Word equation's structure, as the caret reaches it")
            case 0x220F: return String(localized: "product", comment: "A Word equation's structure, as the caret reaches it")
            case 0x22C3: return String(localized: "union", comment: "A Word equation's structure, as the caret reaches it")
            case 0x22C2: return String(localized: "intersection", comment: "A Word equation's structure, as the caret reaches it")
            default: return String(localized: "large operator", comment: "A Word equation's structure, as the caret reaches it")
            }
        case "delimiters":
            switch st.detail {
            case 0x5B: return String(localized: "square brackets", comment: "A Word equation's structure, as the caret reaches it")
            case 0x7B: return String(localized: "braces", comment: "A Word equation's structure, as the caret reaches it")
            case 0x7C: return String(localized: "absolute value", comment: "A Word equation's structure, as the caret reaches it")
            case 0x2016: return String(localized: "norm", comment: "A Word equation's structure, as the caret reaches it")
            default: return String(localized: "parentheses", comment: "A Word equation's structure, as the caret reaches it")
            }
        // Word's "lower limit" structure is lim with n→∞ under it; its parts are the base and the limit.
        case "lower limit", "upper limit": return name(of: "limit")
        default: return name(of: st.kind)
        }
    }

    /// The words for a structure or part kind.
    package static func name(of kind: String) -> String {
        let words = kind.split(separator: " ").map(String.init)
        // "cell 1 2", "item 2 3", "line 1": numbered parts.
        if words.count == 3, words[0] == "cell", let r = Int(words[1]), let c = Int(words[2]) {
            return String(localized: "row \(r) column \(c)", comment: "A cell of a matrix in a Word equation, as the caret enters it")
        }
        if words.count == 3, words[0] == "item", let k = Int(words[1]), let n = Int(words[2]) {
            return n > 1 ? String(localized: "item \(k) of \(n)", comment: "One of the items inside brackets in a Word equation, as the caret enters it") : ""
        }
        if words.count == 2, words[0] == "line", let k = Int(words[1]) {
            return String(localized: "line \(k)", comment: "A line of an equation array in a Word equation, as the caret enters it")
        }
        switch kind {
        case "fraction": return String(localized: "fraction", comment: "A Word equation's structure, as the caret reaches it")
        case "numerator": return String(localized: "numerator", comment: "A part of a fraction in a Word equation, as the caret enters it")
        case "denominator": return String(localized: "denominator", comment: "A part of a fraction in a Word equation, as the caret enters it")
        case "base": return String(localized: "base", comment: "The part of a Word equation that carries a superscript or subscript, as the caret enters it")
        case "superscript": return String(localized: "superscript", comment: "A superscript in a Word equation, as the caret enters it")
        case "subscript": return String(localized: "subscript", comment: "A subscript in a Word equation, as the caret enters it")
        case "sub superscript": return String(localized: "subscript and superscript", comment: "A Word equation's structure, as the caret reaches it")
        case "left sub superscript": return String(localized: "left subscript and superscript", comment: "A Word equation's structure, as the caret reaches it")
        case "radical": return String(localized: "root", comment: "A Word equation's structure, as the caret reaches it")
        case "degree": return String(localized: "root index", comment: "The index of a root in a Word equation (the 3 of a cube root), as the caret enters it")
        case "radicand": return String(localized: "under the root", comment: "What a root in a Word equation is taken of, as the caret enters it")
        case "lower limit": return String(localized: "lower limit", comment: "A part of an integral, sum or limit in a Word equation, as the caret enters it")
        case "upper limit": return String(localized: "upper limit", comment: "A part of an integral, sum or limit in a Word equation, as the caret enters it")
        case "limit": return String(localized: "limit", comment: "A part of a limit in a Word equation (the n→∞ under lim), as the caret enters it")
        case "operand": return String(localized: "body", comment: "What an integral or sum in a Word equation applies to, as the caret enters it")
        case "function apply": return String(localized: "function", comment: "A Word equation's structure (sin x), as the caret reaches it")
        case "function name": return String(localized: "function name", comment: "The name of a function (sin) in a Word equation, as the caret enters it")
        case "argument": return String(localized: "argument", comment: "What a function (sin) in a Word equation applies to, as the caret enters it")
        case "matrix": return String(localized: "matrix", comment: "A Word equation's structure, as the caret reaches it")
        case "equation array": return String(localized: "equation array", comment: "A Word equation's structure, as the caret reaches it")
        case "accent": return String(localized: "accent", comment: "A Word equation's structure, as the caret reaches it")
        case "function bar": return String(localized: "bar", comment: "A Word equation's structure (an overbar), as the caret reaches it")
        case "box", "boxed formula": return String(localized: "box", comment: "A Word equation's structure, as the caret reaches it")
        case "stretch stack": return String(localized: "group character", comment: "A Word equation's structure (a brace under text), as the caret reaches it")
        case "phantom": return String(localized: "phantom", comment: "A Word equation's structure, as the caret reaches it")
        case "equation": return String(localized: "equation", comment: "Before a Word equation's words as a line is read")
        default: return kind
        }
    }
    /// "end numerator", as the caret reaches the end of a part.
    package static func name(endOf kind: String) -> String { end(of: name(of: kind)) }
    private static func end(of name: String) -> String {
        String(localized: "end \(name)", comment: "The caret reached the end of a part of a Word equation, as Word says it: %@ is the part")
    }
    /// "start numerator", as the caret enters a part.
    private static func start(of name: String) -> String {
        String(localized: "start \(name)", comment: "The caret entered a part of a Word equation, as Word says it: %@ is the part")
    }
}
