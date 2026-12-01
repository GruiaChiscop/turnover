// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
import ApplicationServices
import AppKit
import CoreServices

/// Consent survives module replacement. Worker queues and delayed main-actor reminders share this owner;
/// every transition uses storage.lock, and no lock is held while an Apple Event is in flight.
nonisolated package final class WordAutomationState: Sendable {
    package struct Request: Sendable {
        let id = UUID()
        package let isFirst: Bool
    }
    private struct State {
        var lastRefusalSpoken = Date.distantPast
        var wordAnswered = false
        var pendingQuestions: Set<UUID> = []
    }
    private let storage = Locked(State())

    package init() {}

    package func begin() -> Request {
        storage.lock.lock(); defer { storage.lock.unlock() }
        let request = Request(isFirst: !storage.unsafeValue.wordAnswered)
        if request.isFirst { storage.unsafeValue.pendingQuestions.insert(request.id) }
        return request
    }

    package func isPending(_ request: Request) -> Bool { storage.value.pendingQuestions.contains(request.id) }

    /// Whether this refusal needs an explanation. Other outstanding requests retain their own reminders.
    package func finish(_ request: Request, succeeded: Bool, refused: Bool, at now: Date = Date()) -> Bool {
        storage.lock.lock(); defer { storage.lock.unlock() }
        storage.unsafeValue.pendingQuestions.remove(request.id)
        if succeeded { storage.unsafeValue.wordAnswered = true }
        guard refused, now.timeIntervalSince(storage.unsafeValue.lastRefusalSpoken) > 30 else { return false }
        storage.unsafeValue.lastRefusalSpoken = now
        return true
    }
}

/// The equations Word described lately (WordEquationReader), and the words in the page each had when read
/// (WordTextInfo.equationMark): the same words, the same equation. Several, so arrowing from one equation to the next
/// and back does not read each again (about a second each, 1 Dec 2026).
nonisolated struct WordEquationCache: Sendable {
    var byMark: [String: WordEquation] = [:]
    var recent: [WordEquation] = []

    func keeping(_ eq: WordEquation, mark: String?) -> WordEquationCache {
        var c = self
        c.recent.removeAll { $0.start == eq.start && $0.end == eq.end && $0.source == eq.source }
        c.recent.insert(eq, at: 0)
        if c.recent.count > 20 { c.recent.removeLast(c.recent.count - 20) }
        if c.byMark.count > 40 { c.byMark.removeAll() }
        if let mark { c.byMark[mark] = eq }
        return c
    }
}

final class WordScript {
    private let queue = DispatchQueue(label: "turnover.wordscript", qos: .userInitiated)

    struct Landing { let moved: Bool; let level: Int?; let text: String }

    /// Move the selection with `go to next/previous … what <item>`, collapse it to the start, and report where it landed.
    func goTo(item: String, forward: Bool, completion: @escaping @MainActor (Landing) -> Void) {
        queue.async {
            let r = self.run("""
            tell application "Microsoft Word"
                set s to selection start of selection
                set r to \(forward ? "go to next" : "go to previous") (text object of selection) what \(item)
                select r
                set selection end of selection to selection start of selection
                set p to paragraph 1 of selection
                return (s as text) & "|" & ((selection start of selection) as text) & "|" & ((outline level of p) as text) & "|" & (content of text object of p)
            end tell
            """)
            let parts = (r ?? "").components(separatedBy: "|")
            guard parts.count >= 4 else { DispatchQueue.main.async { completion(Landing(moved: false, level: nil, text: "")) }; return }
            let landing = Landing(moved: parts[0] != parts[1], level: Int(parts[2].filter(\.isNumber)),
                                  text: parts[3...].joined(separator: "|").trimmingCharacters(in: .whitespacesAndNewlines))
            DispatchQueue.main.async { completion(landing) }
        }
    }

