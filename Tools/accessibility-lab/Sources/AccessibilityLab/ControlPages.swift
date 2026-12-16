// SPDX-License-Identifier: GPL-3.0-or-later
// The control styles SwiftUI has on the Mac, each with a plain label and no accessibility modifiers of its own.
import SwiftUI

struct TogglesPage: View {
    @State private var on = true
    @State private var many = [true, false]

    var body: some View {
        Sample("toggleStyle(.automatic)") { Toggle("Wi-Fi", isOn: $on) }
        Sample("toggleStyle(.switch)") { Toggle("Wi-Fi", isOn: $on).toggleStyle(.switch) }
        Sample("toggleStyle(.checkbox)") { Toggle("Wi-Fi", isOn: $on).toggleStyle(.checkbox) }
        Sample("toggleStyle(.button)") { Toggle("Wi-Fi", isOn: $on).toggleStyle(.button) }
        Sample("toggleStyle(.button), icon only") {
            Toggle("Wi-Fi", systemImage: "wifi", isOn: $on).toggleStyle(.button).labelStyle(.iconOnly)
        }
        Sample("custom ToggleStyle, a Button inside") { Toggle("Wi-Fi", isOn: $on).toggleStyle(StarToggleStyle()) }
        Sample("custom ToggleStyle, onTapGesture inside") { Toggle("Wi-Fi", isOn: $on).toggleStyle(TapToggleStyle()) }
        Sample("toggleStyle(.switch), off") { Toggle("Bluetooth", isOn: .constant(false)).toggleStyle(.switch) }
        Sample("toggleStyle(.checkbox), mixed") { Toggle("All networks", sources: $many, isOn: \.self).toggleStyle(.checkbox) }
        Sample("toggleStyle(.switch), mixed") { Toggle("All networks", sources: $many, isOn: \.self).toggleStyle(.switch) }
        Sample("toggleStyle(.switch), disabled") { Toggle("Wi-Fi", isOn: $on).toggleStyle(.switch).disabled(true) }
        Sample("toggleStyle(.switch), labelsHidden") { Toggle("Wi-Fi", isOn: $on).toggleStyle(.switch).labelsHidden() }
        Sample("toggleStyle(.switch), title and subtitle") {
            Toggle(isOn: $on) { Text("Wi-Fi"); Text("Joins known networks") }.toggleStyle(.switch)
        }
    }
}

struct StarToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: {
            HStack { Image(systemName: configuration.isOn ? "star.fill" : "star"); configuration.label }
        }
    }
}

struct TapToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack { Image(systemName: configuration.isOn ? "star.fill" : "star"); configuration.label }
            .onTapGesture { configuration.isOn.toggle() }
    }
}

struct PickersPage: View {
    @State private var size = "Medium"

    private var picker: some View {
        Picker("Size", selection: $size) { ForEach(["Small", "Medium", "Large"], id: \.self) { Text($0) } }
    }
    private var icons: some View {
        Picker("Alignment", selection: $size) {
            Label("Left", systemImage: "text.alignleft").tag("Small")
            Label("Centre", systemImage: "text.aligncenter").tag("Medium")
            Label("Right", systemImage: "text.alignright").tag("Large")
        }
    }

    var body: some View {
        Sample("pickerStyle(.automatic)") { picker }
        Sample("pickerStyle(.menu)") { picker.pickerStyle(.menu) }
        Sample("pickerStyle(.segmented)") { picker.pickerStyle(.segmented) }
        Sample("pickerStyle(.segmented), icon only") { icons.pickerStyle(.segmented).labelStyle(.iconOnly) }
        Sample("pickerStyle(.radioGroup)") { picker.pickerStyle(.radioGroup) }
        Sample("pickerStyle(.radioGroup), horizontalRadioGroupLayout") { picker.pickerStyle(.radioGroup).horizontalRadioGroupLayout() }
        Sample("pickerStyle(.inline)") { picker.pickerStyle(.inline) }
        Sample("pickerStyle(.palette)") { icons.pickerStyle(.palette) }
        Sample("pickerStyle(.menu), labelsHidden") { picker.pickerStyle(.menu).labelsHidden() }
        Sample("pickerStyle(.menu), disabled") { picker.pickerStyle(.menu).disabled(true) }
        Sample("pickerStyle(.menu), currentValueLabel") {
            Picker("Size", selection: $size) { ForEach(["Small", "Medium", "Large"], id: \.self) { Text($0) } } currentValueLabel: { Text("Now \(size)") }
        }
    }
}

