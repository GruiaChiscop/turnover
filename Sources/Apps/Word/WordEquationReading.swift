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
    /// The equation's words in the page when `known` was read (WordTextInfo.equationMark): the same words, the same
    /// equation, so only the caret need be asked.
    private var knownMark: String?
    /// Where the caret was after the last arrow in an equation: the same place again is an edge.
    private var lastCaret: Int?
    /// Only the newest arrow's answer is spoken: a key pressed while Word answered makes the older one stale. Read
    /// on Word's script queue too, where a stale request is dropped before it asks Word anything.
    private let generation = Locked(0)

    init(script: WordScript) { self.script = script }

    enum Outcome { case spoken, edge, outside }

    /// Send the arrow, ask Word and say where the caret is. `outside` when the caret is not in an equation (it left
    /// it, or Word did not answer); the caller reads the move as usual then. With no caret known from the last
    /// arrow, Word's caret is read first and the key sent after it, so the answer can be told from the old place.
    func arrow(mark: String?, send: @escaping @MainActor () -> Void, _ done: @escaping @MainActor (Outcome) -> Void) {
        generation.value += 1
        let mine = generation.value
        let latest = generation
        let current: @Sendable () -> Bool = { latest.value == mine }
        if let last = lastCaret {
            send()
            ask(previous: last, mark: mark, current: current, done)
            return
        }
        script.selectionStart { [weak self] before in
            send()
            guard let self, current() else { return }
            self.ask(previous: before, mark: mark, current: current, done)
        }
    }

    private func ask(previous: Int?, mark: String?, current: @escaping @Sendable () -> Bool, _ done: @escaping @MainActor (Outcome) -> Void) {
        let unchanged = mark != nil && mark == knownMark
        script.equationAtCaret(known: known, unchanged: unchanged, previous: previous, current: current) { [weak self] answer in
            guard let self else { return }
            // Kept even when stale: the structure took up to a second to read, and a newer key can reuse it.
            if let eq = answer?.equation { self.known = eq; self.knownMark = mark }
            guard current() else { return }
            guard let answer, let eq = answer.equation, answer.caret >= eq.start, answer.caret <= eq.end else {
                self.lastCaret = nil
                done(.outside)
                return
            }
            let wasAt = self.lastCaret
            self.lastCaret = answer.caret
            if wasAt == answer.caret { done(.edge); return }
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