    /// The caret to the start of the document's nth heading (1 is the first), by stepping from the top: the rotor's
    /// choice. (Pressing the row in the sidebar failed once TurnOver had closed the sidebar again, 7 Oct 2026.)
    func goToHeading(number n: Int, completion: @escaping @MainActor (Landing) -> Void) {
        queue.async {
            let r = self.run("""
            tell application "Microsoft Word"
                set selection start of selection to 0
                set selection end of selection to 0
                set k to \(n)
                if ((outline level of paragraph 1 of selection) as text) does not contain "body" then set k to k - 1
                repeat k times
                    set r to go to next (text object of selection) what goto a heading item
                    select r
                    set selection end of selection to selection start of selection
                end repeat
                set p to paragraph 1 of selection
                return "1|1|" & ((outline level of p) as text) & "|" & (content of text object of p)
            end tell
            """)
            let parts = (r ?? "").components(separatedBy: "|")
            guard parts.count >= 4 else { DispatchQueue.main.async { completion(Landing(moved: false, level: nil, text: "")) }; return }
            let landing = Landing(moved: true, level: Int(parts[2].filter(\.isNumber)),
                                  text: parts[3...].joined(separator: "|").trimmingCharacters(in: .whitespacesAndNewlines))
            DispatchQueue.main.async { completion(landing) }
        }
    }

    func selectionInformation(_ completion: @escaping @MainActor (Int?, Int?) -> Void) {
        let menuOpen = AXHandler.shared.isMenuOpen
        queue.async { let (p, l) = self.selectionInformationSync(menuOpen: menuOpen); DispatchQueue.main.async { completion(p, l) } }
    }

    nonisolated func selectionInformationSync(menuOpen: Bool) -> (Int?, Int?) {
        if menuOpen { return (nil, nil) }   // Word does not answer Apple Events while a menu is open (measured: -1712 after 5 s)
        let page = run("tell application \"Microsoft Word\" to return get selection information selection information type (active end adjusted page number)")
        let line = run("tell application \"Microsoft Word\" to return get selection information selection information type (first character line number)")
        return (page.flatMap(Int.init), line.flatMap(Int.init))
    }

    /// The equation holding the caret, as AppleScript: sets `s` (the caret) and `m` (the equation), or returns
    /// "none|caret". By the paragraph's equations: the selection's own answered only the innermost part's structure
    /// with the caret deep inside (a denominator gave the fraction, 7-17, not the equation, 0-17: 1 Dec 2026). Lists
    /// are assigned before an item is taken: "item 1 of (math objects of …)" left the variable undefined (-2753).
    nonisolated private static let findEquation = """
            set s to selection start of selection
            set ps to math objects of text object of paragraph 1 of selection
            set m to missing value
            repeat with k from 1 to (count of ps)
                set q to item k of ps
                set qr to text range of q
                if s ≥ (start of content of qr) and s ≤ (end of content of qr) then
                    set m to q
                    exit repeat
                end if
            end repeat
            if m is missing value then return "none|" & s
    """

    /// Where the caret is, and the equation around it: "none|caret" or "eq|caret|start|end|text". About 20 ms an
    /// event (Word 16.115.2, 1 Dec 2026), so asked after every arrow in an equation; the structure is asked apart.
    nonisolated func equationCaretSync() -> (caret: Int, equation: (start: Int, end: Int, text: String)?)? {
        guard let r = run("""
        tell application "Microsoft Word"
        \(Self.findEquation)
            set r to text range of m
            return "eq|" & s & "|" & (start of content of r) & "|" & (end of content of r) & "|" & (content of r)
        end tell
        """) else { return nil }
        let f = r.split(separator: "|", maxSplits: 4, omittingEmptySubsequences: false).map(String.init)
        guard f.count >= 2, let caret = Int(f[1]) else { return nil }
        guard f[0] == "eq", f.count == 5, let a = Int(f[2]), let b = Int(f[3]) else { return (caret, nil) }
        return (caret, (a, b, f[4]))
    }

