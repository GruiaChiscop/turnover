// SPDX-License-Identifier: GPL-3.0-or-later
// Spotify (#226): announce playback shortcuts in focus mode. Browse mode and text fields keep their keys.
import AppKit
import ApplicationServices
import Foundation
import TurnOverAX

package final class SpotifyAppModule: AppModule {
    package static let bundleID = "com.spotify.client"

    package required init(pid: pid_t, bundleIdentifier: String, appName: String) {
        super.init(pid: pid, bundleIdentifier: bundleIdentifier, appName: appName)
        script("spotify_volumeUp", String(localized: "Sends Spotify's volume up shortcut and says louder", comment: "A command, as the key list and keyboard help say it"),
               gestures: ["kb:command+upArrow"], category: "Spotify") { gesture in
            Self.sendShortcut(gesture, to: pid, cue: String(localized: "louder", comment: "Spotify volume up shortcut"))
        }.isAvailable = Self.playbackShortcutIsAvailable
        script("spotify_volumeDown", String(localized: "Sends Spotify's volume down shortcut and says quieter", comment: "A command, as the key list and keyboard help say it"),
               gestures: ["kb:command+downArrow"], category: "Spotify") { gesture in
            Self.sendShortcut(gesture, to: pid, cue: String(localized: "quieter", comment: "Spotify volume down shortcut"))
        }.isAvailable = Self.playbackShortcutIsAvailable
        script("spotify_previousTrack", String(localized: "Sends Spotify's previous track shortcut and says previous track", comment: "A command, as the key list and keyboard help say it"),
               gestures: ["kb:command+leftArrow"], category: "Spotify") { gesture in
            Self.sendShortcut(gesture, to: pid, cue: String(localized: "previous track", comment: "Spotify previous track shortcut"))
        }.isAvailable = Self.playbackShortcutIsAvailable
        script("spotify_nextTrack", String(localized: "Sends Spotify's next track shortcut and says next track", comment: "A command, as the key list and keyboard help say it"),
               gestures: ["kb:command+rightArrow"], category: "Spotify") { gesture in
            Self.sendShortcut(gesture, to: pid, cue: String(localized: "next track", comment: "Spotify next track shortcut"))
        }.isAvailable = Self.playbackShortcutIsAvailable
    }

    package override func objectClass(for element: AXUIElement, role: Role, subrole: String?) -> TurnOverObject.Type? {
        role == .slider && SpotifyVolume.percent(of: element) != nil ? SpotifyVolume.self : super.objectClass(for: element, role: role, subrole: subrole)
    }

    private static func playbackShortcutIsAvailable() -> Bool {
        guard API.focusTreeInterceptor?.passThrough != false else { return false }
        guard let focus = API.focusObject else { return true }
        // Spotify's search is an editable AXComboBox, which can have a caret without the editable state.
        return focus.role != .comboBox && !(focus is EditableText) && !focus.states.contains(.editable)
    }

    private static func sendShortcut(_ gesture: KeyboardGesture, to pid: pid_t, cue: String) {
        gesture.send()
        guard Core.active, NSWorkspace.shared.frontmostApplication?.processIdentifier == pid else { return }
        Speech.speakMessage(cue)
    }
}

/// The volume, from 0 to 1. Spotify describes it as a time, "0:00" at full volume (1.3.13, 15 Dec 2026); it is said as a
/// percentage. The progress slider counts milliseconds and its "0:06/3:05" is right.
package final class SpotifyVolume: Slider {
    package static func percent(of element: AXUIElement) -> String? {
        guard let value = element.attr(kAXValueAttribute) as? NSNumber,
              (element.attr(kAXMinValueAttribute) as? NSNumber)?.doubleValue == 0,
              (element.attr(kAXMaxValueAttribute) as? NSNumber)?.doubleValue == 1,
              element.string(kAXValueDescriptionAttribute)?.contains("/") != true,
              let percent = Int(exactly: (value.doubleValue * 100).rounded()) else { return nil }
        return Phrases.percent(percent)
    }
    package override var value: String? { Self.percent(of: element) ?? super.value }
    package override func valueNow() -> String? { Self.percent(of: element) ?? super.valueNow() }
}
