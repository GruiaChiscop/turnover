// SPDX-License-Identifier: GPL-3.0-or-later
// Accessibility Lab: SwiftUI's control styles and accessibility modifiers, one page for each kind, to see and hear what
// an app's own accessibility work comes to in TurnOver. `--page <id>` opens on that page.
import SwiftUI

@main
struct LabApp: App {
    @State private var page: LabPage? = LabPage.atLaunch

    var body: some Scene {
        Window("Accessibility Lab", id: "lab") {
            NavigationSplitView {
                List(LabPage.allCases, selection: $page) { Text($0.title).tag($0) }
                    .navigationSplitViewColumnWidth(220)
            } detail: {
                // Not lazy: everything on the page is in the accessibility tree, scrolled to or not.
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) { (page ?? .toggles).content }
                        .padding(20)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .navigationTitle((page ?? .toggles).title)
            }
            .frame(minWidth: 820, minHeight: 600)
        }
        .commands {
            CommandMenu("Page") {
                ForEach(Array(LabPage.allCases.enumerated()), id: \.element) { i, p in
                    if i < 9 {
                        Button(p.title) { page = p }.keyboardShortcut(KeyEquivalent(Character("\(i + 1)")))
                    } else {
                        Button(p.title) { page = p }
                    }
                }
            }
            CommandMenu("Post") {
                ForEach(LabNotice.allCases) { n in Button(n.title) { n.post() } }
            }
        }
    }
}

enum LabPage: String, CaseIterable, Identifiable {
    case toggles, pickers, buttons, values, text, containers, labels, traits, actions, rotors, notifications

    var id: String { rawValue }

    static var atLaunch: LabPage {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: "--page"), args.indices.contains(i + 1) else { return .toggles }
        return LabPage(rawValue: args[i + 1]) ?? .toggles
    }

    var title: String {
        switch self {
        case .toggles: "Toggle styles"
        case .pickers: "Picker styles"
        case .buttons: "Button and menu styles"
        case .values: "Sliders, gauges and dates"
        case .text: "Text and fields"
        case .containers: "Lists and containers"
        case .labels: "Labels, values and hints"
        case .traits: "Traits"
        case .actions: "Actions"
        case .rotors: "Rotors"
        case .notifications: "Focus and notifications"
        }
    }

    @ViewBuilder var content: some View {
        switch self {
        case .toggles: TogglesPage()
        case .pickers: PickersPage()
        case .buttons: ButtonsPage()
        case .values: ValuesPage()
        case .text: TextPage()
        case .containers: ContainersPage()
        case .labels: LabelsPage()
        case .traits: TraitsPage()
        case .actions: ActionsPage()
        case .rotors: RotorsPage()
        case .notifications: NotificationsPage()
        }
    }
}

/// One thing under test, after a caption naming the code that makes it. The caption is a plain text beside the
/// sample, never a modifier on it: an identifier or a grouping here would change the very tree being looked at.
/// `turnover-coretest --say-window` starts a new entry at the leading "#".
struct Sample<Content: View>: View {
    let code: String
    @ViewBuilder let content: Content

    init(_ code: String, @ViewBuilder content: () -> Content) { self.code = code; self.content = content() }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(verbatim: "# " + code).font(.caption.monospaced()).foregroundStyle(.secondary)
            // Well to the right: TurnOver names a nameless control after a text just above it, and would take the caption.
            VStack(alignment: .leading, spacing: 4) { content }.padding(.leading, 100)
        }
    }
}
