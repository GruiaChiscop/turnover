// SPDX-License-Identifier: GPL-3.0-or-later
// SwiftUI gives its controls the app's own label, hint, traits and actions only once something has asked the group
// around the page for its children. TurnOver goes straight to the control the app focuses as its window opens, before
// anything has asked: a field labelled "Kind of coffee" was said by its placeholder, "Wrong name one", and rightly
// after a Tab away and back (macOS 27.2.1, 24 Dec 2026). So the groups around a new focus are asked, each once.
//
// Measured then, in two SwiftUI apps: only the page's own group helps, not the scroll area in it nor the split group
// around it; how many children it has is question enough; the first answer took 2 to 19 ms, later ones about 1 ms or
// less. A sheet has a group of its own. A page changed in the same window had its labels at once.
import ApplicationServices
import Foundation
import TurnOverAX

package struct GroupsAsked {
    /// The longest all of one focus's groups are waited for. A question sent is acted on by the app even when its answer
    /// is not waited for, so a group is not asked again; and it is well under what counts as an app that has stopped.
    static let patience: TimeInterval = 0.25
    /// Enough for the windows open at a time. Forgetting them all costs one more question for each.
    static let limit = 500

    private var asked: Set<ElementKey> = []
    package init() {}

    /// Asks those of `ancestors`, nearest first, that are groups not asked before. Whether any was: what has been read
    /// of the focus may then be out of date. Nothing in a web page is asked: its labels do not wait for this, and a
    /// page has many groups.
    package mutating func ask(_ ancestors: [TurnOverObject]) -> Bool {
        if ancestors.contains(where: { $0.axRole == "AXWebArea" }) { return false }
        let deadline = Date().addingTimeInterval(Self.patience)
        var any = false
        for group in ancestors where group.axRole == kAXGroupRole {
            let key = ElementKey(group.element)
            if asked.contains(key) { continue }
            let left = deadline.timeIntervalSinceNow
            guard left > 0.01 else { break }
            AXUIElementSetMessagingTimeout(group.element, Float(left))
            let answer = group.element.attributeValueCountResult(kAXChildrenAttribute)
            AXUIElementSetMessagingTimeout(group.element, 0)
            guard answer.wasAttempted else { break }   // the app is being left alone; asked at a later focus
            if asked.count >= Self.limit { asked.removeAll() }
            asked.insert(key)
            any = true
        }
        return any
    }
}
