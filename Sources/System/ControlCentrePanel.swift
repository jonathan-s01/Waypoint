// SPDX-License-Identifier: GPL-3.0-or-later
// Control Centre as a list (VO-Shift-O): the menu bar item is pressed and its panel's controls come as one flat list.
// Enter does what the control does (switches Wi-Fi, presses a button), Right goes into a tile's details (the networks
// under Wi-Fi), Left comes back, Escape closes the list and the panel.
//
// Measured 10 Dec 2026 on macOS 27.2 with a probe of the com.apple.controlcenter process:
// - The panel is an AXSystemDialog window, and there is no window at all while it is closed, so a window is how an open
//   panel is told. It shows in the tree after the app is asked for AXManualAccessibility (the call answers an error
//   but the window is there within a second and a half).
// - Its controls are checkboxes (Wi-Fi, Bluetooth, AirDrop, Focus, Dark Mode), buttons, and sliders (Display, Sound).
//   A tile that goes deeper has a custom action "show details": the window then shows that page (Wi-Fi: a header and
//   the networks as checkboxes) and every element of it has "hide details" to go back. A slider's details sit on the
//   group around it, and the Lower and Higher buttons beside a slider say what the slider does.
import Foundation
import AppKit
import ApplicationServices
import TurnOverAX

public enum ControlCentrePanel {
    static let bundle = "com.apple.controlcenter"
    static let extraIdentifier = "com.apple.menuextra.controlcenter"
    /// Counts presses of the key: a landing scheduled for an earlier press is dropped.
    private static var generation = 0
    /// True once something was chosen from the list: Escape from it (nothing chosen) closes the panel too.
    private static var acted = false

    private struct Control {
        let element: AXUIElement
        let name: String
        let role: String
        /// The custom action that goes into the control's details, and the element that has it.
        let details: (element: AXUIElement, action: String)?
        /// A group's details (a slider's) listed as a row of its own.
        let detailsOnly: Bool
    }

