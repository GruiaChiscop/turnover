// SPDX-License-Identifier: GPL-3.0-or-later
// Colour wells (SwiftUI's ColorPicker, NSColorWell, a web page's colour field): the colour in words. The well's value
// is written for programs, and VoiceOver reads it out as it stands. Seen on macOS 27.2.1, 16 Dec 2026:
//   "rgb 0.2 0.5 0.3 0.5", "cmyk 1 0 0 0 1"   the parts, the last one the opacity
//   "System systemBlueColor"                  a colour list and the colour's name in it
//   "#$customDynamic 895041B2-…"              one that changes with light and dark, as SwiftUI's own Color.red is;
//                                             the identifier is all the app gives, so the colour can't be known
//   "pattern"                                 an image
import AppKit

/// Not on the main actor: the pointer reader asks from its own queue.
nonisolated public enum ColorWell {
    /// What to say for a well's value; nil when it holds nothing a person could use.
    public static func words(_ value: String) -> String? {
        if value.hasPrefix("#$") { return nil }
        let parts = value.split(separator: " ", maxSplits: 1).map(String.init)
        guard parts.count == 2 else { return value.isEmpty ? nil : value }
        let numbers = parts[1].split(separator: " ").compactMap { Double($0) }.map { CGFloat($0) }
        switch (parts[0].lowercased(), numbers.count) {
        case ("rgb", 3...4):
            return named(CGColor(srgbRed: numbers[0], green: numbers[1], blue: numbers[2], alpha: 1), opacity: numbers.count == 4 ? numbers[3] : 1)
        case ("cmyk", 4...5):
            return named(CGColor(genericCMYKCyan: numbers[0], magenta: numbers[1], yellow: numbers[2], black: numbers[3], alpha: 1), opacity: numbers.count == 5 ? numbers[4] : 1)
        default: break
        }
        if let listed = NSColor(catalogName: parts[0], colorName: parts[1]), let rgb = listed.usingColorSpace(.sRGB), let words = named(rgb.cgColor, opacity: 1) { return words }
        // A list TurnOver can't open, the app's own say: the colour's name there, but not a name out of the code.
        return parts[0] == "System" ? nil : parts[1]
    }

    private static func named(_ colour: CGColor, opacity: CGFloat) -> String? {
        guard let english = FormatField.name(ofColour: colour) else { return nil }
        let name = TextFormat.colour(english)
        guard opacity < 0.995 else { return name }
        return String(localized: "\(name), \(String(Int((opacity * 100).rounded()))) percent opaque", comment: "A colour well's colour: the colour, then how opaque it is (green, 50 percent opaque)")
    }
}
