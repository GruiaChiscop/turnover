// SPDX-License-Identifier: GPL-3.0-or-later
// Browse mode: a page whose headings came without their levels.
//
// Chromium gives a page's whole tree, heading levels included, about two seconds after a screen reader asks for it, and
// until then a heading is only "heading". The page's copy, read 0.2 s after Brave or Claude came to the front, kept that
// until something else had it read again. Once the levels never came: TurnOver had asked while VoiceOver was still
// quitting, which took it over six seconds, and Claude said "heading" for eleven minutes; asked only once for each app,
// it was not asked again (15 Dec 2026, macOS 27.2.1; that VoiceOver's quitting undid the request is inferred).
import Foundation
import ApplicationServices
import TurnOverAX

extension BrowseModeDocument {
    private static let lookEvery = 0.25
    /// Asking starts Chromium's two seconds over, so it is not asked more often than this.
    private static let looksBetweenAsks = 16
    private static let mostLooks = 96

    /// After each reading of the page: with no level known, one heading is asked for its own until it has it, and the page
    /// is read again then.
    func awaitHeadingLevels() {
        guard !awaitingHeadingLevels, buffer.headingWithoutLevel != nil else { return }
        awaitingHeadingLevels = true
        lookForHeadingLevel(look: 1, epoch: pageGeneration)
    }

    private func lookForHeadingLevel(look: Int, epoch: Int) {
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.lookEvery) { [weak self] in
            guard let self else { return }
            guard look <= Self.mostLooks, pageGeneration == epoch, let heading = buffer.headingWithoutLevel else {
                awaitingHeadingLevels = false
                return
            }
            // In another app or page nothing is asked; the looking goes on when this one is back.
            guard API.focusTreeInterceptor === self, !pageSilent, !buffer.isLoading else {
                return lookForHeadingLevel(look: look, epoch: epoch)
            }
            if let level = heading.attr(kAXValueAttribute) as? NSNumber, level.intValue >= 1 {
                Log.io("browse mode: the headings have their levels after \(Double(look) * Self.lookEvery) s; the page is read again")
                awaitingHeadingLevels = false
                buffer.build()
                return
            }
            if look % Self.looksBetweenAsks == 0 {
                Log.io("browse mode: the headings still have no levels; the app is asked for its whole tree again")
                Self.askForWholeTree(pid: webArea.pid)
                buffer.build()   // the heading looked at may be gone from the page
            }
            lookForHeadingLevel(look: look + 1, epoch: epoch)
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
