// SPDX-License-Identifier: GPL-3.0-or-later
// Browse mode: boundary stops by character and word, in VoiceOver's order.
//
// Crossing into or out of a heading, a link, a control, a quote, a list or a landmark is a press of its own ("heading
// level 2", "end of link"), one boundary a press: two links side by side are "end of link", then "link" (the owner, 10
// Dec 2026). The next press reads the character or word. A boundary says the same words in both directions, and the
// stops sit between two characters: the press the other way says the stop before, or the character on that side. A
// list's own start and end lines ("list with 3 items", "end of list") are real lines, landed on whole (the owner, 8 and
// 9 Dec 2026).
// A table's cell is a stop by character: it says the cell reached, either way ("row 3 Name, column 1"), not the one left.
// By word the cell is said with its first word, as by line: most cells are one word. A cell read from a link or a control
// is a stop of its own first, or "link" would be all that tells of it (the owner, 15 Dec 2026).
// NVDA and JAWS keys say the boundary with the character instead (BufferTextInfo).
import Foundation
import ApplicationServices
import TurnOverAX

/// One boundary stop: where the position was, which way the press went, the state on either side, what it said, and the
/// stop before it at the same place, so the press back from here says that one again.
final class BoundaryStop {
    let position: Int
    let direction: Int
    let chainBefore: [AXUIElement]
    let chainAfter: [AXUIElement]
    let quoteBefore: Int
    let words: [String]
    let tones: [() -> Void]
    let previous: BoundaryStop?
    /// Where the press would have landed, for a table's cell: the cell said is the one the reading is now in.
    let cellReached: Int?
    init(position: Int, direction: Int, chainBefore: [AXUIElement], chainAfter: [AXUIElement], quoteBefore: Int,
         words: [String], tones: [() -> Void], previous: BoundaryStop?, cellReached: Int? = nil) {
        self.position = position; self.direction = direction; self.chainBefore = chainBefore; self.chainAfter = chainAfter
        self.quoteBefore = quoteBefore; self.words = words; self.tones = tones; self.previous = previous
        self.cellReached = cellReached
    }

    func speak() {
        Speech.cancel()
        tones.forEach { $0() }
        if !words.isEmpty { Speech.speakItem(words.map { Speech.ui($0) }.joined(separator: ", ")) }
    }
}

extension BrowseModeDocument {
    func boundaryStopsApply(_ unit: TextUnit) -> Bool {
        (unit == .character || unit == .word) && config.documentFormatting.rolesAfterText
    }

    /// On a list's or a table's own start or end line, which is said whole: its words are not on the page to be spelled.
    var onBoundaryLine: Bool { buffer.lineIndex(at: position).map { buffer.lines[$0].boundary != nil } ?? false }

    /// The cell said last, when its stop was the last press: the start and end of the line are that cell's, not those of
    /// the cell the position is still in (the owner, 15 Dec 2026).
    func enterCellReached() {
        if let st = lastBoundaryStop, let cell = st.cellReached, st.position == position, Self.same(st.chainAfter, lastChain) { position = cell }
        lastBoundaryStop = nil
    }

    /// Before moving: the press back from a stop says the stop before it at the same place, or, with none, reads the
    /// character on that side; a list's own line is passed whole. Returns true when the press was handled; otherwise
    /// `moved` is set when it stepped over a list line.
    func boundaryPressBeforeMove(_ unit: TextUnit, _ direction: Int, info: TextInfo, moved: inout Int?) -> Bool {
        let last = lastBoundaryStop
        lastBoundaryStop = nil
        boundaryPrior = nil
        guard boundaryStopsApply(unit) else { return false }
        if let st = last, st.position == position, Self.same(st.chainAfter, lastChain) {
            if direction == -st.direction {
                lastChain = st.chainBefore
                BufferTextInfo.lastQuoteLevel = st.quoteBefore
                if let p = st.previous {
                    lastBoundaryStop = p
                    p.speak()
                } else {
                    announcePageIfChanged()
                    speakUnit(onBoundaryLine ? .line : unit, caretMoved: true, byMove: true)
                }
                return true
            }
            boundaryPrior = st
        }
        if let j = buffer.lineIndex(at: position), buffer.lines[j].boundary != nil {
            let l = buffer.lines[j]
            var to = direction > 0 ? l.endWithBreak : l.start - 1
            // Back past TurnOver's own break too, which is not on the page: by word it was read "blank" (15 Dec 2026).
            while direction < 0, to >= 0, buffer.isOwnBreak(at: to) { to -= 1 }
            if to >= 0, to < buffer.text.length {
                info.start = to; info.end = to; moved = direction
                if direction < 0 { info.expand(unit); info.collapse() }
            } else { moved = 0 }
        }
        return false
    }

