// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
import ApplicationServices
import TurnOverAX

/// What a web table says as the reading moves in it: its size on arrival, then the row as it changes (26 Nov 2026,
/// at Oliver's ask; TextEdit's and Word's tables already say the same, as NVDA does).
package enum WebTableNews {
    /// The decision, apart from the accessibility tree. `entering`: the reading is in a table the previous reading was
    /// not in. `rowChanged`: the same table, another row. `row`: the 1-based row number, when known. `rows` or
    /// `columns` of 0 or less is unknown. `tone`: play the table sound first. `words`: what to say, in order.
    package nonisolated static func words(entering: Bool, rowChanged: Bool, row: Int?, rows: Int, columns: Int,
                                          mode: ElementReport, coordinates: Bool) -> (tone: Bool, words: [String]) {
        guard mode != .off else { return (false, []) }
        var words: [String] = []
        if entering {
            if mode == .speech {
                words.append(rows > 0 && columns > 0 ? WordTableWords.size(rows: rows, columns: columns) : Role.table.displayString)
            }
            if coordinates, let row { words.append(Phrases.row(row)) }
            return (mode == .tone, words)
        }
        if rowChanged, coordinates, let row { words.append(Phrases.row(row)) }
        return (false, words)
    }

    /// Where this reading is against the last one. `lastInTable`: the last reading was in this table, nil when there is
    /// no last reading to go by (say all's first piece, the current line, find); `lastInRow`: it was in this row (true
    /// when this reading is in no row); `beginsHere`: the table's first line is in this reading. With no last reading
    /// the table is said only where it begins, where "table" always was: said on every line, say all gave the size
    /// before each cell (review, 26 Nov 2026).
    package nonisolated static func change(lastInTable: Bool?, lastInRow: Bool, beginsHere: Bool) -> (entering: Bool, rowChanged: Bool) {
        guard let lastInTable else { return (beginsHere, false) }
        return (!lastInTable, lastInTable && !lastInRow)
    }

    /// The table and the row an element chain (nearest first) is inside; the row is the nearest one below the table.
    static func tableAndRow(inChainNearestFirst chain: [AXUIElement]) -> (table: AXUIElement?, row: AXUIElement?) {
        var row: AXUIElement?
        for el in chain {
            let r = el.role
            if r == "AXRow", row == nil { row = el }
            if r == "AXTable" { return (el, row) }
            if r == "AXGrid" { return (nil, nil) }
        }
        return (nil, nil)
    }

    /// The row's 1-based number: its own AXIndex, else its first cell's row range.
    static func rowNumber(_ row: AXUIElement) -> Int? {
        if let n = (row.attr(kAXIndexAttribute) as? NSNumber)?.intValue { return n + 1 }
        for c in row.elements(kAXChildrenAttribute) where c.role == "AXCell" {
            return VoiceOverKeysPlugin.index(c, "AXRowIndexRange").map { $0 + 1 }
        }
        return nil
    }

    /// What VoiceOver says as the reading reaches a table: "table, 3 columns, 3 rows" (the owner, 15 Dec 2026).
    package nonisolated static func voiceOverSize(rows: Int, columns: Int) -> [String] {
        guard rows > 0, columns > 0 else { return [Role.table.displayString] }
        return [Role.table.displayString,
                columns == 1 ? String(localized: "1 column", comment: "A web page's table reached: its size") : String(localized: "\(String(columns)) columns", comment: "A web page's table reached: its size"),
                rows == 1 ? String(localized: "1 row", comment: "A web page's table reached: its size") : String(localized: "\(String(rows)) rows", comment: "A web page's table reached: its size")]
    }
    /// The same, for a table on a page.
    public static func voiceOverSize(of table: AXUIElement) -> String {
        voiceOverSize(rows: table.attributeValueCountResult(kAXRowsAttribute).value ?? 0,
                      columns: table.attributeValueCountResult(kAXColumnsAttribute).value ?? 0).joined(separator: ", ")
    }

    /// The cell's 1-based column: its own range, else its place in the row.
    static func columnNumber(_ cell: AXUIElement, row: AXUIElement?) -> Int? {
        if let n = VoiceOverKeysPlugin.index(cell, "AXColumnIndexRange") { return n + 1 }
        return row?.elements(kAXChildrenAttribute).filter { $0.role == "AXCell" }.firstIndex { $0.isSame(cell) }.map { $0 + 1 }
    }

    /// The words of the header cells over a cell's column, or beside its row (`range` names which): the page's own
    /// header cells only, and none for a cell that is one, as in NVDA.
    static func header(of cell: AXUIElement, in table: AXUIElement, headers: String, range: String) -> String? {
        let all = table.elements(headers)
        guard !all.isEmpty, !all.contains(where: { $0.isSame(cell) }), let at = VoiceOverKeysPlugin.index(cell, range) else { return nil }
        let words = all.filter { VoiceOverKeysPlugin.index($0, range) == at }.map { text(of: $0) }.filter { !$0.isEmpty }
        return words.isEmpty ? nil : words.joined(separator: " ")
    }
    private static func text(of el: AXUIElement, depth: Int = 0) -> String {
        if el.role == "AXStaticText" { return (el.string(kAXValueAttribute) ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }
        let inside = depth < 12 ? el.elements(kAXChildrenAttribute).map { text(of: $0, depth: depth + 1) }.filter { !$0.isEmpty }.joined(separator: " ") : ""
        return inside.isEmpty ? el.string(kAXTitleAttribute) ?? el.string(kAXDescriptionAttribute) ?? "" : inside
    }

    /// What a line of a browse mode table says of its place, before and after its words.
    struct CellNews { var tone = false; var before: [String] = []; var after: String? }

    /// NVDA's order (speech.getPropertiesSpeech, its source on 15 Dec 2026), also for JAWS keys: the row's header and
    /// number as the row changes, the column's as the column changes, then the cell: "row 2 Name column 1 Ana".
    /// VoiceOver's (the owner, 15 Dec 2026): "row 2 Name, Ana, column 1", each cell with its column; the row is not said
    /// right after the table's own start line. `sizeSaid`: the table's end line, just passed going up, said the table.
    static func cellNews(table: AXUIElement, row: AXUIElement?, cell: AXUIElement?, previousChain: [AXUIElement]?, beginsHere: Bool, sizeSaid: Bool) -> CellNews {
        let f = config.documentFormatting
        guard f.tables != .off else { return CellNews() }
        func was(_ e: AXUIElement?) -> Bool { e.map { e in previousChain?.contains { $0.isSame(e) } ?? false } ?? true }
        let (entering, rowChanged) = change(lastInTable: previousChain.map { _ in was(table) }, lastInRow: was(row), beginsHere: beginsHere)
        var out = CellNews()
        let newRow = entering || rowChanged
        if entering {
            out.tone = f.tables == .tone
            if f.tables == .speech, !sizeSaid {
                if f.rolesAfterText { out.before.append(voiceOverSize(of: table)) }
                else {
                    out.before += words(entering: true, rowChanged: false, row: nil,
                                        rows: table.attributeValueCountResult(kAXRowsAttribute).value ?? 0,
                                        columns: table.attributeValueCountResult(kAXColumnsAttribute).value ?? 0, mode: f.tables, coordinates: false).words
                }
            }
        }
        let rowWords = newRow && f.tableCellCoordinates ? row.flatMap { rowNumber($0) }.map { Phrases.row($0) } : nil
        // With no last reading to go by, only the table's first line says its place (change).
        guard let cell, newRow || (previousChain != nil && !was(cell)) else {
            if let rowWords { out.before.append(rowWords) }
            return out
        }
        let column = columnNumber(cell, row: row)
        let columnHeader = f.tableHeaders ? header(of: cell, in: table, headers: "AXColumnHeaderUIElements", range: "AXColumnIndexRange") : nil
        let columnWords = f.tableCellCoordinates ? column.map { Phrases.column($0) } : nil
        let rowHeader = newRow && f.tableHeaders ? header(of: cell, in: table, headers: "AXRowHeaderUIElements", range: "AXRowIndexRange") : nil
        if f.rolesAfterText {
            let fromStartLine = !entering && !(previousChain?.contains { $0.role == "AXRow" } ?? false)
            let number = fromStartLine ? nil : rowWords
            // VoiceOver leaves the row's header out; the owner takes that for a bug, so it is said here: "row 3 Dan, City, Iasi".
            if let rowHeader {
                out.before.append([number, rowHeader].compactMap { $0 }.joined(separator: " "))
                if let columnHeader { out.before.append(columnHeader) }
            } else {
                let lead = [number, columnHeader].compactMap { $0 }.joined(separator: " ")
                if !lead.isEmpty { out.before.append(lead) }
            }
            out.after = columnWords
            return out
        }
        if let rowHeader { out.before.append(rowHeader) }
        if let rowWords { out.before.append(rowWords) }
        let last = previousChain?.last { $0.role == "AXCell" }
        if entering || last == nil || column == nil || last.flatMap({ columnNumber($0, row: $0.element(kAXParentAttribute)) }) != column {
            out.before += [columnHeader, columnWords].compactMap { $0 }
        }
        return out
    }

    /// For one reading: asks the tree only for what the decision needs, and adds nothing to the chain itself.
    static func news(table: AXUIElement?, row: AXUIElement?, previousChain: [AXUIElement]?, beginsHere: Bool) -> (tone: Bool, words: [String]) {
        guard let table else { return (false, []) }
        let f = config.documentFormatting
        guard f.tables != .off else { return (false, []) }
        func was(_ e: AXUIElement) -> Bool? { previousChain.map { chain in chain.contains { $0.isSame(e) } } }
        let (entering, rowChanged) = change(lastInTable: was(table), lastInRow: row.flatMap(was) ?? true, beginsHere: beginsHere)
        guard entering || rowChanged else { return (false, []) }
        let number = f.tableCellCoordinates ? row.flatMap { rowNumber($0) } : nil
        // Counted, not fetched: a long table's rows are not copied over just to be counted.
        let size = entering && f.tables == .speech
        let rows = size ? table.attributeValueCountResult(kAXRowsAttribute).value ?? 0 : 0
        let columns = size ? table.attributeValueCountResult(kAXColumnsAttribute).value ?? 0 : 0
        return words(entering: entering, rowChanged: rowChanged, row: number, rows: rows, columns: columns,
                     mode: f.tables, coordinates: f.tableCellCoordinates)
    }
}