struct ButtonsPage: View {
    @State private var presses = 0

    private var button: some View { Button("Save") { presses += 1 } }
    private var menu: some View { Menu("Sort") { Button("By name") {}; Button("By date") {} } }

    var body: some View {
        Text("Pressed \(presses) times")
        Sample("buttonStyle(.automatic)") { button }
        Sample("buttonStyle(.bordered)") { button.buttonStyle(.bordered) }
        Sample("buttonStyle(.borderedProminent)") { button.buttonStyle(.borderedProminent) }
        Sample("buttonStyle(.borderless)") { button.buttonStyle(.borderless) }
        Sample("buttonStyle(.plain)") { button.buttonStyle(.plain) }
        Sample("buttonStyle(.link)") { button.buttonStyle(.link) }
        Sample("buttonStyle(.accessoryBar)") { button.buttonStyle(.accessoryBar) }
        Sample("buttonStyle(.accessoryBarAction)") { button.buttonStyle(.accessoryBarAction) }
        Sample("buttonStyle(.glass)") { button.buttonStyle(.glass) }
        Sample("buttonStyle(.glassProminent)") { button.buttonStyle(.glassProminent) }
        Sample("custom ButtonStyle") { button.buttonStyle(FadeButtonStyle()) }
        Sample("custom PrimitiveButtonStyle, onTapGesture") { button.buttonStyle(TapButtonStyle()) }
        Sample("Button, SF Symbol and no label") { Button { presses += 1 } label: { Image(systemName: "trash") } }
        Sample("Button(systemImage:), iconOnly") { Button("Delete", systemImage: "trash") { presses += 1 }.labelStyle(.iconOnly) }
        Sample("Button(role: .destructive)") { Button("Delete", role: .destructive) { presses += 1 } }
        Sample("Button, disabled") { button.disabled(true) }
        Sample("Button, keyboardShortcut(\"s\")") { button.keyboardShortcut("s") }
        Sample("Button, badge-like two texts") { Button { presses += 1 } label: { VStack { Text("Inbox"); Text("12 unread") } } }
        Sample("Link") { Link("Example site", destination: URL(string: "https://example.com")!) }
        Sample("ShareLink") { ShareLink(item: "Sample text") }
        Sample("PasteButton") { PasteButton(payloadType: String.self) { _ in } }
        Sample("HelpLink") { HelpLink { presses += 1 } }
        Sample("menuStyle(.automatic)") { menu.fixedSize() }
        Sample("menuStyle(.button)") { menu.menuStyle(.button).fixedSize() }
        Sample("menuStyle(.button), buttonStyle(.borderless)") { menu.menuStyle(.button).buttonStyle(.borderless).fixedSize() }
        Sample("Menu with primaryAction") { Menu("Run") { Button("Run again") {} } primaryAction: { presses += 1 }.fixedSize() }
        Sample("Menu, menuIndicator(.hidden)") { menu.menuIndicator(.hidden).fixedSize() }
        Sample("ControlGroup") { ControlGroup { Button("Cut") {}; Button("Copy") {} }.fixedSize() }
        Sample("contextMenu on a Text") { Text("Right click me").contextMenu { Button("Rename") {} } }
    }
}

struct FadeButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.padding(6).background(.quaternary).opacity(configuration.isPressed ? 0.5 : 1)
    }
}

