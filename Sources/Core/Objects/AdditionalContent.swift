// SPDX-License-Identifier: GPL-3.0-or-later
// More about an item than its name and value, that an app gives apart from them (SwiftUI's accessibilityCustomContent,
// AppKit's accessibilityCustomContent). As VoiceOver does (macOS 27.2.1, read in its code, 16 Dec 2026): what the app
// marks as of high importance is said with the name; of the rest, only that there is more.
import Accessibility
import ApplicationServices
import Foundation
import TurnOverAX

package struct AdditionalContent: Equatable {
    package var label: String
    package var value: String
    package var important: Bool
    package var words: String { [label, value].filter { !$0.isEmpty }.joined(separator: ", ") }

    /// Far more than any item's details need: another app's data is not unpacked without end.
    private static let sizeLimit = 262_144

    /// The item's details, in the app's order. Empty in a page being read from a snapshot, which doesn't collect them.
    package static func of(_ element: AXUIElement) -> [AdditionalContent] {
        guard AXSnapshot.current == nil, let data = element.attr("AXCustomContent") as? Data else { return [] }
        return unpack(data)
    }

    /// On the Mac the attribute is an archive of Accessibility's own AXCustomContent objects (macOS 27.2.1, 16 Dec 2026).
    /// Only the classes such an archive needs are allowed out of it; anything else gives no details.
    package static func unpack(_ data: Data) -> [AdditionalContent] {
        guard data.count <= sizeLimit else { return [] }
        let classes: [AnyClass] = [NSArray.self, AXCustomContent.self, NSAttributedString.self, NSDictionary.self, NSString.self, NSNumber.self]
        guard let items = try? NSKeyedUnarchiver.unarchivedObject(ofClasses: classes, from: data) as? [AXCustomContent] else { return [] }
        let clean = { (s: String) in s.trimmingCharacters(in: .whitespacesAndNewlines) }
        return items.map { AdditionalContent(label: clean($0.label), value: clean($0.value), important: $0.importance == .high) }
            .filter { !$0.words.isEmpty }
    }
}
