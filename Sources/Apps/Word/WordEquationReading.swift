// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

/// Left and Right inside a Word equation. Word keeps the accessibility caret at the equation's end there (16.115.2,
/// 1 Dec 2026), so TurnOver heard nothing, or "blank", as the caret moved. Word's AppleScript knows where the caret
/// is and how the equation is built (WordEquation): after each arrow, TurnOver asks it and says the structure or part
/// reached and the character after the caret.
final class WordEquationReader {
    private let script: WordScript
    /// The last equation read, reused while its place and text are unchanged.
    private var known: WordEquation?
    /// Where the caret was after the last arrow in an equation: the same place again is an edge.
    private var lastCaret: Int?
    /// Only the newest arrow's answer is spoken: a key pressed while Word answered makes the older one stale.
    private var generation = 0

    init(script: WordScript) { self.script = script }

    enum Outcome { case spoken, edge, outside }

    /// After the arrow has been sent: ask Word and say where the caret is. `outside` when the caret is not in an
    /// equation (it left it, or Word did not answer); the caller reads the move as usual then. `before` is the
    /// accessibility caret before the key: right where an equation is entered from outside, so Word's answer is
    /// awaited until it has moved from there.
    func afterArrow(before: Int?, _ done: @escaping @MainActor (Outcome) -> Void) {
        generation += 1
        let mine = generation
        script.equationAtCaret(known: known, previous: lastCaret ?? before) { [weak self] answer in
            guard let self, mine == self.generation else { return }
            guard let answer, let eq = answer.equation, answer.caret >= eq.start, answer.caret <= eq.end else {
                self.lastCaret = nil
                done(.outside)
                return
            }
            self.known = eq
            defer { self.lastCaret = answer.caret }
            if self.lastCaret == answer.caret { done(.edge); return }
            let d = eq.describe(caret: answer.caret)
            let words = d.words + (d.character.map { [Symbols.name(of: $0)] } ?? [])
            Log.io("Word: equation caret \(answer.caret) in \(eq.start)-\(eq.end), \(d.words.count) words")
            if !words.isEmpty { Speech.speakMessage(words.joined(separator: ", ")) }
            done(.spoken)
        }
    }

    /// The caret went somewhere by other means (a click, another key): the next arrow is no edge.
    func forget() { lastCaret = nil }
}
