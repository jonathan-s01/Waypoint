// SPDX-License-Identifier: GPL-3.0-or-later
// What can be done with one notification in the panel's list (VO-O), all in one menu: open it, reply to it, its own
// actions and buttons, and its Options (the "More Actions…" menu: mute, turn off, dismiss, settings).
//
// Measured 10 Dec 2026 on macOS 27.2 with probes of Notification Centre:
// - A notification is an AXNotificationCenterAlert, Banner or BannerStack group. Its actions are custom actions
//   named "Name:Show Details\nTarget:0x0\nSelector:(null)" beside AXPress; which ones depend on the app (Close, Delete,
//   Clear All, Mark as Read, Show More).
// - A collapsed notification has no buttons and no menu. Show Details or Show More expands it in place: it then has an
//   AXMenuButton "More Actions…" whose AXMenu is its child (pressing the button fills it), and a Messages one also a
//   reply field (an AXTextArea) and a Send button. Collapsing again happens when the panel closes.
// - An expanded notification may come back as another element, so it is found again by its identifier.
import Foundation
import AppKit
import ApplicationServices
import TurnOverAX

extension NotificationCentrePanel {
    /// Open first, then reply, the notification's own actions and buttons, and Options last.
    static func actions(of alert: AXUIElement) -> [MenuItem] {
        let target = fresh(alert)
        var items = [MenuItem(verbatim: String(localized: "Open", comment: "Opens a notification"), .action {
            acted = true
            _ = AXUIElementPerformAction(target, kAXPressAction as CFString)
        })]
        let raw = actionNames(of: target)
        let titles = actionTitles(raw)
        let canReply = replyField(in: target) != nil || titles.contains("Show More") || titles.contains("Send")
        if canReply {
            items.append(MenuItem(verbatim: String(localized: "Reply", comment: "Replies to a notification: asks for the words"), .action { reply(to: alert) }))
        }
        for (action, title) in zip(raw, titles) {
            guard let title, title != "Send", !(canReply && title == "Show More") else { continue }
            items.append(MenuItem(verbatim: title, .action { act { _ = AXUIElementPerformAction(fresh(alert), action as CFString) } }))
        }
        var stack = target.elements(kAXChildrenAttribute), visited = 0
        while let element = stack.popLast(), visited < 40 {
            visited += 1
            if element.role == "AXButton",
               let title = [kAXTitleAttribute, kAXDescriptionAttribute].lazy.compactMap({ element.string($0) }).first(where: { !$0.isEmpty }),
               title != "Send", !items.contains(where: { $0.title == title }) {
                items.append(MenuItem(verbatim: title, .action { act { _ = AXUIElementPerformAction(element, kAXPressAction as CFString) } }))
            }
            stack.append(contentsOf: element.elements(kAXChildrenAttribute))
        }
        items.append(MenuItem(verbatim: String(localized: "Options", comment: "A notification's menu of more actions: mute, turn off, dismiss"), .submenu { options(of: alert) }))
        Log.io("notification centre: a notification has \(raw.count) actions, \(items.count) rows")
        return items
    }

    /// An alert's custom actions come as "Name:Show Details\nTarget:0x0\nSelector:(null)"; a standard one is its own
    /// name. Nil for the ones that are not worth a row (the standard AX actions), and for a title already listed.
    nonisolated public static func actionTitles(_ raw: [String]) -> [String?] {
        var seen = Set<String>()
        return raw.map { name in
            guard name.hasPrefix("Name:") else { return nil }
            let line = name.split(separator: "\n", omittingEmptySubsequences: false).first.map { String($0.dropFirst(5)) } ?? ""
            let title = line.trimmingCharacters(in: .whitespaces)
            return title.isEmpty || !seen.insert(title).inserted ? nil : title
        }
    }

    /// The action names, asked again when the first answer is empty: the element may be one the panel has just replaced.
    private static func actionNames(of alert: AXUIElement) -> [String] {
        func ask(_ e: AXUIElement) -> [String] {
            var names: CFArray?
            AXUIElementCopyActionNames(e, &names)
            return ((names as? [String]) ?? []).filter { $0 != kAXPressAction as String }
        }
        var raw = ask(alert)
        if raw.isEmpty {
            Poll.pumping(every: 0.05, limit: 0.4) { raw = ask(fresh(alert)); return !raw.isEmpty }
        }
        return raw
    }

    // MARK: Finding it again

    /// The notification as it is now: found again by its identifier in the panel's list, since expanding it may have
    /// made a new element. The element given when it is not found.
    static func fresh(_ alert: AXUIElement) -> AXUIElement {
        guard let id = alert.string(kAXIdentifierAttribute), let list = list() else { return alert }
        return AXHandler.notificationElements(in: [list]).first { $0.string(kAXIdentifierAttribute) == id } ?? alert
    }

    private static func descendant(of root: AXUIElement, depth: Int = 6, where match: (AXUIElement) -> Bool) -> AXUIElement? {
        var stack = [(root, 0)], visited = 0
        while let (element, level) = stack.popLast(), visited < 80 {
            visited += 1
            if match(element) { return element }
            if level < depth { stack.append(contentsOf: element.elements(kAXChildrenAttribute).map { ($0, level + 1) }) }
        }
        return nil
    }