    /// After moving to `offset`: true when a boundary was crossed and said, the position left where it was. One press
    /// crosses one boundary: two links side by side are "end of link", then "link", then the first character.
    func boundaryStop(at offset: Int, unit: TextUnit, direction: Int) -> Bool {
        guard boundaryStopsApply(unit), !SayAll.resuming else { return false }
        if let j = buffer.lineIndex(at: offset), buffer.lines[j].boundary != nil {
            position = buffer.lines[j].start
            announcePageIfChanged()
            speakUnit(.line, caretMoved: true, byMove: true)
            return true
        }
        guard var (target, quoteTarget) = boundaryState(at: offset, unit: unit) else { return false }
        func ofTable(_ el: AXUIElement) -> Bool { ["AXTable", "AXRow", "AXCell"].contains(el.role) && !saysBoundary(el) }
        // By word a cell not read yet stays out of the chain, so its first word says it (WebTableNews.cellNews).
        // The row and cell left stay in it until then: they tell another row from the table's own start line.
        // Read from a link or a control, the cell is a stop of its own before it.
        let intoPart = target.contains { !ofTable($0) && !Self.has(lastChain, $0) && saysBoundary($0) }
            && target.last { $0.role == "AXTable" }.map { Self.has(lastChain, $0) } ?? false
        if unit == .word, !intoPart {
            let table = target.last { $0.role == "AXTable" }
            target.removeAll { ofTable($0) && !Self.has(lastChain, $0) }
            if let table, Self.has(lastChain, table) { target += lastChain.filter { ofTable($0) && !Self.has(target, $0) } }
        }
        let old = lastChain, quoteNow = BufferTextInfo.lastQuoteLevel, forward = direction > 0
        let leaving = old.filter { !Self.has(target, $0) }, entering = target.filter { !Self.has(old, $0) }
        // Innermost first out, outermost first in; a quote (Chrome and WebKit give the text its AXBlockQuoteLevel, not a
        // container) holds what is in it. Forward, what is left says its end and what is entered its start; back, the
        // same boundaries crossed the other way say the same words: back out through a start its start, back in through
        // an end "end of …".
        enum Step { case leave(AXUIElement), quote, enter(AXUIElement) }
        // What is in a cell is left before the cell.
        var steps: [Step] = (leaving.reversed().filter { !ofTable($0) } + leaving.reversed().filter(ofTable)).map { .leave($0) }
        if quoteTarget < quoteNow { steps.append(.quote) }
        if quoteTarget > quoteNow { steps.append(.quote) }
        // The cell first, then what is in it.
        steps += (entering.filter(ofTable) + entering.filter { !ofTable($0) }).map { .enter($0) }
        var chain = old, quote = quoteNow, entered: [AXUIElement] = []
        for step in steps {
            let quoteBefore = quote
            var reached: Int?
            var words: [String] = [], tones: [() -> Void] = []
            func element(_ el: AXUIElement, start: Bool) {
                guard saysBoundary(el) else { return }
                let (mode, tone) = WebTextInfo.reporting(for: el)
                switch mode {
                case .speech:
                    if let w = start ? WebTextInfo.describe(el, forEntering: true) : WebTextInfo.describeLeaving(el, byCharacter: true) { words.append(w) }
                case .tone: if start, let tone { tones.append(tone) }
                case .off: break
                }
            }
            switch step {
            case .leave(let el):
                chain.removeAll { $0.isSame(el) }
                element(el, start: !forward)
            case .enter(let el):
                entered.append(el)
                chain = target.filter { Self.has(old, $0) || Self.has(entered, $0) }
                if el.role == "AXCell", let table = target.last(where: { $0.role == "AXTable" }) {
                    let news = WebTableNews.cellNews(table: table, row: target.last { $0.role == "AXRow" }, cell: el,
                                                     previousChain: old, beginsHere: false, sizeSaid: true)
                    words += news.before + (news.after.map { [$0] } ?? [])
                    reached = offset
                } else { element(el, start: forward) }
            case .quote:
                let deeper = quoteTarget > quote, inward = deeper == forward
                quote = quoteTarget
                switch config.documentFormatting.blockQuotes {
                case .speech:
                    words.append(inward ? String(localized: "quote level \(String(max(quote, quoteBefore)))", comment: "How deep a quote is in a Mail message")
                                        : String(localized: "end of quote", comment: "VoiceOver's words as the caret leaves a quote"))
                case .tone: if inward { tones.append { Tones.blockQuote() } }
                case .off: break
                }
            }
            guard !words.isEmpty || !tones.isEmpty else { continue }
            // By word forward the stop is where the boundary is, after the last character before the next word, not
            // at the start of the word left: by character on from here reads what is past it (the owner, 10 Dec 2026).
            if unit == .word, forward { position = lastCharacter(before: offset, after: position) }
            // Before this stop everything was as the press found it, a row and cell left without a word included: the press
            // back says the stop before, not those again (15 Dec 2026: "row 2 Site link e" for "end of link").
            let prior = boundaryPrior.flatMap { $0.direction == direction && Self.same($0.chainAfter, old) ? $0 : nil }
            let stop = BoundaryStop(position: position, direction: direction, chainBefore: old, chainAfter: chain,
                                    quoteBefore: quoteNow, words: words, tones: tones, previous: prior, cellReached: reached)
            lastBoundaryStop = stop
            boundaryPrior = nil
            lastChain = chain
            BufferTextInfo.lastQuoteLevel = quote
            stop.speak()
            return true
        }
        lastChain = target
        BufferTextInfo.lastQuoteLevel = quoteTarget
        return false
    }

