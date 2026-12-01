// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
import ApplicationServices
import AppKit

/// Any other Word text area (a comment, a text box, an equation): editable text that is not "unavailable".
class WordTextArea: EditableText {
    override var states: Set<State> { super.states.subtracting([.unavailable]) }   // Word reports AXEnabled false on its text areas
    override var textInfoClass: TextInfo.Type { WordTextAreaInfo.self }
}

/// An equation's own text area carries the same maths mark as the page: not read again after its words (WordMaths).
final class WordTextAreaInfo: AXTextInfo {
    override func annotations() -> [(label: String, text: String)] {
        WordMaths.lineAnnotations(super.annotations())
    }
}
