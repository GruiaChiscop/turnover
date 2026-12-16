// SPDX-License-Identifier: GPL-3.0-or-later
// SwiftUI's accessibility modifiers. Words an app gives are ones no reader would make up ("Coffee strength"), so it is
// plain where each of them went.
import SwiftUI
import Accessibility

struct LabelsPage: View {
    @Namespace private var space
    @State private var strength = 3

    var body: some View {
        Sample("accessibilityLabel on an icon Button") { Button {} label: { Image(systemName: "gear") }.accessibilityLabel("Coffee settings") }
        Sample("accessibilityLabel over a Button's own title") { Button("X") {}.accessibilityLabel("Close the kettle") }
        Sample("accessibilityHint") { Button("Brew") {}.accessibilityHint("Starts the kettle") }
        Sample("help") { Button("Brew") {}.help("A tool tip about brewing") }
        Sample("accessibilityHint and help") { Button("Brew") {}.accessibilityHint("Starts the kettle").help("A tool tip about brewing") }
        Sample("accessibilityHint on a Text") { Text("Kettle").accessibilityHint("Made of steel") }
        Sample("accessibilityHint on a Toggle") { Toggle("Keep warm", isOn: .constant(true)).accessibilityHint("Uses more power") }
        Sample("accessibilityHint on a TextField") { TextField("Bean", text: .constant("Arabica")).accessibilityHint("The kind of bean") }
        Sample("accessibilityValue on a Text") { Text("Coffee strength").accessibilityValue("3 of 5") }
        Sample("accessibilityValue on a Button") { Button("Coffee strength") {}.accessibilityValue("3 of 5") }
        Sample("accessibilityValue on a Toggle") { Toggle("Keep warm", isOn: .constant(true)).accessibilityValue("Warm for an hour") }
        Sample("label, value and hint on a shape") {
            Circle().frame(width: 20, height: 20).accessibilityElement().accessibilityLabel("Lamp").accessibilityValue("Green").accessibilityHint("Shows the state")
        }
        Sample("accessibilityInputLabels") { Button("Brew") {}.accessibilityInputLabels(["Make coffee"]) }
        Sample("accessibilityIdentifier") { Button("Brew") {}.accessibilityIdentifier("brew-button") }
        Sample("accessibilityHidden") { Text("Never read this").accessibilityHidden(true) }
        Sample("accessibilityElement(children: .combine)") { HStack { Text("Beans"); Text("250 grams"); Button("Order") {} }.accessibilityElement(children: .combine) }
        Sample("accessibilityElement(children: .ignore), label") { HStack { Text("Beans"); Text("250 grams") }.accessibilityElement(children: .ignore).accessibilityLabel("Beans, a quarter kilo") }
        Sample("accessibilityElement(children: .contain), label") { HStack { Text("Beans"); Text("250 grams") }.accessibilityElement(children: .contain).accessibilityLabel("Stock") }
        Sample("accessibilityLabeledPair") {
            HStack {
                Text("Roast").accessibilityLabeledPair(role: .label, id: "roast", in: space)
                Text("Dark").accessibilityLabeledPair(role: .content, id: "roast", in: space)
            }
        }
        Sample("accessibilityLinkedGroup") {
            HStack {
                Button("Grinder") {}.accessibilityLinkedGroup(id: "linked", in: space)
                Button("Filter") {}.accessibilityLinkedGroup(id: "linked", in: space)
            }
        }
        Sample("accessibilitySortPriority, second first") {
            HStack { Text("Read second"); Text("Read first").accessibilitySortPriority(1) }.accessibilityElement(children: .contain)
        }
        Sample("accessibilityHeading(.h2)") { Text("Kinds of coffee").accessibilityAddTraits(.isHeader).accessibilityHeading(.h2) }
        Sample("accessibilityCustomContent") {
            Text("Espresso").accessibilityCustomContent("Caffeine", "64 milligrams").accessibilityCustomContent("Origin", "Brazil", importance: .high)
        }
        Sample("accessibilityRepresentation, a Slider") {
            Text("Strength bar").accessibilityRepresentation { Slider(value: .constant(3), in: 0...5) { Text("Strength") } }
        }
        Sample("accessibilityChildren") {
            Rectangle().frame(width: 60, height: 20).accessibilityLabel("Chart").accessibilityChildren { HStack { Text("Monday, 2 cups"); Text("Tuesday, 4 cups") } }
        }
        Sample("accessibilityChartDescriptor") { Rectangle().frame(width: 60, height: 20).accessibilityElement().accessibilityLabel("Cups a day").accessibilityChartDescriptor(CupsChart()) }
        Sample("accessibilityTextContentType(.sourceCode)") { Text("let cups = 2").accessibilityTextContentType(.sourceCode) }
        Sample("speechSpellsOutCharacters") { Text("KLM").speechSpellsOutCharacters() }
        Sample("speechAlwaysIncludesPunctuation") { Text("Wait, stop!").speechAlwaysIncludesPunctuation() }
        Sample("speechAdjustedPitch") { Text("Higher voice").speechAdjustedPitch(0.5) }
        Sample("accessibilityRespondsToUserInteraction(false)") { Text("Not interactive").accessibilityRespondsToUserInteraction(false) }
    }
}