struct TapButtonStyle: PrimitiveButtonStyle {
    func makeBody(configuration: Configuration) -> some View { configuration.label.onTapGesture { configuration.trigger() } }
}

struct ValuesPage: View {
    @State private var volume = 40.0
    @State private var copies = 2
    @State private var date = Date(timeIntervalSince1970: 1_790_000_000)
    @State private var colour = Color.red
    @State private var plain = Color(red: 1, green: 0, blue: 0)
    @State private var system = Color(nsColor: .systemBlue)
    @State private var faint = Color(red: 0.2, green: 0.5, blue: 0.3, opacity: 0.5)

    private var gauge: some View {
        Gauge(value: 0.4) { Text("Battery") } currentValueLabel: { Text("40%") } minimumValueLabel: { Text("0") } maximumValueLabel: { Text("100") }
    }
    private var dates: some View { DatePicker("Due", selection: $date) }

    var body: some View {
        Sample("Slider") { Slider(value: $volume, in: 0...100) { Text("Volume") } }
        Sample("Slider, step, end labels") {
            Slider(value: $volume, in: 0...100, step: 10) { Text("Volume") } minimumValueLabel: { Text("Quiet") } maximumValueLabel: { Text("Loud") }
        }
        Sample("Slider, accessibilityValue") { Slider(value: $volume, in: 0...100) { Text("Volume") }.accessibilityValue("\(Int(volume)) decibels") }
        Sample("Stepper") { Stepper("Copies: \(copies)", value: $copies, in: 1...9) }
        Sample("Stepper, accessibilityValue") { Stepper("Copies", value: $copies, in: 1...9).accessibilityValue("\(copies) copies") }
        Sample("progressViewStyle(.linear)") { ProgressView("Copying", value: 0.3).progressViewStyle(.linear) }
        Sample("progressViewStyle(.circular), value") { ProgressView("Copying", value: 0.3).progressViewStyle(.circular) }
        Sample("ProgressView, indeterminate") { ProgressView("Loading") }
        Sample("ProgressView, no label") { ProgressView() }
        Sample("gaugeStyle(.automatic)") { gauge }
        Sample("gaugeStyle(.linearCapacity)") { gauge.gaugeStyle(.linearCapacity) }
        Sample("gaugeStyle(.accessoryLinear)") { gauge.gaugeStyle(.accessoryLinear) }
        Sample("gaugeStyle(.accessoryLinearCapacity)") { gauge.gaugeStyle(.accessoryLinearCapacity) }
        Sample("gaugeStyle(.accessoryCircular)") { gauge.gaugeStyle(.accessoryCircular) }
        Sample("gaugeStyle(.accessoryCircularCapacity)") { gauge.gaugeStyle(.accessoryCircularCapacity) }
        Sample("datePickerStyle(.automatic)") { dates }
        Sample("datePickerStyle(.compact)") { dates.datePickerStyle(.compact) }
        Sample("datePickerStyle(.field)") { dates.datePickerStyle(.field) }
        Sample("datePickerStyle(.stepperField)") { dates.datePickerStyle(.stepperField) }
        Sample("datePickerStyle(.graphical)") { dates.datePickerStyle(.graphical) }
        Sample("ColorPicker, Color.red") { ColorPicker("Tint", selection: $colour) }
        Sample("ColorPicker, a plain red") { ColorPicker("Tint", selection: $plain) }
        Sample("ColorPicker, the system's blue") { ColorPicker("Tint", selection: $system) }
        Sample("ColorPicker, half opaque") { ColorPicker("Tint", selection: $faint) }
    }
}

struct TextPage: View {
    @State private var name = "Ana"
    @State private var empty = ""
    @State private var notes = "First line\nSecond line"

