// SPDX-License-Identifier: GPL-3.0-or-later
// The recogniser checked with made-up touches: run with --self-test (TurnOver's build runs it).
import Foundation

enum SelfTest {
    static func run() -> Int32 {
        var failed = 0
        func expect(_ got: [Gesture], _ want: [Gesture], _ what: String) {
            if got != want { failed += 1; FileHandle.standardError.write(Data("\(what): got \(got), wanted \(want)\n".utf8)) }
        }
        func touch(_ r: Recogniser, _ path: [(Double, [Finger])], end: Double) -> [Gesture] {
            var g: [Gesture] = []
            for (t, f) in path { g += r.frame(f, at: t) }
            g += r.frame([], at: end)
            return g
        }
        let f = { (id: Int32, x: Float, y: Float) in Finger(id: id, x: x, y: y) }

        var r = Recogniser()
        var g = touch(r, [(0, [f(1, 0.5, 0.5)]), (0.1, [f(1, 0.501, 0.5)])], end: 0.12)
        g += r.flushTaps(at: 0.6)
        expect(g, [.tap(fingers: 1)], "one tap")

        r = Recogniser()
        g = touch(r, [(0, [f(1, 0.5, 0.5)])], end: 0.1)
        g += touch(r, [(0.25, [f(2, 0.5, 0.5)])], end: 0.33)
        g += r.flushTaps(at: 1)
        expect(g, [.doubleTap(fingers: 1)], "double tap")

        r = Recogniser()
        g = touch(r, [(0, [f(1, 0.3, 0.5)]), (0.1, [f(1, 0.4, 0.5)]), (0.2, [f(1, 0.55, 0.5)])], end: 0.22)
        expect(g, [.flick(direction: "right", fingers: 1)], "flick right")

        r = Recogniser()
        g = touch(r, [(0, [f(1, 0.4, 0.6), f(2, 0.6, 0.6)]), (0.1, [f(1, 0.4, 0.45), f(2, 0.6, 0.45)])], end: 0.15)
        expect(g, [.flick(direction: "down", fingers: 2)], "two-finger flick down")

        r = Recogniser()   // two fingers turning anticlockwise by about 70 degrees: two steps
        g = touch(r, [(0, [f(1, 0.4, 0.5), f(2, 0.6, 0.5)]), (0.2, [f(1, 0.43, 0.43), f(2, 0.57, 0.57)]), (0.5, [f(1, 0.47, 0.41), f(2, 0.53, 0.59)])], end: 0.6)
        expect(g, [.rotate(clockwise: false), .rotate(clockwise: false)], "turn anticlockwise")

        r = Recogniser()   // the same turn done quickly is one step, not two
        g = touch(r, [(0, [f(1, 0.4, 0.5), f(2, 0.6, 0.5)]), (0.05, [f(1, 0.43, 0.43), f(2, 0.57, 0.57)]), (0.08, [f(1, 0.47, 0.41), f(2, 0.53, 0.59)])], end: 0.1)
        expect(g, [.rotate(clockwise: false)], "a quick turn")

        r = Recogniser()   // a flick a little aslant ends on the line it set off along
        g = touch(r, [(0, [f(1, 0.3, 0.8)]), (0.2, [f(1, 0.35, 0.4)])], end: 0.22)
        expect(g, [.flick(direction: "down", fingers: 1)], "flick down")
        if r.lastFlickTo != (0.3, 0.4) { failed += 1; FileHandle.standardError.write(Data("flick place: got \(r.lastFlickTo)\n".utf8)) }

        r = Recogniser()   // one finger resting, then moving: explore
        g = touch(r, [(0, [f(1, 0.2, 0.2)]), (0.3, [f(1, 0.2, 0.2)]), (0.5, [f(1, 0.3, 0.2)])], end: 0.8)
        expect(g, [.explore(x: 0.2, y: 0.2), .explore(x: 0.3, y: 0.2), .exploreEnd], "explore")

        r = Recogniser()   // two fingers back and forth: scrub
        var path: [(Double, [Finger])] = []
        for (i, x) in [0.40, 0.50, 0.40, 0.50, 0.40, 0.50].enumerated() { path.append((Double(i) * 0.1, [f(1, Float(x), 0.5), f(2, Float(x) + 0.1, 0.5)])) }
        g = touch(r, path, end: 0.7)
        expect(g, [.scrub], "scrub")

        r = Recogniser()   // a tap is given out with its own place, not that of the tap that followed it
        g = touch(r, [(0, [f(1, 0.2, 0.3)])], end: 0.1)
        g += r.flushTaps(at: 0.6)
        if r.lastTapAt != (0.2, 0.3) { failed += 1; FileHandle.standardError.write(Data("tap place: got \(r.lastTapAt)\n".utf8)) }
        expect(g, [.tap(fingers: 1)], "a tap with its place")

        // One finger resting, another tapping: a split tap, and the first goes on exploring.
        let rest: [(Double, [Finger])] = [(0, [f(1, 0.3, 0.3)]), (0.3, [f(1, 0.3, 0.3)])]
        r = Recogniser()
        g = touch(r, rest + [(0.5, [f(1, 0.3, 0.3), f(2, 0.6, 0.3)]), (0.6, [f(1, 0.3, 0.3)]), (0.8, [f(1, 0.4, 0.3)])], end: 1)
        expect(g, [.explore(x: 0.3, y: 0.3), .splitTap, .explore(x: 0.4, y: 0.3), .exploreEnd], "split tap")

        r = Recogniser()   // a second finger that rests is not a tap
        g = touch(r, rest + [(0.5, [f(1, 0.3, 0.3), f(2, 0.6, 0.3)]), (1.2, [f(1, 0.3, 0.3)])], end: 1.4)
        expect(g, [.explore(x: 0.3, y: 0.3), .exploreEnd], "a second finger resting")

        r = Recogniser()   // two split taps, the second finger on either side of the first: no turn between them
        g = touch(r, rest + [(0.5, [f(1, 0.3, 0.3), f(2, 0.6, 0.3)]), (0.6, [f(1, 0.3, 0.3)]),
                             (0.8, [f(1, 0.3, 0.3), f(3, 0.3, 0.7)]), (0.9, [f(1, 0.3, 0.3)])], end: 1)
        expect(g, [.explore(x: 0.3, y: 0.3), .splitTap, .splitTap, .exploreEnd], "two split taps")

        print(failed == 0 ? "trackpad-gestures self-test: all passed" : "trackpad-gestures self-test: \(failed) failed")
        return failed == 0 ? 0 : 1
    }
}