    /// The caret, and the equation around it with its structures: the cached equation is reused while its place and
    /// text are unchanged, so only a changed equation pays for the structure script. nil when Word did not answer.
    ///
    /// Word can answer before it has handled the arrow just sent: the caret read was the one before the key, one step
    /// behind (1 Dec 2026). While it is still `previous`, ask again, every 15 ms for up to 150 ms; still there after
    /// that, it is an edge. With no previous caret, a first 40 ms wait instead: entering x₁² from before it, that wait
    /// alone still read the caret before the key, and "base, x" was never said (1 Dec 2026), so the caller passes the
    /// caret from before the key when it has one.
    ///
    /// `current` is false once a newer key has asked: that request is dropped unanswered, so keys pressed faster than
    /// Word answers do not queue a structure script each (held arrows went silent, 1 Dec 2026).
    ///
    /// `mark` is the equation's words in the page (WordTextInfo.equationMark). The same words as the cached equation's
    /// say it still stands: then only the caret is asked, about 20 ms, against 170 ms for the whole question, which
    /// held each arrow back (1 Dec 2026). A caret outside it asks the whole question. The cache is read and written
    /// here on the queue, so a request queued behind one that read the structure uses what that one read.
    func equationAtCaret(cache: Locked<WordEquationCache>, mark: String?, previous: Int?, current: @escaping @Sendable () -> Bool, completion: @escaping @MainActor ((caret: Int, equation: WordEquation?)?) -> Void) {
        queue.async {
            guard current() else { return }
            let began = Date()
            let held = cache.value
            // The deadline is time, not the sleeps counted: each question to Word took its own time, and the
            // 150 ms wait at an end of an equation, where the caret does not move, grew to a second (1 Dec 2026).
            if let mark, let k = held.byMark[mark], let p = previous {
                var caret = self.selectionStartSync()
                while caret == p, Date().timeIntervalSince(began) < 0.15, current() {
                    Thread.sleep(forTimeInterval: 0.015)
                    caret = self.selectionStartSync()
                }
                guard current() else { return }
                if let c = caret, c >= k.start, c <= k.end {
                    DispatchQueue.main.async { completion((c, k)) }
                    return
                }
            }
            if previous == nil { Thread.sleep(forTimeInterval: 0.04) }
            var answer = self.equationCaretSync()
            while let a = answer, a.caret == previous, Date().timeIntervalSince(began) < 0.15, current() {
                Thread.sleep(forTimeInterval: 0.015)
                answer = self.equationCaretSync()
            }
            guard current() else { return }
            guard let c = answer else { DispatchQueue.main.async { completion(nil) }; return }
            guard let e = c.equation else { DispatchQueue.main.async { completion((c.caret, nil)) }; return }
            var eq = held.recent.first { $0.start == e.start && $0.end == e.end && $0.source == e.text }
            if eq == nil {
                // Kept only when the structures are this equation's: a read that failed (-1728) or found no equation,
                // as the caret moved on, was kept as an equation with no parts, and every arrow after it named
                // nothing (1 Dec 2026). The script's first line is the equation it described.
                let lines = self.equationStructureSync() ?? ""
                let described = lines.split(whereSeparator: \.isNewline).first.map(String.init) == "equation|\(e.start)|\(e.end)"
                let read = WordEquation(start: e.start, end: e.end, text: e.text, structures: described ? WordEquation.structures(from: lines) : [])
                guard described else { DispatchQueue.main.async { completion((c.caret, read)) }; return }
                eq = read
            }
            guard let eq else { return }
            // The mark is the words at the caret before the key: they are this equation's only if the caret was in it.
            let markIsThis = previous.map { $0 >= eq.start && $0 <= eq.end } ?? true
            cache.value = held.keeping(eq, mark: markIsThis ? mark : nil)
            DispatchQueue.main.async { completion((c.caret, eq)) }
        }
    }