struct CupsChart: AXChartDescriptorRepresentable {
    func makeChartDescriptor() -> AXChartDescriptor {
        AXChartDescriptor(title: "Cups a day", summary: "More on Tuesday",
                          xAxis: AXCategoricalDataAxisDescriptor(title: "Day", categoryOrder: ["Monday", "Tuesday"]),
                          yAxis: AXNumericDataAxisDescriptor(title: "Cups", range: 0...5, gridlinePositions: []) { "\(Int($0)) cups" },
                          additionalAxes: [],
                          series: [AXDataSeriesDescriptor(name: "Cups", isContinuous: false, dataPoints: [.init(x: "Monday", y: 2), .init(x: "Tuesday", y: 4)])])
    }
}

struct TraitsPage: View {
    @State private var modal = false
    private let traits: [(String, AccessibilityTraits)] = [
        ("isButton", .isButton), ("isHeader", .isHeader), ("isSelected", .isSelected), ("isLink", .isLink),
        ("isSearchField", .isSearchField), ("isImage", .isImage), ("playsSound", .playsSound), ("isKeyboardKey", .isKeyboardKey),
        ("isStaticText", .isStaticText), ("isSummaryElement", .isSummaryElement), ("updatesFrequently", .updatesFrequently),
        ("startsMediaSession", .startsMediaSession), ("allowsDirectInteraction", .allowsDirectInteraction),
        ("causesPageTurn", .causesPageTurn), ("isToggle", .isToggle), ("isTabBar", .isTabBar),
    ]

    var body: some View {
        ForEach(traits, id: \.0) { name, trait in
            Sample("Text, accessibilityAddTraits(.\(name))") { Text("Item").accessibilityAddTraits(trait) }
        }
        // Behind a button: while it shows, SwiftUI takes everything else on the page out of the accessibility tree.
        Sample("accessibilityAddTraits(.isModal), on a group") {
            Button("Show the modal group") { modal = true }
            if modal {
                VStack { Text("Item"); Button("Close the modal group") { modal = false } }
                    .accessibilityElement(children: .contain).accessibilityAddTraits(.isModal)
            }
        }
        Sample("Button, accessibilityAddTraits(.isSelected)") { Button("Item") {}.accessibilityAddTraits(.isSelected) }
        Sample("Button, accessibilityAddTraits([.isToggle, .isSelected])") { Button("Item") {}.accessibilityAddTraits([.isToggle, .isSelected]) }
        Sample("Button, accessibilityRemoveTraits(.isButton)") { Button("Item") {}.accessibilityRemoveTraits(.isButton) }
        Sample("Text, isButton and isSelected") { Text("Item").accessibilityAddTraits([.isButton, .isSelected]) }
    }
}

struct ActionsPage: View {
    @State private var last = "nothing yet"
    @State private var stars = 3

    var body: some View {
        Text("Last action: \(last)")
        Sample("accessibilityAction(default)") { Text("Song").accessibilityAction { last = "default" } }
        Sample("accessibilityAction(named:) twice") {
            Text("Song").accessibilityAction(named: "Add to queue") { last = "queue" }.accessibilityAction(named: "Love") { last = "love" }
        }
        Sample("accessibilityActions { }") { Text("Song").accessibilityActions { Button("Download") { last = "download" } } }
        Sample("Button with accessibilityAction(named:)") { Button("Play") { last = "play" }.accessibilityAction(named: "Play next") { last = "play next" } }
        Sample("accessibilityAction(.escape)") { Text("Song").accessibilityAction(.escape) { last = "escape" } }
        Sample("accessibilityAction(.showMenu)") { Text("Song").accessibilityAction(.showMenu) { last = "menu" } }
        Sample("accessibilityAdjustableAction") {
            Text("Rating").accessibilityValue("\(stars) stars").accessibilityAdjustableAction { stars += $0 == .increment ? 1 : -1 }
        }
        Sample("accessibilityScrollAction") { Text("Pages").accessibilityScrollAction { last = "scroll \($0)" } }
        Sample("accessibilityZoomAction") { Text("Map").accessibilityZoomAction { last = "zoom \($0.direction)" } }
        Sample("onTapGesture alone") { Text("Tap me").onTapGesture { last = "tap" } }
        Sample("onLongPressGesture alone") { Text("Hold me").onLongPressGesture { last = "hold" } }
        Sample("accessibilityDragPoint and DropPoint") {
            Text("Card").accessibilityDragPoint(.center, description: "Move the card").accessibilityDropPoint(.center, description: "Drop on the card")
        }
    }
}

struct RotorsPage: View {
    @Namespace private var space
    private let mail = [("Ana", true), ("Ion", false), ("Maria", true), ("Dan", false)]
    private let words = "Coffee came to Vienna in 1683 and to London in 1652."

    var body: some View {
        Sample("accessibilityRotor(\"Unread\"), entries by id") {
            VStack(alignment: .leading) {
                ForEach(mail, id: \.0) { m in Text("\(m.0), \(m.1 ? "unread" : "read")").accessibilityRotorEntry(id: m.0, in: space) }
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Messages")
            .accessibilityRotor("Unread") { ForEach(mail.filter(\.1), id: \.0) { AccessibilityRotorEntry($0.0, $0.0, in: space) } }
        }
        Sample("accessibilityRotor(.headings)") {
            VStack(alignment: .leading) { Text("Beans").id("beans"); Text("Arabica") }
                .accessibilityElement(children: .contain)
                .accessibilityRotor(.headings) { AccessibilityRotorEntry("Beans", id: "beans") }
        }
        Sample("accessibilityRotor(\"Years\", textRanges:)") {
            TextEditor(text: .constant(words)).frame(height: 40).accessibilityRotor("Years", textRanges: [words.range(of: "1683")!, words.range(of: "1652")!])
        }
    }
}
