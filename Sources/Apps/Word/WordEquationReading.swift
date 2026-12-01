// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

/// Left and Right inside a Word equation. Word keeps the accessibility caret at the equation's end there (16.115.2,
/// 1 Dec 2026), so TurnOver heard nothing, or "blank", as the caret moved. Word's AppleScript knows where the caret
/// is and how the equation is built (WordEquation): after each arrow, TurnOver asks it and says the structure or part
/// reached and the character after the caret.
final class WordEquationReader {
    private let script: WordScript
    /// The last equation read and its words in the page then (WordTextInfo.equationMark): the same words, the same
    /// equation, so only the caret need be asked. Read and written on Word's script queue.
    private let cache = Locked(WordEquationCache())
    /// Where the caret was after the last arrow in an equation: the same place again is an edge.
    private var lastCaret: Int?
    /// Whether the caret was inside the equation after the last arrow: at its ends, Word has a place inside and one
    /// outside at the same index (WordEquation.place). nil when unknown.
    private var lastInside: Bool?
    /// Only the newest arrow's answer is spoken: a key pressed while Word answered makes the older one stale. Read
    /// on Word's script queue too, where a stale request is dropped before it asks Word anything.
    private let generation = Locked(0)

    init(script: WordScript) { self.script = script }

    enum Outcome { case spoken, edge, outside }

    /// Send the arrow, ask Word and say where the caret is. `outside` when the caret is not in an equation (it left
    /// it, or Word did not answer); the caller reads the move as usual then. With no caret known from the last
    /// arrow, Word's caret is read first and the key sent after it, so the answer can be told from the old place.
    func arrow(forward: Bool, mark: String?, send: @escaping @MainActor () -> Void, _ done: @escaping @MainActor (Outcome) -> Void) {
        generation.value += 1
        let mine = generation.value
        let latest = generation
        let current: @Sendable () -> Bool = { latest.value == mine }
        if let last = lastCaret {
            send()
            ask(forward: forward, previous: last, wasInside: lastInside, mark: mark, current: current, done)
            return
        }
        script.selectionStart { [weak self] before in
            send()
            guard let self, current() else { return }
            self.ask(forward: forward, previous: before, wasInside: nil, mark: mark, current: current, done)
        }
    }

    private func ask(forward: Bool, previous: Int?, wasInside: Bool?, mark: String?, current: @escaping @Sendable () -> Bool, _ done: @escaping @MainActor (Outcome) -> Void) {
        script.equationAtCaret(cache: cache, mark: mark, previous: previous, current: current) { [weak self] answer in
            guard let self else { return }
            guard current() else { return }
            guard let answer, let eq = answer.equation, answer.caret >= eq.start, answer.caret <= eq.end else {
                self.lastCaret = nil; self.lastInside = nil
                done(.outside)
                return
            }
            let place = eq.place(caret: answer.caret, previous: previous, wasInside: wasInside, forward: forward)
            self.lastCaret = answer.caret
            if place == .edge { done(.edge); return }
            self.lastInside = place == .inside
            if let outside = WordEquation.name(of: place) {
                Log.io("Word: equation caret \(answer.caret) outside \(eq.start)-\(eq.end)")
                Speech.speakMessage(outside)
                done(.spoken)
                return
            }
            let d = eq.describe(caret: answer.caret)
            let words = d.words + (d.character.map { [Symbols.name(of: $0)] } ?? [])
            Log.io("Word: equation caret \(answer.caret) in \(eq.start)-\(eq.end), \(d.words.count) words")
            if !words.isEmpty { Speech.speakMessage(words.joined(separator: ", ")) }
            done(.spoken)
        }
    }

    /// The caret has come to an equation's line (Up, Down, a paragraph): read its structure now, so the first arrow
    /// in it need not wait the second Word takes to describe it (1 Dec 2026). Nothing is said.
    func prepare(mark: String) {
        guard cache.value.byMark[mark] == nil else { return }
        script.equationAtCaret(cache: cache, mark: mark, previous: nil, current: { true }) { _ in }
    }

    /// The caret went somewhere by other means (a click, another key): the next arrow is no edge.
    func forget() { lastCaret = nil; lastInside = nil }
}