    /// Word's caret, before an arrow is sent: Word answered the first arrow's request with the caret from before
    /// the key, and the accessibility caret inside an equation is the equation's end, so neither could tell that
    /// answer was old (1 Dec 2026). About 20 ms; the key waits for it.
    func selectionStart(_ completion: @escaping @MainActor (Int?) -> Void) {
        queue.async {
            let r = self.selectionStartSync()
            DispatchQueue.main.async { completion(r) }
        }
    }
    nonisolated func selectionStartSync() -> Int? {
        run("tell application \"Microsoft Word\" to return selection start of selection").flatMap { Int($0) }
    }

    /// The structures of the equation at the caret, outermost first, one a line, for WordEquation.structures(from:):
    /// "kind[#character]|start|end|part:start:end,…". Each part's own structures follow, found through a queue of
    /// the parts' math objects (a handler's references came back undefined, 1 Dec 2026). Half a second to a second
    /// for one structure and its parts (1 Dec 2026), so asked once for each version of an equation. Matrix cells are
    /// "cell row column", a bracket's items "item k of n", an equation array's lines "line k". Plain text runs are
    /// left out. `row` is a word of Word's dictionary: a variable named so could not be set (-10003).
    nonisolated func equationStructureSync() -> String? {
        run("""
        tell application "Microsoft Word"
        \(Self.findEquation)
            set queue to {m}
            set er to text range of m
            set out to "equation|" & (start of content of er) & "|" & (end of content of er) & linefeed
            set qi to 1
            repeat while qi ≤ (count of queue) and qi ≤ 300
                set m to item qi of queue
                set qi to qi + 1
                repeat with i from 1 to (count of math functions of m)
                    set f to math function i of m
                    set r to text range of f
                    set ty to (function type of f) as text
                    set extra to ""
                    set ps to {}
                    if ty is "math fraction type" then
                        set ps to {{"numerator", numerator of fraction of f}, {"denominator", denominator of fraction of f}}
                    else if ty is "math superscript type" then
                        set ps to {{"base", equation base of superscript of f}, {"superscript", superscript of superscript of f}}
                    else if ty is "math subscript type" then
                        set ps to {{"base", equation base of subscript of f}, {"subscript", subscript of subscript of f}}
                    else if ty is "math sub superscript type" then
                        set ps to {{"base", equation base of sub and super script of f}, {"subscript", subscript of sub and super script of f}, {"superscript", superscript of sub and super script of f}}
                    else if ty is "math left sub superscript type" then
                        set ps to {{"subscript", subscript of left scripts of f}, {"superscript", superscript of left scripts of f}, {"base", equation base of left scripts of f}}
                    else if ty is "math radical type" then
                        set ps to {{"degree", degree of radical of f}, {"radicand", equation base of radical of f}}
                    else if ty is "math nary operator type" then
                        set extra to "#" & (operator character of nary of f)
                        set ps to {{"lower limit", lower limit of nary of f}, {"upper limit", upper limit of nary of f}, {"operand", equation base of nary of f}}
                    else if ty is "math function apply type" then
                        set ps to {{"function name", func name of func of f}, {"argument", equation base of func of f}}
                    else if ty is "math lower limit type" then
                        set ps to {{"base", equation base of lower limit of f}, {"limit", limit of lower limit of f}}
                    else if ty is "math upper limit type" then
                        set ps to {{"base", equation base of upper limit of f}, {"limit", limit of upper limit of f}}
                    else if ty is "math delimiters type" then
                        set d to delimiter of f
                        set extra to "#" & (beginning character of d)
                        set n to count of math objects of d
                        repeat with k from 1 to n
                            set end of ps to {"item " & k & " " & n, math object k of d}
                        end repeat
                    else if ty is "math matrix type" then
                        set mx to matrix of f
                        repeat with ri from 1 to (count of math matrix rows of mx)
                            set mrow to math matrix row ri of mx
                            repeat with ci from 1 to (count of math objects of mrow)
                                set end of ps to {"cell " & ri & " " & ci, math object ci of mrow}
                            end repeat
                        end repeat
                    else if ty is "math equation array type" then
                        set ea to equation array of f
                        repeat with k from 1 to (count of math objects of ea)
                            set end of ps to {"line " & k, math object k of ea}
                        end repeat
                    end if
                    if ty is not "math text type" then set out to out & ty & extra & "|" & (start of content of r) & "|" & (end of content of r) & "|"
                    repeat with p in ps
                        set po to item 2 of p
                        set pr to text range of po
                        set out to out & (item 1 of p) & ":" & (start of content of pr) & ":" & (end of content of pr) & ","
                        set end of queue to po
                    end repeat
                    if ty is not "math text type" then set out to out & linefeed
                end repeat
            end repeat
            return out
        end tell
        """)
    }