    /// The last character before `offset` that is not white space, no earlier than `floor`.
    private func lastCharacter(before offset: Int, after floor: Int) -> Int {
        let text = buffer.text
        var i = offset
        while i > floor {
            let r = text.rangeOfComposedCharacterSequence(at: i - 1)
            i = r.location
            if !text.substring(with: r).allSatisfy(\.isWhitespace) { return i }
        }
        return floor
    }

    /// The elements and quote level at `offset`, as a reading there sees them (a line's break is outside what ends with
    /// its line, BufferTextInfo).
    private func boundaryState(at offset: Int, unit: TextUnit) -> ([AXUIElement], Int)? {
        guard let probe = makeTextInfo(.bookmark(Bookmark(start: offset, end: offset))) as? BufferTextInfo else { return nil }
        probe.expand(unit)
        probe.previousChain = lastChain; probe.readingUnit = unit
        let kept = BufferTextInfo.lastQuoteLevel
        _ = probe.controlFieldSpeech()
        BufferTextInfo.lastQuoteLevel = kept
        return (probe.chain, (unit == .character ? probe.quoteLevelHere(at: offset) : probe.quoteLevel(at: offset)) ?? 0)
    }

    /// The page itself and a table's rows and cells are no boundaries; a list or a table with its own start and end lines
    /// says itself there.
    private func saysBoundary(_ el: AXUIElement) -> Bool {
        guard !el.isSame(buffer.webArea), !["AXRow", "AXCell"].contains(el.role) else { return false }
        return !(["AXList", "AXTable"].contains(el.role) && buffer.lines.contains { $0.boundary?.isSame(el) ?? false })
    }

    private static func has(_ chain: [AXUIElement], _ el: AXUIElement) -> Bool { chain.contains { $0.isSame(el) } }
    private static func same(_ a: [AXUIElement], _ b: [AXUIElement]) -> Bool { a.count == b.count && zip(a, b).allSatisfy { $0.isSame($1) } }
}
