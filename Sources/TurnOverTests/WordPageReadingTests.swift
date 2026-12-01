// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
import ApplicationServices
import TurnOverCore
import TurnOverAX
import AXFixtures

/// Supplies one real Word module to the actual overlay's TextInfo across replayed document windows. The replay
/// gives each element a synthetic PID, so its normal process lookup cannot establish their common application.
private final class WordPageReadingObject: TurnOverObject {
    private var owner: AppModule?
    private var provider: TextInfo.Type?
    required init(element: AXUIElement) { super.init(element: element) }
    convenience init(element: AXUIElement, module: AppModule, provider: TextInfo.Type) {
        self.init(element: element); owner = module; self.provider = provider
    }
    override var appModule: AppModule { owner ?? super.appModule }
    override var textInfoClass: TextInfo.Type { provider ?? super.textInfoClass }
}

private func wordPageNode(_ id: Int, window: Int, start: Int, length: Int, text: String,
                          shared: [Int], characters: Int? = nil) -> AXFixture.Node {
    .init(id: id, attrs: [
        "AXRole": .string("AXTextArea"), "AXDescription": .string("Page 1 content"), "AXWindow": .element(window),
        "AXSharedCharacterRange": .range(start, length), "AXSharedTextUIElements": .elements(shared),
        // AXReplay uses this synthetic value to answer bounded parameterized queries; these tests never open Word.
        "AXValue": .string(text), "AXNumberOfCharacters": .number(Double(characters ?? text.utf16.count)),
    ])
}

private func wordPageFixture() -> AXFixture {
    let first = "0123456789\nAAAAA\nold page line\nend"
    let second = "tiny\nB1\nnew document row\nend"
    return .init(app: "Word public samples", bundle: "test.word.pages", recorded: "", root: 1, application: nil, focus: nil, nodes: [
        .init(id: 1, attrs: ["AXRole": .string("AXWindow"), "AXChildren": .elements([11, 12])]),
        .init(id: 2, attrs: ["AXRole": .string("AXWindow"), "AXChildren": .elements([21, 22])]),
        wordPageNode(11, window: 1, start: 0, length: 10, text: first, shared: [11, 12]),
        wordPageNode(12, window: 1, start: 11, length: first.utf16.count - 11, text: first, shared: [11, 12]),
        wordPageNode(21, window: 2, start: 0, length: 7, text: second, shared: [21, 22]),
        wordPageNode(22, window: 2, start: 8, length: second.utf16.count - 8, text: second, shared: [21, 22]),
    ])
}