    private static func application() -> AXUIElement? {
        guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundle).first else { return nil }
        let ax = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(ax, 0.5)
        return ax
    }

    private static func window() -> AXUIElement? {
        guard let app = application() else { return nil }
        _ = AXUIElementSetAttributeValue(app, "AXManualAccessibility" as CFString, kCFBooleanTrue)
        return app.elements(kAXWindowsAttribute).first { $0.string(kAXSubroleAttribute) == "AXSystemDialog" }
    }

    /// Opens the panel and its list, or closes the panel if it is open.
    public static func toggle() {
        generation += 1
        let press = { VoiceOverKeysPlugin.pressMenuExtra(extraIdentifier, String(localized: "Control Centre", comment: "The Mac's Control Centre"), systemKey: 8) }
        if window() != nil {
            if TurnOverMenu.shared.isOpen { acted = true; TurnOverMenu.shared.close() }
            _ = press()
            return
        }
        guard press() else { return }
        wait(tries: 0, generation: generation)
    }

    private static func wait(tries: Int, generation pressGeneration: Int) {
        guard pressGeneration == generation else { return }
        if let window = window(), !controls(in: window).isEmpty {
            enter(window)
            return
        }
        guard tries < 30 else {
            Log.io("control centre: no panel within three seconds")
            Speech.speakMessage(String(localized: "Control Centre did not open; press again", comment: "Spoken message"))
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { wait(tries: tries + 1, generation: pressGeneration) }
    }

    private static func enter(_ window: AXUIElement) {
        let items = items(in: window)
        Log.io("control centre: open, \(items.count) rows")
        guard !items.isEmpty else { return }
        acted = false
        TurnOverMenu.shared.openList(verbatim: String(localized: "Control Centre", comment: "A list's title"), items: items)
        TurnOverMenu.shared.onClose = {
            DispatchQueue.main.async {
                guard !acted, self.window() != nil else { return }
                _ = VoiceOverKeysPlugin.pressMenuExtra(extraIdentifier, String(localized: "Control Centre", comment: "The Mac's Control Centre"), systemKey: 8)
            }
        }
    }

    // MARK: Reading the panel

    private static let controlRoles: Set<String> = ["AXCheckBox", "AXRadioButton", "AXButton", "AXSlider", "AXMenuButton", "AXPopUpButton"]

    private static func name(of element: AXUIElement) -> String {
        for attribute in [kAXDescriptionAttribute, kAXTitleAttribute, kAXHelpAttribute] {
            if let s = element.string(attribute)?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty {
                return s.replacingOccurrences(of: "\n", with: ", ")
            }
        }
        return ""
    }

    private static func details(_ element: AXUIElement, _ title: String = "show details") -> (element: AXUIElement, action: String)? {
        var names: CFArray?
        AXUIElementCopyActionNames(element, &names)
        let raw = ((names as? [String]) ?? []).filter { $0.hasPrefix("Name:") }
        for (action, t) in zip(raw, NotificationCentrePanel.actionTitles(raw)) where t?.lowercased() == title {
            return (element, action)
        }
        return nil
    }

    private static func hasDetails(below root: AXUIElement, depth: Int = 0) -> Bool {
        guard depth < 8 else { return false }
        return root.elements(kAXChildrenAttribute).contains { details($0) != nil || hasDetails(below: $0, depth: depth + 1) }
    }

    private static func controls(in window: AXUIElement) -> [Control] {
        var found: [Control] = []
        var visited = 0
        func collect(_ element: AXUIElement, depth: Int) {
            visited += 1
            guard visited < 500, depth < 12 else { return }
            let children = element.elements(kAXChildrenAttribute)
            let hasSlider = children.contains { $0.role == "AXSlider" }
            let before = found.count
            for child in children {
                let role = child.role
                if controlRoles.contains(role) {
                    if hasSlider, role == "AXButton" { continue }
                    let n = name(of: child)
                    guard !n.isEmpty else { continue }
                    found.append(Control(element: child, name: n, role: role, details: details(child), detailsOnly: false))
                } else {
                    collect(child, depth: depth + 1)
                }
            }
            // A group's own details (a slider's) with no control inside having them: a row of its own.
            if let own = details(element), element.role != "AXWindow", found.count > before, !hasDetails(below: element) {
                let n = [name(of: element), found[before].name].first { !$0.isEmpty } ?? ""
                found.append(Control(element: element, name: n, role: "AXGroup", details: own, detailsOnly: true))
            }
        }
        collect(window, depth: 0)
        return found
    }

    private static func current(_ slider: AXUIElement) -> Double { (slider.attr(kAXValueAttribute) as? NSNumber)?.doubleValue ?? 0 }

    // MARK: The list

    private static func items(in window: AXUIElement) -> [MenuItem] {
        controls(in: window).map { item(for: $0, window: window) }
    }

    private static func item(for control: Control, window: AXUIElement) -> MenuItem {
        let element = control.element
        let goIn: (() -> Void)? = control.details.map { d in { goIntoDetails(d, title: control.name) } }
        let suffix = goIn == nil ? "" : ", " + String(localized: "Right for details", comment: "Said after a Control Centre tile that has more inside it")
        switch control.role {
        case "AXSlider":
            let low = (element.attr(kAXMinValueAttribute) as? NSNumber)?.doubleValue ?? 0
            let high = (element.attr(kAXMaxValueAttribute) as? NSNumber)?.doubleValue ?? 1
            return MenuItem(verbatim: control.name, .number(get: { current(element) }, set: { target in
                let now = current(element)
                guard target != now else { return }
                _ = AXUIElementPerformAction(element, (target > now ? kAXIncrementAction : kAXDecrementAction) as CFString)
                Poll.pumping(every: 0.03, limit: 0.25) { current(element) != now }
            }, step: (high - low) / 16, min: low, max: high, format: { v in
                String(localized: "\(Int(((v - low) / Swift.max(high - low, 0.0001) * 100).rounded())) percent", comment: "A slider's value")
            }))
        case "AXCheckBox", "AXRadioButton":
            var title = control.name
            if !title.contains(":"), let v = element.int(kAXValueAttribute) { title += ", " + Phrases.onOff(v != 0) }
            var row = MenuItem(verbatim: title + suffix, .select { press(control, window: window) })
            row.onRight = goIn
            return row
        default:
            if control.detailsOnly {
                var row = MenuItem(verbatim: control.name + ", " + String(localized: "details", comment: "A Control Centre row that goes into a tile's details"), .select { goIn?() })
                row.onRight = goIn
                return row
            }
            var row = MenuItem(verbatim: control.name + suffix, .action {
                acted = true
                _ = AXUIElementPerformAction(resolve(control, in: window), kAXPressAction as CFString)
            })
            row.onRight = goIn
            return row
        }
    }

    /// The control as it is now: the page may have been made again, so it is found by its identifier when it has one.
    private static func resolve(_ control: Control, in window: AXUIElement) -> AXUIElement {
        guard let id = control.element.string(kAXIdentifierAttribute), !id.isEmpty,
              let root = self.window(), let found = find(id, role: control.role, under: root) else { return control.element }
        return found
    }

    private static func find(_ identifier: String, role: String, under root: AXUIElement) -> AXUIElement? {
        var stack = [root], visited = 0
        while let e = stack.popLast(), visited < 500 {
            visited += 1
            if e.string(kAXIdentifierAttribute) == identifier, e.role == role { return e }
            stack.append(contentsOf: e.elements(kAXChildrenAttribute))
        }
        return nil
    }

    /// A switch pressed; the list stays and says what the control is now.
    private static func press(_ control: Control, window: AXUIElement) {
        let target = resolve(control, in: window)
        let before = target.int(kAXValueAttribute)
        _ = AXUIElementPerformAction(target, kAXPressAction as CFString)
        Poll.pumping(every: 0.05, limit: 0.5) { resolve(control, in: window).int(kAXValueAttribute) != before }
        let items = items(in: self.window() ?? window)
        let name = control.name
        // The top list is made again so that its row says the new state; a deeper page says it once.
        if !items.isEmpty, TurnOverMenu.shared.isOpen {
            TurnOverMenu.shared.refreshList(generation: TurnOverMenu.shared.currentGeneration, items: items) { $0 }
        }
        if resolve(control, in: window).int(kAXValueAttribute) == before { Speech.speakMessage(String(localized: "\(name) did not change", comment: "Spoken message")); return }
    }

    private static func goIntoDetails(_ d: (element: AXUIElement, action: String), title: String) {
        guard let window = self.window() else { return }
        let before = controls(in: window).map(\.name)
        _ = AXUIElementPerformAction(d.element, d.action as CFString)
        var page: [MenuItem] = []
        Poll.pumping(every: 0.05, limit: 1.2) {
            guard let w = self.window() else { return false }
            let now = controls(in: w).map(\.name)
            guard now != before else { return false }
            page = items(in: w)
            return true
        }
        guard !page.isEmpty else {
            Speech.speakMessage(String(localized: "no details", comment: "Spoken message"))
            return
        }
        TurnOverMenu.shared.pushList(verbatim: title, items: page, onBack: {
            guard let w = self.window() else { return }
            if let back = firstWithAction(in: w, title: "hide details") { _ = AXUIElementPerformAction(back.element, back.action as CFString) }
        })
    }

    private static func firstWithAction(in root: AXUIElement, title: String) -> (element: AXUIElement, action: String)? {
        var stack = [root], visited = 0
        while let e = stack.popLast(), visited < 300 {
            visited += 1
            if let d = details(e, title) { return d }
            stack.append(contentsOf: e.elements(kAXChildrenAttribute))
        }
        return nil
    }
}