    private static func replyField(in alert: AXUIElement) -> AXUIElement? { descendant(of: alert) { $0.role == "AXTextArea" } }
    private static func ellipsis(in alert: AXUIElement) -> AXUIElement? { descendant(of: alert) { $0.role == "AXMenuButton" } }
    private static func sendButton(in alert: AXUIElement) -> AXUIElement? {
        descendant(of: alert) { $0.role == "AXButton" && ($0.string(kAXTitleAttribute) == "Send" || $0.string(kAXDescriptionAttribute) == "Send") }
    }

    /// Performs the named action (Show Details, Show More) and waits for `found` to come true on the new element.
    private static func expand(_ alert: AXUIElement, names: [String], until found: (AXUIElement) -> Bool) -> AXUIElement? {
        var target = fresh(alert)
        if found(target) { return target }
        let raw = actionNames(of: target)
        for (action, title) in zip(raw, actionTitles(raw)) where title.map(names.contains) == true {
            _ = AXUIElementPerformAction(target, action as CFString)
            break
        }
        let ok = Poll.pumping(every: 0.05, limit: 1.5) { target = fresh(alert); return found(target) }
        return ok ? target : nil
    }

    // MARK: After an action

    /// For everything but Open: the panel is still up, so the list comes back with what is left once the panel has
    /// settled; closing the list with Escape also closes the panel (see `enter`).
    static func act(_ run: () -> Void) {
        acted = true
        run()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            guard isOpen, let list = list() else { return }
            enter(list)
        }
    }

    // MARK: Reply

    private static func reply(to alert: AXUIElement) {
        acted = true
        LineInput.ask(String(localized: "Reply", comment: "Asking for the words of a reply to a notification")) { text in
            guard let text, !text.isEmpty else {
                DispatchQueue.main.async { if let list = list(), isOpen { enter(list) } }
                return
            }
            send(text, to: alert)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                guard isOpen, let list = list() else { return }
                enter(list)
            }
        }
    }

    private static func send(_ text: String, to alert: AXUIElement) {
        guard let target = expand(alert, names: ["Show More", "Show Details"], until: { replyField(in: $0) != nil }),
              let field = replyField(in: target) else {
            Speech.speakMessage(String(localized: "This notification has no place to reply", comment: "Spoken message"))
            return
        }
        _ = AXUIElementSetAttributeValue(field, kAXValueAttribute as CFString, text as CFString)
        guard Poll.pumping(every: 0.05, limit: 0.5, { field.string(kAXValueAttribute) == text }),
              let button = sendButton(in: fresh(alert)),
              AXUIElementPerformAction(button, kAXPressAction as CFString) == .success else {
            Speech.speakMessage(String(localized: "The reply was not sent", comment: "Spoken message"))
            return
        }
        Speech.speakMessage(String(localized: "Reply sent", comment: "Spoken message"))
    }

    // MARK: Options

    /// The More Actions… menu, flattened into rows. Its items are read by pressing the button and the menu is put
    /// away again; a row presses the button again and the item in it.
    private static func options(of alert: AXUIElement) -> [MenuItem] {
        guard let target = expand(alert, names: ["Show Details", "Show More"], until: { ellipsis(in: $0) != nil }),
              let button = ellipsis(in: target) else { return [] }
        let titles = menuTitles(of: button)
        return titles.map { title in
            MenuItem(verbatim: title, .action { act { choose(title, in: alert) } })
        }
    }

    private static func menuTitles(of button: AXUIElement) -> [String] {
        guard AXUIElementPerformAction(button, kAXPressAction as CFString) == .success else { return [] }
        var menu: AXUIElement?
        Poll.pumping(every: 0.05, limit: 0.8) { menu = button.elements(kAXChildrenAttribute).first { $0.role == "AXMenu" }; return menu != nil }
        guard let menu else { return [] }
        let items = menu.elements(kAXChildrenAttribute).filter { $0.role == "AXMenuItem" }
        let titles = items.compactMap { item -> String? in
            guard let title = item.string(kAXTitleAttribute), !title.isEmpty, item.int(kAXEnabledAttribute) != 0 else { return nil }
            return title
        }
        _ = AXUIElementPerformAction(menu, kAXCancelAction as CFString)
        return titles
    }

    private static func choose(_ title: String, in alert: AXUIElement) {
        guard let button = ellipsis(in: fresh(alert)), AXUIElementPerformAction(button, kAXPressAction as CFString) == .success else {
            Speech.speakMessage(String(localized: "That did not work", comment: "Spoken message"))
            return
        }
        var item: AXUIElement?
        Poll.pumping(every: 0.05, limit: 0.8) {
            item = button.elements(kAXChildrenAttribute).first { $0.role == "AXMenu" }?
                .elements(kAXChildrenAttribute).first { $0.string(kAXTitleAttribute) == title }
            return item != nil
        }
        guard let item, AXUIElementPerformAction(item, kAXPressAction as CFString) == .success else {
            Speech.speakMessage(String(localized: "That did not work", comment: "Spoken message"))
            return
        }
    }
}