func wordPageReadingTests() {
    func module() -> AppModule? {
        BuiltInModules.register()
        return AppModuleHandler.shared.moduleType(for: "com.microsoft.Word")?.init(pid: AXReplay.floor, bundleIdentifier: "com.microsoft.Word", appName: "Word")
    }
    func info(_ id: Int, module: AppModule, at offset: Int) -> TextInfo? {
        let element = AXReplay.element(id)
        guard let overlay = module.objectClass(for: element, role: .editableText, subrole: nil)?.init(element: element) else {
            Harness.fail("Word selected its page overlay"); return nil
        }
        expect(overlay.role, .document)
        let object = WordPageReadingObject(element: element, module: module, provider: overlay.textInfoClass)
        return object.textInfoClass.init(obj: object, start: offset, end: offset)
    }
    func line(_ info: TextInfo, at offset: Int) -> [Int]? { info.lineOffsets(offset).map { [$0.0, $0.1] } }
    func range(_ text: String, in value: String) -> [Int] {
        let r = (value as NSString).range(of: text); return [r.location, r.location + r.length]
    }

    test("Word pages: current-page line reading does not map hundreds of other pages") {
        let text = "Public first line\nPublic second line\n"
        let shared = [11] + Array(1000..<1200)
        var fixture = wordPageFixture()
        fixture.nodes[2] = wordPageNode(11, window: 1, start: 0, length: text.utf16.count, text: text, shared: shared)
        for id in 1000..<1200 { fixture.nodes.append(wordPageNode(id, window: 1, start: id, length: 1, text: text, shared: shared)) }
        AXReplay.load(fixture); defer { AXReplay.unload() }
        guard let module = module(), let textInfo = info(11, module: module, at: 3) else { return Harness.fail("Word text provider") }
        defer { module.terminate() }
        let before = AXStats.calls
        expect(line(textInfo, at: 3), range("Public first line\n", in: text))
        check(AXStats.calls - before < 20, "current-page read stays bounded independently of the shared page count")
        check(AXReplay.actions.isEmpty && AXReplay.sets.isEmpty, "reading did not move or edit Word")
    }
    test("Word pages: a cached map from another document cannot choose its line") {
        AXReplay.load(wordPageFixture()); defer { AXReplay.unload() }
        guard let module = module(), let a = info(11, module: module, at: 20), let b = info(21, module: module, at: 20) else { return Harness.fail("Word text providers") }
        defer { module.terminate() }
        expect(line(a, at: 20), range("old page line\n", in: "0123456789\nAAAAA\nold page line\nend"))
        expect(line(b, at: 20), range("new document row\n", in: "tiny\nB1\nnew document row\nend"), "same offsets belong to the second document's page")
    }
    test("Word pages: reflow onto the nearby page ignores an old cached page") {
        var fixture = wordPageFixture()
        AXReplay.load(fixture); defer { AXReplay.unload() }
        guard let module = module(), let textInfo = info(11, module: module, at: 20) else { return Harness.fail("Word text provider") }
        defer { module.terminate() }
        check(line(textInfo, at: 20) != nil, "seeded the old cross-page map")
        let text = "Expanded current page line\nNext page\n"
        fixture.nodes[2] = wordPageNode(11, window: 1, start: 0, length: 25, text: text, shared: [11, 12])
        // Word's wrong-page query returns that page's last line. A short replay backing value models that reply.
        fixture.nodes[3] = wordPageNode(12, window: 1, start: 26, length: 10, text: "old\npage", shared: [11, 12], characters: text.utf16.count)
        AXReplay.load(fixture)
        expect(line(textInfo, at: 20), range("Expanded current page line\n", in: text))
    }
    test("Word pages: live cached bounds are checked before a cross-page read") {
        var fixture = wordPageFixture()
        AXReplay.load(fixture); defer { AXReplay.unload() }
        guard let module = module(), let textInfo = info(11, module: module, at: 20) else { return Harness.fail("Word text provider") }
        defer { module.terminate() }
        check(line(textInfo, at: 20) != nil, "seeded the original cached candidate")
        let text = "short page\nReplacement page row\nend"
        fixture.nodes[2] = wordPageNode(11, window: 1, start: 0, length: 10, text: text, shared: [11, 12, 13])
        fixture.nodes[3] = wordPageNode(12, window: 1, start: 40, length: 2, text: "old\npage", shared: [11, 12, 13], characters: text.utf16.count)
        fixture.nodes.append(wordPageNode(13, window: 1, start: 11, length: text.utf16.count - 11, text: text, shared: [11, 12, 13]))
        AXReplay.load(fixture)
        expect(line(textInfo, at: 20), range("Replacement page row\n", in: text), "moved old candidate is refused and current shared pages are remapped")
    }
    test("Word pages: a provider line outside the requested position is refused") {
        var fixture = wordPageFixture()
        fixture.nodes[2] = wordPageNode(11, window: 1, start: 0, length: 40, text: "old\npage", shared: [11], characters: 40)
        AXReplay.load(fixture); defer { AXReplay.unload() }
        guard let module = module(), let textInfo = info(11, module: module, at: 20) else { return Harness.fail("Word text provider") }
        defer { module.terminate() }
        check(line(textInfo, at: 20) == nil, "wrong page's last line must not become a visual line for this position")
    }
    test("Word pages: malformed shared ranges do not overflow page mapping") {
        var fixture = wordPageFixture()
        let text = "Public line\n"
        fixture.nodes[2] = wordPageNode(11, window: 1, start: Int.max - 4, length: 16, text: text, shared: [11, 12])
        fixture.nodes[3] = wordPageNode(12, window: 1, start: -1, length: 20, text: text, shared: [11, 12])
        AXReplay.load(fixture); defer { AXReplay.unload() }
        guard let module = module(), let textInfo = info(11, module: module, at: 3) else { return Harness.fail("Word text provider") }
        defer { module.terminate() }
        expect(line(textInfo, at: 3), range(text, in: text), "usable direct line query remains a fallback when no shared range is valid")
    }
    test("Word pages: empty paragraphs and final paragraph marks keep their existing lines") {
        let text = "alpha\n\nomega\n"
        var fixture = wordPageFixture()
        fixture.nodes[2] = wordPageNode(11, window: 1, start: 0, length: text.utf16.count, text: text, shared: [11])
        AXReplay.load(fixture); defer { AXReplay.unload() }
        guard let module = module(), let textInfo = info(11, module: module, at: 6) else { return Harness.fail("Word text provider") }
        defer { module.terminate() }
        expect(line(textInfo, at: 6), [6, 7])
        expect(line(textInfo, at: text.utf16.count), [text.utf16.count, text.utf16.count])
    }

    test("Word equations: the maths mark is not read again after the line") {
        let marks: [(label: String, text: String)] = [("Maths", "cap A. to the 2"), ("light orange highlight", "B")]
        let kept = WordMaths.lineAnnotations(marks)
        expect(kept.map(\.label), ["light orange highlight"], "only the highlight is read after the line")
        check(WordMaths.isMathsLabel(" math "), "the US spelling counts too")
        check(!WordMaths.isMathsLabel("Grammatical error"), "a grammar mark is not an equation")
    }
    test("Word equations: said once as an equation, not as a spelling mark") {
        let s = WordMaths.split(labels: ["Maths", "Grammatical error"])
        check(s.isEquation, "the maths mark makes the line an equation")
        expect(s.others, ["Grammatical error"], "the grammar mark still follows the spelling setting")
        check(WordMaths.equationPrefix(areaDescription: "Page 1 content") != nil, "in the page: equation is said")
        expect(WordMaths.equationPrefix(areaDescription: "Equation"), nil, "in the equation's own area its name already says it")
    }

    // "A² + x/y" as Word 16.115.2 reported it (1 Dec 2026): every structure boundary a character 13, maths letters
    // outside the Basic Multilingual Plane (two UTF-16 units each).
    func sampleEquation() -> WordEquation {
        let cr = "\r"
        let text = cr + "\u{1D434}" + cr + "2" + cr + "+" + cr + "\u{1D465}" + cr + "\u{1D466}" + cr
        let lines = "math superscript type|0|6|base:1:3,superscript:4:5\nmath text type|6|7|\nmath fraction type|7|14|numerator:8:10,denominator:11:13\n"
        return WordEquation(start: 0, end: 14, text: text, structures: WordEquation.structures(from: lines))
    }
    test("Word equations: the structure script's lines become structures and parts") {
        let eq = sampleEquation()
        expect(eq.structures.map(\.kind), ["superscript", "text", "fraction"])
        expect(eq.structures[2].parts, [.init(kind: "numerator", start: 8, end: 10), .init(kind: "denominator", start: 11, end: 13)])
        expect(eq.text.count, 14, "positions count UTF-16 units, as Word's do")
    }
    test("Word equations: each caret position says the part reached and the character after it") {
        let eq = sampleEquation()
        func say(_ caret: Int) -> String { let d = eq.describe(caret: caret); return (d.words + (d.character.map { [String($0)] } ?? [])).joined(separator: ", ") }
        // The positions Right Arrow visited in Word, in order.
        expect(say(0), "start equation, superscript", "the equation is said where it starts")
        expect(say(1), "start base, A", "the maths italic capital is read as a letter")
        expect(say(3), "end base")
        expect(say(4), "start superscript, 2")
        expect(say(5), "end superscript")
        expect(say(6), "+", "plain text between structures: only its character")
        expect(say(7), "fraction")
        expect(say(8), "start numerator, x")
        expect(say(10), "end numerator")
        expect(say(11), "start denominator, y")
        expect(say(13), "end denominator")
        expect(say(14), "end equation")
    }
    test("Word equations: the caret touches an equation inside it and at either end, not beyond") {
        let eq = [NSRange(location: 10, length: 66)]
        check(WordMaths.touches(caret: 10, ranges: eq), "at its start (the first arrow there was read as plain text)")
        check(WordMaths.touches(caret: 76, ranges: eq), "at its end, where Word keeps the accessibility caret")
        check(!WordMaths.touches(caret: 9, ranges: eq) && !WordMaths.touches(caret: 77, ranges: eq), "the text around it is ordinary")
    }
    // e to the a over b, typed as e^(a/b) (Word 16.115.2, 1 Dec 2026): the fraction has the exponent's very range.
    test("Word equations: a fraction in an exponent is entered after the exponent and left before it") {
        let cr = "\r"
        let text = cr + "\u{1D452}" + cr + cr + "\u{1D44E}" + cr + "\u{1D44F}" + cr + cr
        let lines = "math superscript type|94|106|base:95:97,superscript:98:105,\nmath fraction type|98|105|numerator:99:101,denominator:102:104,\n"
        let eq = WordEquation(start: 94, end: 106, text: text, structures: WordEquation.structures(from: lines))
        func say(_ caret: Int) -> String { let d = eq.describe(caret: caret); return (d.words + (d.character.map { [String($0)] } ?? [])).joined(separator: ", ") }
        expect(say(95), "start base, e")
        expect(say(98), "start superscript, fraction", "outermost first, though both start here")
        expect(say(99), "start numerator, a")
        expect(say(104), "end denominator")
        expect(say(105), "end superscript")
        expect(say(106), "end equation")
    }
    // The square root of x + 1 (Word 16.115.2, 1 Dec 2026): 7 positions, 6 units of text; the empty index has none.
    test("Word equations: an empty part keeps the characters after it in place") {
        let text = "\r\u{1D465}+1\r"
        let lines = "math radical type|18|25|degree:19:19,radicand:20:24,\n"
        let eq = WordEquation(start: 18, end: 25, text: text, structures: WordEquation.structures(from: lines))
        expect(eq.character(at: 20).map(String.init), "x")
        expect(eq.character(at: 22).map(String.init), "+")
        expect(eq.character(at: 23).map(String.init), "1")
        expect(eq.describe(caret: 24).words, ["end under the root"])
    }
    test("Word equations: the end of brackets with one item is said") {
        let lines = "math delimiters type#40|40|47|item 1 1:41:46,\n"
        let eq = WordEquation(start: 40, end: 47, text: "\r\u{1D44E}+\u{1D44F}\r", structures: WordEquation.structures(from: lines))
        expect(eq.describe(caret: 40).words, ["start equation", "parentheses"])
        expect(eq.describe(caret: 41).words, [], "the only item has no name")
        expect(eq.describe(caret: 46).words, ["end parentheses"])
    }
    test("Word equations: the structure script's first line names the equation and is no structure") {
        let st = WordEquation.structures(from: "equation|0|17\nmath fraction type|7|17|numerator:8:10,denominator:11:16,\n")
        expect(st.map(\.kind), ["fraction"])
    }
    // Arrowed in Word 16.115.2 (1 Dec 2026), the square root at 18-25 between equations at 0-17 and 26-39.
    test("Word equations: each end has a place inside and one outside, at the same index") {
        let eq = WordEquation(start: 18, end: 25, text: "", structures: [])
        expect(eq.place(caret: 18, previous: 17, wasInside: false, forward: true), .before, "Right from the equation before")
        expect(eq.place(caret: 18, previous: 18, wasInside: false, forward: true), .inside, "Right again: in, unmoved")
        expect(eq.place(caret: 18, previous: 20, wasInside: true, forward: false), .inside)
        expect(eq.place(caret: 18, previous: 18, wasInside: true, forward: false), .before, "Left again: out, unmoved")
        expect(eq.place(caret: 25, previous: 24, wasInside: true, forward: true), .inside)
        expect(eq.place(caret: 25, previous: 25, wasInside: true, forward: true), .after, "Right at the end goes out to type after it")
        expect(eq.place(caret: 25, previous: 25, wasInside: false, forward: true), .edge, "already out: the document's end")
        expect(eq.place(caret: 25, previous: 26, wasInside: nil, forward: false), .after, "Left from beyond")
        expect(eq.place(caret: 25, previous: 25, wasInside: false, forward: false), .inside)
        expect(eq.place(caret: 25, previous: 25, wasInside: nil, forward: true), .after, "unknown before: the unmoved Right went out")
        expect(eq.place(caret: 22, previous: 22, wasInside: true, forward: true), .edge)
    }
    test("Word equations: every form says its structure and parts") {
        let lines = """
        math radical type|18|25|degree:19:19,radicand:20:24,
        math nary operator type#8747|67|81|lower limit:68:69,upper limit:70:71,operand:72:80,
        math delimiters type#40|40|47|item 1 1:41:46,
        math matrix type|23|36|cell 1 1:24:26,cell 1 2:27:29,cell 2 1:30:32,cell 2 2:33:35,
        math function apply type|48|57|function name:49:52,argument:53:56,
        """
        let st = WordEquation.structures(from: lines)
        expect(st.map { WordEquation.name(of: $0) }, ["root", "integral", "parentheses", "matrix", "function"])
        expect(st[1].detail, 8747, "the integral's operator is kept")
        let eq = WordEquation(start: 18, end: 81, text: "", structures: st)
        expect(eq.describe(caret: 18).words, ["start equation", "root"])
        expect(eq.describe(caret: 20).words, ["start under the root"], "a hidden root index (19-19) is never said")
        expect(eq.describe(caret: 68).words, ["start lower limit"])
        expect(eq.describe(caret: 72).words, ["start body"], "what the integral is of")
        expect(eq.describe(caret: 41).words, [], "a single item in brackets is not numbered")
        expect(eq.describe(caret: 27).words, ["start row 1 column 2"])
        expect(eq.describe(caret: 26).words, ["end row 1 column 1"])
        expect(eq.describe(caret: 53).words, ["start argument"])
    }
}
