// SPDX-License-Identifier: GPL-3.0-or-later
// Browse mode: a page whose headings came without their levels.
//
// Chromium gives a page's whole tree, heading levels included, two seconds after AXEnhancedUserInterface is set, and
// until then a heading is only "heading". The request can be lost: Chromium ignores it while VoiceOver is on, and drops
// it when VoiceOver goes off or clears the attribute (chrome_browser_application_mac.mm, read 15 Dec 2026). TurnOver
// asked once for each app, so Claude said "heading" for eleven minutes (macOS 27.2.1). No notification comes with the
// levels (tried in Brave three times), so the copy itself tells: without levels it is not whole, and the app is asked
// again and the page read once more when the answer is due.
import Foundation
import ApplicationServices
import TurnOverAX

extension BrowseModeDocument {
    /// Chromium's two seconds, and a little for the tree to come. Asking again sooner would start them over.
    package static var wholeTreeDelay = 2.5
    /// Each request without an answer doubles the wait, up to this.
    private static let longestWait = 40.0

    /// After each reading of the page.
    func askForMissingHeadingLevels() {
        guard buffer.headingWithoutLevel else { headingLevelWait = nil; return }
        guard !awaitingHeadingLevels else { return }
        let wait = headingLevelWait ?? Self.wholeTreeDelay
        headingLevelWait = min(wait * 2, Self.longestWait)
        awaitingHeadingLevels = true
        Log.io("browse mode: the page's headings have no levels; the app is asked for its whole tree, and the page read again in \(wait) s")
        Self.askForWholeTree(pid: webArea.pid)
        DispatchQueue.main.asyncAfter(deadline: .now() + wait) { [weak self] in
            guard let self else { return }
            awaitingHeadingLevels = false
            guard API.focusTreeInterceptor === self, !pageSilent else {
                buffer.isDirty = true   // read again when the page is back
                return
            }
            buffer.build()
        }
    }

    /// Off the main thread: an app can take its time to answer.
    private static func askForWholeTree(pid: pid_t) {
        DispatchQueue.global(qos: .userInitiated).async {
            let app = AXUIElementCreateApplication(pid)
            AXUIElementSetMessagingTimeout(app, 1.0)
            _ = app.set("AXEnhancedUserInterface", kCFBooleanTrue)
            _ = app.set("AXManualAccessibility", kCFBooleanTrue)
        }
    }
}