    /// The comment whose scope contains the selection, as "author: text".
    func commentAtSelection(_ completion: @escaping @MainActor (String?) -> Void) {
        queue.async {
            let r = self.run("""
            tell application "Microsoft Word"
                set s to selection start of selection
                set n to count Word comments of active document
                repeat with i from 1 to n
                    set c to Word comment i of active document
                    set sc to scope of c
                    if (start of content of sc) ≤ (s + 1) and (end of content of sc) ≥ s then
                        return (author of c) & ": " & (content of comment text of c)
                    end if
                end repeat
                return ""
            end tell
            """)
            let answer = r?.isEmpty == false ? r : nil
            DispatchQueue.main.async { completion(answer) }
        }
    }

    func nextRevision(forward: Bool, completion: @escaping @MainActor (String?) -> Void) {
        queue.async {
            let r = self.run("""
            tell application "Microsoft Word"
                try
                    set r to \(forward ? "next revision" : "previous revision") selection with wrap
                    return ((revision type of r) as text) & "|" & (author of r) & "|" & (content of text object of r)
                on error
                    return ""
                end try
            end tell
            """)
            guard let r, !r.isEmpty else { DispatchQueue.main.async { completion(nil) }; return }
            let parts = r.components(separatedBy: "|")
            let kind = parts[0].replacingOccurrences(of: "revision ", with: "")
            let author = parts.count > 1 ? parts[1] : ""
            let text = parts.count > 2 ? parts[2...].joined(separator: "|") : ""
            let answer = author.isEmpty ? "\(kind): \(text.prefix(400))" : String(localized: "\(kind) by \(author): \(String(text.prefix(400)))", comment: "A tracked change: its kind (from Word), author and text")
            DispatchQueue.main.async { completion(answer) }
        }
    }

    /// The next spelling error after the selection (searching from its END, or the same word is found again), or the previous one.
    func nextSpellingError(forward: Bool, from: Int? = nil, completion: @escaping @MainActor (String?) -> Void) {
        queue.async {
            let r = self.run("""
            tell application "Microsoft Word"
                set d to active document
                if \(forward ? "true" : "false") then
                    set rg to create range d start \(from.map(String.init) ?? "((selection end of selection) + 1)") end (end of content of text object of d)
                    if (count of spelling errors of rg) = 0 then return ""
                    set e to first spelling error of rg
                else
                    set s to selection start of selection
                    if s = 0 then return ""
                    set rg to create range d start 0 end s
                    if (count of spelling errors of rg) = 0 then return ""
                    set e to last spelling error of rg
                end if
                select e
                set selection end of selection to selection start of selection
                return content of e
            end tell
            """)
            let answer = r?.isEmpty == false ? r : nil
            DispatchQueue.main.async { completion(answer) }
        }
    }