    var body: some View {
        Sample("Text") { Text("Plain words") }
        Sample("Text, font(.title)") { Text("Only looks like a heading").font(.title) }
        Sample("Text, markdown link") { Text("Read [the guide](https://example.com) first") }
        Sample("Text, textSelection(.enabled)") { Text("Words to select").textSelection(.enabled) }
        Sample("labelStyle(.titleAndIcon)") { Label("Mail", systemImage: "envelope").labelStyle(.titleAndIcon) }
        Sample("labelStyle(.iconOnly)") { Label("Mail", systemImage: "envelope").labelStyle(.iconOnly) }
        Sample("Image(systemName:)") { Image(systemName: "heart.fill") }
        Sample("Image(decorative:)-like, accessibilityHidden") { Image(systemName: "heart.fill").accessibilityHidden(true) }
        Sample("LabeledContent") { LabeledContent("Version", value: "2.0") }
        Sample("textFieldStyle(.automatic)") { TextField("Name", text: $name) }
        Sample("textFieldStyle(.plain)") { TextField("Name", text: $name).textFieldStyle(.plain) }
        Sample("textFieldStyle(.roundedBorder)") { TextField("Name", text: $name).textFieldStyle(.roundedBorder) }
        Sample("textFieldStyle(.squareBorder)") { TextField("Name", text: $name).textFieldStyle(.squareBorder) }
        Sample("TextField, empty") { TextField("Name", text: $empty) }
        Sample("TextField, prompt, empty") { TextField("Name", text: $empty, prompt: Text("As on your passport")) }
        Sample("TextField(axis: .vertical)") { TextField("Notes", text: $notes, axis: .vertical) }
        Sample("SecureField, empty") { SecureField("Password", text: $empty) }
        Sample("TextEditor") { TextEditor(text: $notes).frame(height: 60) }
        Sample("TextEditor, accessibilityLabel") { TextEditor(text: $notes).frame(height: 60).accessibilityLabel("Notes") }
    }
}

struct ContainersPage: View {
    struct Row: Identifiable { let id: Int; let name: String; let city: String }
    private let rows = [Row(id: 1, name: "Ana", city: "Cluj"), Row(id: 2, name: "Ion", city: "Sibiu")]
    @State private var chosen: Int? = 1
    @State private var open = true
    @State private var tab = "One"

    var body: some View {
        Sample("DisclosureGroup, open") { DisclosureGroup("Details", isExpanded: $open) { Text("What is inside") } }
        Sample("GroupBox") { GroupBox("Network") { Text("Connected") } }
        Sample("Form, formStyle(.grouped), Section header") {
            Form { Section("General") { Toggle("Sounds", isOn: $open); LabeledContent("Version", value: "2.0") } }.formStyle(.grouped).frame(height: 160)
        }
        Sample("List, Section, badge, swipeActions") {
            List(selection: $chosen) {
                Section("People") {
                    ForEach(rows) { r in Text(r.name).badge(r.id).tag(r.id).swipeActions { Button("Archive") {} } }
                }
            }.frame(height: 110)
        }
        Sample("Table") {
            Table(rows, selection: $chosen) { TableColumn("Name", value: \.name); TableColumn("City", value: \.city) }.frame(height: 110)
        }
        Sample("tabViewStyle(.automatic)") {
            TabView(selection: $tab) {
                Tab("One", systemImage: "1.circle", value: "One") { Text("First tab") }
                Tab("Two", systemImage: "2.circle", value: "Two") { Text("Second tab") }.badge(3)
            }.frame(height: 110)
        }
        Sample("tabViewStyle(.grouped)") {
            TabView(selection: $tab) { Tab("One", systemImage: "1.circle", value: "One") { Text("First tab") }; Tab("Two", systemImage: "2.circle", value: "Two") { Text("Second tab") } }
                .tabViewStyle(.grouped).frame(height: 110)
        }
        Sample("Grid") { Grid { GridRow { Text("A1"); Text("B1") }; GridRow { Text("A2"); Text("B2") } } }
        Sample("ContentUnavailableView") { ContentUnavailableView("No mail", systemImage: "envelope", description: Text("New mail shows here")) }
    }
}
