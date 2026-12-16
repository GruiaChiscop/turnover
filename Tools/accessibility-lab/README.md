# Accessibility Lab

A small SwiftUI app, for developers only, with SwiftUI's control styles and accessibility modifiers, one page for each
kind. It shows what an app's own accessibility work comes to in TurnOver. Nothing here ships, and `build.sh` at the
root does not build it. It needs macOS 26.

```bash
Tools/accessibility-lab/build.sh --open labels
```

The pages: `toggles`, `pickers`, `buttons`, `values`, `text`, `containers`, `labels`, `traits`, `actions`, `rotors`,
`notifications`. Command-1 to Command-9 and the Page menu change page; the Post menu sends each notification from any
page, 2 seconds after it is chosen. A caption above each sample names the code behind it.

To read the page that is open, without starting TurnOver (attributes, the words said, the hint, the actions):

```bash
swift build -c release --scratch-path ~/Library/Developer/TurnOver/build-lab --product turnover-coretest
$(swift build -c release --scratch-path ~/Library/Developer/TurnOver/build-lab --show-bin-path)/turnover-coretest --say-window com.turnover.accessibility-lab
```

## What was found (macOS 27.2.1, 15 Dec 2026)

Read from the accessibility tree and from TurnOver's speech builder, not heard, except `ColorPicker`: TurnOver was
running on that page on 16 Dec 2026, and its log has the words in the table.

| What the app does | What arrives | What TurnOver does |
| --- | --- | --- |
| `AccessibilityNotification.Announcement` | `AXAnnouncementKey` is an attributed string | Reads only a plain string, so it says nothing |
| `NSAccessibility.post` with a priority | `AXPriorityKey` 10, 50 or 90 | Ignores the priority |
| `AccessibilityFocusState` | `AXLayoutChanged` with `AXElementToFocusForLayoutChange` | Ignores the element |
| `accessibilityCustomContent` | `AXCustomContent` is a keyed archive of `AXCustomContent` objects | Expects an array, so "no additional content" |
| `accessibilityRotor` | `AXCustomRotors`, a label and a type each | Not used |
| `accessibilityHint` | `AXHelp`, the same as `help`; with both, `help` wins | Says its own hint for the role instead |
| `accessibilityValue` on a toggle or a shape | `AXValueDescription` | Read only for sliders, progress bars and steppers |
| `accessibilitySortPriority` | Only `AXChildrenInNavigationOrder` is in that order | Reads `AXChildren` |
| `speechSpellsOutCharacters`, `speechAdjustedPitch`, `speechAlwaysIncludesPunctuation` | `AXSpellOut`, `AXPitch`, `AXPunctuation` in the attributed string | Not used |
| `List` row with `badge` | The text's value is the badge, its description the words | The row is "1", without its name |
| `ColorPicker` | The value is an internal identifier; for `Color.red` it has no colour in it | Said the identifier; now says the colour and how opaque it is ("red", "green, 50 percent opaque"), and nothing for `Color.red` |
| `pickerStyle(.radioGroup)` and `.inline` | Both `AXSelected` and a value of 1 | "selected, checked" |
| `.isModal` | Everything else leaves the tree while it shows | Nothing to do |

A rotor's items come from the parameterized attribute `AXResultsForSearchPredicate` on the element that has the rotor,
with `AXSearchKey` an array holding the rotor's label, `AXDirection` and `AXResultsLimit`. Each result has its words
(`AXSearchResultDescriptionOverride`) and a token (`AXSearchResultLoader`); the token sent back in the same question
gives the item after it. For SwiftUI's rotors no element came back, and how to go from the token to the element
(`AXLoadSearchResult`, probably) is still to be found.