    struct FontState { let bold: Bool; let italic: Bool; let underline: Bool; let size: Int }
    func fontState(_ report: @escaping @MainActor (FontState) -> String) {
        queue.async {
            let r = self.run("""
            tell application "Microsoft Word"
                set f to font object of selection
                return ((bold of f) as text) & "|" & ((italic of f) as text) & "|" & ((underline of f) as text) & "|" & ((font size of f) as text)
            end tell
            """)
            let p = (r ?? "").components(separatedBy: "|")
            guard p.count >= 4 else { return }
            let state = FontState(bold: p[0] == "true", italic: p[1] == "true", underline: !(p[2].contains("none") || p[2] == "false"), size: Int(Double(p[3]) ?? 0))
            DispatchQueue.main.async { Speech.speakMessage(report(state)) }
        }
    }
    func alignment() {
        queue.async {
            let r = self.run("tell application \"Microsoft Word\" to return (alignment of paragraph format of selection) as text") ?? ""
            let words = r.contains("center") ? TextFormat.word("centred") : r.contains("right") ? TextFormat.word("right aligned") : r.contains("justify") ? TextFormat.word("justified") : TextFormat.word("left aligned")
            DispatchQueue.main.async { Speech.speakMessage(words) }
        }
    }
    func lineSpacing() {
        queue.async {
            let r = self.run("tell application \"Microsoft Word\" to return (line spacing rule of paragraph format of selection) as text") ?? ""
            let words = r.contains("double") ? TextFormat.word("double spacing") : r.contains("1pt5") || r.contains("one and a half") ? TextFormat.word("1.5 line spacing")
                : r.contains("single") ? TextFormat.word("single spacing") : String(localized: "line spacing \(r)", comment: "Word's line spacing rule, as Word names it")
            DispatchQueue.main.async { Speech.speakMessage(words) }
        }
    }
    /// Alignment and line spacing in words, for the detailed formatting report (VO-T twice; a tester): Word
    /// doesn't give them to accessibility.
    func paragraphFormat(_ completion: @escaping @MainActor (String) -> Void) {
        queue.async {
            let a = self.run("tell application \"Microsoft Word\" to return (alignment of paragraph format of selection) as text") ?? ""
            let l = self.run("tell application \"Microsoft Word\" to return (line spacing rule of paragraph format of selection) as text") ?? ""
            let pts = self.run("tell application \"Microsoft Word\" to return (line spacing of paragraph format of selection) as text") ?? ""
            // Word's words, spaces taken out ("line space1 pt5" and "line space 1pt5" both seen); a selection of
            // paragraphs that differ comes back as missing value or 9999999 (code review, 13 Oct: raw values were said).
            let aw = a.lowercased().replacingOccurrences(of: " ", with: ""), lw = l.lowercased().replacingOccurrences(of: " ", with: "")
            func mixed(_ v: String) -> Bool { v.isEmpty || v.contains("missing") || v.contains("9999999") }
            let align = mixed(aw) ? "" : aw.contains("center") ? TextFormat.word("centred") : aw.contains("right") ? TextFormat.word("right aligned")
                : aw.contains("distribute") ? TextFormat.word("distributed") : aw.contains("justify") ? TextFormat.word("justified") : aw.contains("left") ? TextFormat.word("left aligned") : ""
            let points = Double(pts.replacingOccurrences(of: ",", with: ".")).map { $0 == $0.rounded() ? String(Int($0)) : String(format: "%.1f", $0) }
            let space: String
            if mixed(lw) { space = "" }
            else if lw.contains("double") { space = TextFormat.word("double spacing") }
            else if lw.contains("1pt5") || lw.contains("onepointfive") { space = TextFormat.word("1.5 line spacing") }
            else if lw.contains("single") { space = TextFormat.word("single spacing") }
            else if lw.contains("atleast") { space = points.map { String(localized: "line spacing at least \($0) points", comment: "Paragraph line spacing: %@ is the size") } ?? TextFormat.word("line spacing at least") }
            else if lw.contains("exactly") { space = points.map { String(localized: "line spacing exactly \($0) points", comment: "Paragraph line spacing: %@ is the size") } ?? TextFormat.word("exact line spacing") }
            else if lw.contains("multiple"), let p = Double(pts.replacingOccurrences(of: ",", with: ".")) {
                let lines = p / 12; space = String(localized: "line spacing \(lines == lines.rounded() ? String(Int(lines)) : String(format: "%.2g", lines)) lines", comment: "Paragraph line spacing in lines: %@ is how many")
            } else { space = "" }
            let words = [align, space].filter { !$0.isEmpty }.joined(separator: ", ")
            DispatchQueue.main.async { completion(words) }
        }
    }
    func trackChanges() {
        queue.async {
            let r = self.run("tell application \"Microsoft Word\" to return (track revisions of active document) as text") ?? ""
            DispatchQueue.main.async { Speech.speakMessage(r == "true" ? String(localized: "track changes on", comment: "Spoken message") : String(localized: "track changes off", comment: "Spoken message")) }
        }
    }
    struct Comment { let author: String; let text: String; let start: Int }
    func comments(_ completion: @escaping @MainActor ([Comment]) -> Void) {
        queue.async {
            let r = self.run("""
            tell application "Microsoft Word"
                set out to ""
                set n to count Word comments of active document
                if n > 100 then set n to 100
                repeat with i from 1 to n
                    set c to Word comment i of active document
                    set out to out & (author of c) & tab & (content of comment text of c) & tab & ((start of content of scope of c) as text) & linefeed
                end repeat
                return out
            end tell
            """) ?? ""
            let list = r.split(separator: "\n").compactMap { line -> Comment? in
                let p = line.components(separatedBy: "\t")
                guard p.count >= 3, let start = Int(p[2]) else { return nil }
                return Comment(author: p[0], text: p[1], start: start)
            }
            DispatchQueue.main.async { completion(list) }
        }
    }
    func goToOffset(_ offset: Int, completion: @escaping @MainActor () -> Void) {
        queue.async {
            _ = self.run("tell application \"Microsoft Word\" to select (create range active document start \(offset) end \(offset))")
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { completion() }
        }
    }

