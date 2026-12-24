// SPDX-License-Identifier: GPL-3.0-or-later
// The order an app asks for its items to be read in (SwiftUI's accessibilitySortPriority, AppKit's
// accessibilityChildrenInNavigationOrder), from the public AXChildrenInNavigationOrder attribute.
//
// Nearly every element answers that attribute, asked for or not: AppKit fills it in by sorting the children by where they
// are. So an answer unlike AXChildren is not yet a request. One that goes against the screen is: an item put before another
// that is plainly above it, or plainly left of it on the same line. Measured 24 Dec 2026, macOS 27.2: of 3,268 elements in
// Finder, Safari, Spotify, Claude, WhatsApp, Pages and System Settings, 177 had an order unlike AXChildren and none of them
// went against the screen; in Accessibility Lab only the accessibilitySortPriority sample did.
import ApplicationServices
import TurnOverAX

package enum AppReadingOrder {
    /// The children in the order the app asks for, or nil when it asks for none: the caller's own order stands.
    /// `kids` is the element's AXChildren, already read.
    static func requested(by e: AXUIElement, children kids: [AXUIElement]) -> [AXUIElement]? {
        // Past 200 the frames cost too much for a key press, and such a container is a list with its own rows.
        guard (2...200).contains(kids.count) else { return nil }
        let asked = e.elements(AXNavigationChildren.navigationAttribute)
        // Only the same items in another order: anything missing or new would lose an item from the cursor's way.
        guard asked.count == kids.count, !zip(asked, kids).allSatisfy({ $0.isSame($1) }),
              Set(asked.map(ElementKey.init)) == Set(kids.map(ElementKey.init)) else { return nil }
        if let known = answers.first(where: { $0.container.isSame(e) && Date().timeIntervalSince($0.at) < keptSeconds
            && $0.asked.count == asked.count && zip($0.asked, asked).allSatisfy { $0.isSame($1) } }) {
            return known.isRequest ? asked : nil
        }
        let frames = asked.map { ObjectNavigator.skippedRoles.contains($0.role) ? nil : TurnOverObject.frame($0) }
        let isRequest = goesAgainstScreen(frames)
        answers.removeAll { $0.container.isSame(e) }
        answers.append((e, asked, isRequest, Date()))
        if answers.count > 8 { answers.removeFirst() }
        if isRequest { Log.io("reading order: the app's own, \(asked.count) items in \(e.role)") }
        return isRequest ? asked : nil
    }

    /// The last few containers asked. The order itself is asked again each time; only whether it goes against the screen is
    /// kept, as that reads a role and a frame for every child. Kept through focus changes too, as the focus follows the
    /// cursor: walks after a pause took 69 ms on a page of 64 items (24 Dec 2026).
    private static let keptSeconds: TimeInterval = 10
    private static var answers: [(container: AXUIElement, asked: [AXUIElement], isRequest: Bool, at: Date)] = []
    package static func forget() { answers = [] }

    /// Whether items in this order go back up the screen, or back left along a line.
    nonisolated package static func goesAgainstScreen(_ frames: [CGRect?]) -> Bool {
        let shown = frames.compactMap { $0 }.filter { $0.width > 1 && $0.height > 1 }
        return shown.indices.contains { later in shown[..<later].contains { isPlainlyBefore(shown[later], $0) } }
    }

    /// Items that overlap, or are only nearly level (Spotify's text beside its taller buttons), say nothing.
    nonisolated private static func isPlainlyBefore(_ a: CGRect, _ b: CGRect) -> Bool {
        if a.maxY <= b.minY + 1 { return true }
        return abs(a.midY - b.midY) <= 0.25 * min(a.height, b.height) && a.maxX <= b.minX + 1
    }
}
