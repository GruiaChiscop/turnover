// SPDX-License-Identifier: GPL-3.0-or-later
// What an app says to a screen reader by itself: announcements with each priority, layout and screen changes, focus
// moved by code. Each is also in the Post menu, so it can be sent from any page; each waits 2 seconds, so the key press
// that sent it is over and done with.
import SwiftUI
import AppKit

enum LabNotice: String, CaseIterable, Identifiable {
    case swiftUI, high, medium, low, none, burst, layout, layoutElement, screen, longThenHigh

    var id: String { rawValue }

    var title: String {
        switch self {
        case .swiftUI: "AccessibilityNotification.Announcement"
        case .high: "NSAccessibility.post, priority high"
        case .medium: "NSAccessibility.post, priority medium"
        case .low: "NSAccessibility.post, priority low"
        case .none: "NSAccessibility.post, no priority"
        case .burst: "Low, medium and high at once"
        case .layout: "Layout changed"
        case .layoutElement: "Layout changed, with the window's default button as UIElements"
        case .screen: "AccessibilityNotification.ScreenChanged"
        case .longThenHigh: "A long low one, then a high one a second later"
        }
    }

    func post() {
        Task {
            try? await Task.sleep(for: .seconds(2))
            switch self {
            case .swiftUI: AccessibilityNotification.Announcement("Coffee from SwiftUI").post()
            case .high: Self.announce("Coffee, high priority", .high)
            case .medium: Self.announce("Coffee, medium priority", .medium)
            case .low: Self.announce("Coffee, low priority", .low)
            case .none: Self.announce("Coffee, no priority", nil)
            case .burst:
                Self.announce("First, low", .low); Self.announce("Second, medium", .medium); Self.announce("Third, high", .high)
            case .layout: AccessibilityNotification.LayoutChanged().post()
            case .layoutElement:
                guard let window = NSApp.mainWindow, let button = window.standardWindowButton(.closeButton) else { return }
                NSAccessibility.post(element: window, notification: .layoutChanged, userInfo: [.uiElements: [button]])
            case .screen: AccessibilityNotification.ScreenChanged().post()
            case .longThenHigh:
                Self.announce("The kettle is warming the water slowly, and this sentence goes on long enough to be spoken over", .low)
                try? await Task.sleep(for: .seconds(1))
                Self.announce("The kettle is boiling", .high)
            }
        }
    }

    private static func announce(_ text: String, _ priority: NSAccessibilityPriorityLevel?) {
        var info: [NSAccessibility.NotificationUserInfoKey: Any] = [.announcement: text]
        if let priority { info[.priority] = priority.rawValue }
        NSAccessibility.post(element: NSApp.mainWindow ?? NSApp as Any, notification: .announcementRequested, userInfo: info)
    }
}

struct NotificationsPage: View {
    @Environment(\.accessibilityVoiceOverEnabled) private var environmentVoiceOver
    @State private var workspaceVoiceOver = NSWorkspace.shared.isVoiceOverEnabled
    @AccessibilityFocusState private var reader: Bool
    @FocusState private var keyboard: Bool
    @State private var name = ""
    @State private var sheet = false
    @State private var alert = false
    @State private var dialog = false
    @State private var popover = false

    var body: some View {
        Sample("isVoiceOverEnabled, at launch and asked again") {
            Text("NSWorkspace: \(workspaceVoiceOver ? "yes" : "no"). SwiftUI's environment: \(environmentVoiceOver ? "yes" : "no")")
            Button("Ask again") { workspaceVoiceOver = NSWorkspace.shared.isVoiceOverEnabled }
        }
        Sample("Posted 2 seconds after the press") { ForEach(LabNotice.allCases) { n in Button(n.title) { n.post() } } }
        Sample("AccessibilityFocusState") {
            Text(reader ? "The reader's focus is here" : "The reader's focus goes here").accessibilityFocused($reader)
            Button("Move the reader's focus") { reader = true }
        }
        Sample("FocusState") {
            TextField("Keyboard focus goes here", text: $name).focused($keyboard)
            Button("Move the keyboard focus") { keyboard = true }
        }
        Sample("sheet, alert, confirmationDialog, popover") {
            Button("Sheet") { sheet = true }.sheet(isPresented: $sheet) { VStack { Text("Inside the sheet"); Button("Done") { sheet = false } }.padding(30) }
            Button("Alert") { alert = true }.alert("Delete the coffee?", isPresented: $alert) { Button("Delete", role: .destructive) {} } message: { Text("It cannot be undone") }
            Button("Confirmation dialog") { dialog = true }.confirmationDialog("Share the coffee?", isPresented: $dialog, titleVisibility: .visible) { Button("Share") {} }
            Button("Popover") { popover = true }.popover(isPresented: $popover) { Text("Inside the popover").padding() }
        }
    }
}