    nonisolated private static let automation = WordAutomationState()

    nonisolated private func run(_ source: String) -> String? {
        // No AEDeterminePermissionToAutomateTarget: on this Mac it never returned, even when told not to wait (it sat on a
        // semaphore inside AE), and every Word command hung behind it (4 Oct 2026). The script itself brings up macOS's
        // question the first time; a refusal (-1743) is explained below.
        // The first script brings up macOS's question, "TurnOver wants to control Microsoft Word", and the question
        // lasts only as long as the script waits: at 5 s it vanished while a tester arrowed to Allow (
        // 5 Oct 2026). Until Word has answered once, wait as long as the user needs, and say what is being asked.
        let request = Self.automation.begin()
        let first = request.isFirst
        if first {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                guard Self.automation.isPending(request), NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.UserNotificationCenter").contains(where: { !$0.isTerminated }) else { return }
                Speech.speakMessage(String(localized: "macOS is asking whether TurnOver may control Microsoft Word. Choose Allow; there is no hurry.", comment: "Spoken message"))
            }
        }
        var error: NSDictionary?
        let result = NSAppleScript(source: "with timeout of \(first ? 300 : 5) seconds\n\(source)\nend timeout")?.executeAndReturnError(&error)
        let refused = Self.automation.finish(request, succeeded: error == nil,
                                             refused: (error?[NSAppleScript.errorNumber] as? Int) == -1743)
        if let error {
            // The number only: the message can quote the document's own text (a code review on 18 Oct 2026).
            Log.warning("Word script error \(error[NSAppleScript.errorNumber] ?? "?")")
            // Refused (errAEEventNotPermitted, -1743): say why, once in a while, not fail in silence.
            if refused {
                DispatchQueue.main.async {
                    Speech.speakMessage(String(localized: "TurnOver needs permission to control Word. In System Settings, Privacy and Security, Automation, turn on Microsoft Word under TurnOver.", comment: "Spoken message"))
                }
            }
            return nil
        }
        return result?.stringValue
    }
}
