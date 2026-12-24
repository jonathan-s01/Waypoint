// SPDX-License-Identifier: GPL-3.0-or-later
// Waypoint's window list (4 Dec 2026): any window read as a list you walk with Up and Down, built from its
// accessibility tree each time it is opened, so it shows what is there now, tells what can be changed, and leaves out
// what is not present. It is the hub's way into windows: nothing here is written for one app. An app's module only
// gives Hints (names for controls that have none, controls to leave out).
//
// What it makes of the tree (read from new Outlook's event window, probed 3 Dec 2026):
// - text is read only; a text field is edit when its value can be set, and "text field" when it can only be focused;
// - a date or time (Outlook's start and end) is typed: "5 12 2026", "5 dec", "tomorrow", "2:30 pm";
// - buttons, links and rows press; check boxes and sliders change in place; a pop-up button closes the list and
//   opens, so the app's own pop-up has the keyboard;
// - a short line of text followed by three or more controls heads a group ("7 Accepted" and the guests under it); a
//   short line followed by one control is that control's prefix ("Organizer: Alan"); a long run of controls is a group;
// - a web page is one item: Return reads its text, and its links are listed under it;
// - a control that is turned off, or has no name, is left out; so are scroll bars, splitters and pictures;
// - a button named Delete, Remove, Discard or Decline asks first, in a list of its own with Cancel at the top.
// Nothing is forced: when an app does not take a change the list says so and gives the field the keyboard.
import Foundation
import AppKit
import ApplicationServices

enum WindowList {
    /// What an app module can say about its windows.
    struct Hints {
        /// Spoken name by identifier. An empty name makes a text a header for the controls after it.
        var labels: [String: String] = [:]
        /// Identifiers left out.
        var hidden: Set<String> = []
        /// Names (as spoken) left out.
        var hiddenNames: Set<String> = []
        /// Text fields whose name has one of these words (lower case) are typed in with the keyboard itself, so the app
        /// offers its suggestions as it does for anyone typing (Outlook's people and place).
        var typedWords: [String] = []
        var title: String?
    }

    final class Node {
        enum Kind {
            case text, field, focusField, button, link, popup, row, document, group
            case toggle(Bool)
            /// A date and time picker: whether it holds a day, a time of day, or both.
            case stamp(date: Bool, time: Bool)
            case slider(min: Double, max: Double)
        }
        var kind: Kind
        var label: String
        var value: String
        var prefix: String?
        /// A field the keyboard types in (see Hints.typedWords).
        var typing = false
        var element: AXUIElement?
        var children: [Node] = []
        init(_ kind: Kind, label: String, value: String = "", element: AXUIElement? = nil) {
            self.kind = kind; self.label = label; self.value = value; self.element = element
        }
    }

    private final class Context {
        let window: AXUIElement
        let hints: Hints
        var title = ""
        init(window: AXUIElement, hints: Hints) { self.window = window; self.hints = hints }
    }

    // MARK: Opening

    static func focusedWindow() -> AXUIElement? {
        guard let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier else { return nil }
        let app = AXUIElementCreateApplication(pid)
        return app.element(kAXFocusedWindowAttribute) ?? app.element(kAXMainWindowAttribute)
    }

    /// The window as a list, at its first item. `window`: the focused window of the front app when none is given.
    static func open(window: AXUIElement? = nil, hints: Hints = Hints()) {
        guard let window = window ?? focusedWindow() else {
            Speech.speakMessage(String(localized: "no window to list", comment: "Spoken message"))
            return
        }
        let context = Context(window: window, hints: hints)
        let nodes = scan(window, hints: hints)
        let title = hints.title ?? window.string(kAXTitleAttribute).flatMap { $0.isEmpty ? nil : $0 } ?? String(localized: "window", comment: "A list's title: a window with no name")
        context.title = title
        TurnOverMenu.shared.openList(verbatim: title, items: nodes.enumerated().map { menuItem($1, context, path: [$0]) })
    }

    // MARK: Reading the window

    private static let skipped: Set<String> = ["AXScrollBar", "AXSplitter", "AXValueIndicator", "AXBusyIndicator", "AXMenuBar", "AXMenu",
                                                "AXImage", "AXProgressIndicator", "AXRuler", "AXGrowArea", "AXMatte"]

    static func scan(_ window: AXUIElement, hints: Hints) -> [Node] {
        var visited = 0
        let start = Date()
        // Set when the window was too long or too slow to read whole, which the list then says at its end.
        var cut = false
        func inTime() -> Bool {
            if visited < 4000, Date().timeIntervalSince(start) < 2.0 { return true }
            cut = true
            return false
        }
        func room(_ depth: Int) -> Bool { depth < 24 && inTime() }
        func settable(_ e: AXUIElement, _ name: String) -> Bool {
            var b: DarwinBoolean = false
            return AXUIElementIsAttributeSettable(e, name as CFString, &b) == .success && b.boolValue
        }

        func shape(_ n: Node) -> WindowListLogic.Shape {
            switch n.kind {
            case .text: return n.label.isEmpty && WindowListLogic.isHeaderText(n.value) ? .header : .other
            case .field, .focusField, .button, .link, .popup, .toggle, .slider, .row, .stamp: return .control
            case .document, .group: return .other
            }
        }

        /// Leaves out what only says the same thing twice: a heading that repeats the name of the control beside it
        /// ("Teams meeting" before its check box), and the drop-down button Outlook puts after a date or time.
        func deduped(_ nodes: [Node]) -> [Node] {
            var out: [Node] = []
            for (i, n) in nodes.enumerated() {
                switch n.kind {
                case .text where n.label.isEmpty:
                    let same = { (o: Node?) in o.map { $0.label.caseInsensitiveCompare(n.value) == .orderedSame } ?? false }
                    if same(i + 1 < nodes.count ? nodes[i + 1] : nil) || same(out.last) { continue }
                case .popup, .button:
                    if let prev = out.last, case .stamp = prev.kind, prev.label == n.label { continue }
                default: break
                }
                out.append(n)
            }
            return out
        }

        func grouped(_ all: [Node]) -> [Node] {
            let nodes = deduped(all)
            var out: [Node] = []
            for plan in WindowListLogic.plan(nodes.map(shape)) {
                switch plan {
                case .single(let i): out.append(nodes[i])
                case .prefixed(let i):
                    nodes[i + 1].prefix = nodes[i].value
                    out.append(nodes[i + 1])
                case .group(let header, let range):
                    let g = Node(.group, label: header.map { nodes[$0].value } ?? String(localized: "\(range.count) more", comment: "A group of controls with no heading: how many"))
                    g.children = Array(nodes[range])
                    out.append(g)
                }
            }
            return out
        }

        func children(of e: AXUIElement, _ depth: Int) -> [Node] {
            grouped(e.elements(kAXChildrenAttribute).flatMap { node($0, depth + 1) })
        }

        func text(of e: AXUIElement, _ budget: inout Int, links: inout [Node], parts: inout [String], _ depth: Int) {
            budget -= 1
            guard budget > 0, depth < 30, inTime() else { return }
            let role = e.role
            if role == "AXLink" {
                let name = e.string(kAXTitleAttribute) ?? e.string(kAXDescriptionAttribute) ?? ""
                if !name.isEmpty { links.append(Node(.link, label: name, element: e)) }
            }
            if role == "AXStaticText", let v = e.string(kAXValueAttribute), !v.isEmpty { parts.append(v); return }
            for c in e.elements(kAXChildrenAttribute) { text(of: c, &budget, links: &links, parts: &parts, depth + 1) }
        }

        func node(_ e: AXUIElement, _ depth: Int) -> [Node] {
            guard room(depth) else { return [] }
            visited += 1
            let at = e.attrs([kAXRoleAttribute, kAXSubroleAttribute, kAXIdentifierAttribute, kAXTitleAttribute, kAXDescriptionAttribute, kAXHelpAttribute,
                              kAXValueAttribute, kAXEnabledAttribute])
            let role = at[kAXRoleAttribute] as? String ?? ""
            let id = at[kAXIdentifierAttribute] as? String ?? ""
            if hints.hidden.contains(id) || skipped.contains(role) { return [] }
            let enabled = (at[kAXEnabledAttribute] as? NSNumber)?.boolValue ?? true
            let title = at[kAXTitleAttribute] as? String
            let desc = at[kAXDescriptionAttribute] as? String
            let value = (at[kAXValueAttribute] as? String) ?? (at[kAXValueAttribute] as? NSNumber)?.stringValue ?? ""
            let name = hints.labels[id] ?? WindowListLogic.label(title: title, description: desc, help: at[kAXHelpAttribute] as? String, id: id)
            if !name.isEmpty, hints.hiddenNames.contains(name) { return [] }

            switch role {
            case "AXStaticText":
                let t = value.isEmpty ? (title ?? "") : value
                guard !t.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return [] }
                return [Node(.text, label: hints.labels[id] ?? (id.hasPrefix("_NS:") ? "" : WindowListLogic.humanise(id)), value: t, element: e)]
            case "AXButton", "AXMenuButton", "AXDisclosureTriangle":
                guard enabled, !name.isEmpty else { return [] }
                return [Node(.button, label: name, element: e)]
            case "AXLink":
                guard enabled, !name.isEmpty else { return [] }
                return [Node(.link, label: name, element: e)]
            case "AXPopUpButton":
                guard enabled, !name.isEmpty else { return [] }
                return [Node(.popup, label: name, value: value, element: e)]
            case "AXDateTimeArea":
                guard enabled, !name.isEmpty, let date = at[kAXValueAttribute] as? Date else { return [] }
                let parts = (e.attr("AXDateTimeComponents") as? NSNumber)?.intValue ?? 0
                let hasDate = parts & 0xE0 != 0, hasTime = parts & 0x0C != 0
                guard hasDate || hasTime else { return [] }
                return [Node(settable(e, kAXValueAttribute) ? .stamp(date: hasDate, time: hasTime) : .text, label: name, value: WindowListLogic.describe(date, date: hasDate, time: hasTime), element: e)]
            case "AXCheckBox", "AXRadioButton", "AXSwitch":
                guard enabled, !name.isEmpty else { return [] }
                return [Node(.toggle(value == "1"), label: name, element: e)]
            case "AXSlider":
                guard enabled, !name.isEmpty else { return [] }
                let lo = (e.attr(kAXMinValueAttribute) as? NSNumber)?.doubleValue ?? 0, hi = (e.attr(kAXMaxValueAttribute) as? NSNumber)?.doubleValue ?? 100
                // One with no range (a player with nothing in it) cannot be moved: its step would be nothing.
                return [Node(hi > lo && settable(e, kAXValueAttribute) ? .slider(min: lo, max: hi) : .text, label: name, value: value, element: e)]
            case "AXTextField", "AXTextArea", "AXSearchField", "AXComboBox":
                guard enabled || !value.isEmpty else { return [] }
                let spoken = WindowListLogic.takesSpokenTyping(subrole: at[kAXSubroleAttribute] as? String)
                let kind: Node.Kind = !enabled ? .text : spoken && settable(e, kAXValueAttribute) ? .field : settable(e, kAXFocusedAttribute) ? .focusField : .text
                let field = Node(kind, label: name, value: value, element: e)
                if case .field = kind, !name.isEmpty { field.typing = hints.typedWords.contains { name.lowercased().contains($0) } }
                return [field]
            case "AXWebArea":
                var budget = 1500
                var links: [Node] = [], parts: [String] = []
                text(of: e, &budget, links: &links, parts: &parts, 0)
                let body = parts.joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
                guard !body.isEmpty || !links.isEmpty else { return [] }
                let doc = Node(.document, label: name.isEmpty ? String(localized: "page", comment: "A web page in a window list") : name, value: body, element: e)
                doc.children = links
                return [doc]
            case "AXTable", "AXOutline", "AXList":
                var rows: [Node] = []
                for row in e.elements(kAXChildrenAttribute).prefix(150) {
                    guard inTime() else { break }
                    guard row.role == "AXRow" else { continue }
                    var budget = 40
                    var links: [Node] = [], parts: [String] = []
                    text(of: row, &budget, links: &links, parts: &parts, 0)
                    var label = parts.prefix(5).joined(separator: ", ")
                    if label.isEmpty { label = row.string(kAXDescriptionAttribute) ?? row.string(kAXTitleAttribute) ?? "" }
                    if !label.isEmpty { rows.append(Node(.row, label: label, element: row)) }
                }
                guard !rows.isEmpty else { return [] }
                let g = Node(.group, label: name.isEmpty ? String(localized: "list", comment: "A table or list in a window list") : name)
                g.children = rows
                return [g]
            default:
                let kids = children(of: e, depth)
                if role == "AXToolbar" || title == "Toolbar" || desc?.hasSuffix("Toolbar") == true, !kids.isEmpty {
                    let g = Node(.group, label: desc?.hasSuffix("Toolbar") == true && desc != "Toolbar" ? desc!.lowercased() : String(localized: "toolbar", comment: "A window's toolbar in a window list"))
                    g.children = kids
                    return [g]
                }
                return kids
            }
        }

        let nodes = grouped(window.elements(kAXChildrenAttribute).flatMap { node($0, 1) })
        return cut ? nodes + [Node(.text, label: "", value: String(localized: "there is more in this window than could be listed", comment: "The last row of a window list that was cut short"))] : nodes
    }

    // MARK: The list

    private static func title(_ n: Node) -> String {
        let lead = n.prefix.map { "\($0): " } ?? ""
        switch n.kind {
        case .text: return n.label.isEmpty ? n.value : "\(n.label): \(n.value)"
        case .field:
            let v = n.value.isEmpty ? String(localized: "empty", comment: "A text field with nothing in it") : n.value
            return n.label.isEmpty ? String(localized: "\(lead)\(v), edit", comment: "An editable field: its text") : String(localized: "\(lead)\(n.label): \(v), edit", comment: "An editable field: its name and text")
        case .focusField:
            let v = n.value.isEmpty ? String(localized: "empty", comment: "A text field with nothing in it") : n.value
            return n.label.isEmpty ? String(localized: "\(lead)\(v), text field", comment: "A text field: its text") : String(localized: "\(lead)\(n.label): \(v), text field", comment: "A text field: its name and text")
        case .button, .row: return n.kind.isRow ? n.label : String(localized: "\(lead)\(n.label), button", comment: "A button in a window list: its name")
        case .link: return String(localized: "\(n.label), link", comment: "A link in a window list: its name")
        case .popup: return String(localized: "\(n.label): \(n.value), pop-up button", comment: "A pop-up button in a window list: its name and choice")
        case .toggle, .slider: return n.label
        case .stamp(let date, let time):
            return String(localized: "\(lead)\(n.label): \(n.value), \(date && time ? "date and time" : date ? "date" : "time")", comment: "A date or time picker in a window list: its name, its value, and what it holds")
        case .document: return String(localized: "\(n.label), text, \(n.children.count) links", comment: "A web page in a window list: its name and how many links")
        case .group: return "\(n.label), \(n.children.count)"
        }
    }

    private static func menuItem(_ n: Node, _ ctx: Context, path: [Int]) -> MenuItem {
        let t = title(n)
        switch n.kind {
        case .text:
            return MenuItem(verbatim: t, .select { Speech.cancel(); Speech.speakMessage(n.value) }, hint: String(localized: "read only. Return reads it again", comment: "A menu hint"))
        case .field where n.typing:
            return MenuItem(verbatim: t, .action { typeInto(n, ctx, path: path) }, hint: String(localized: "Return types in it, with the app's own suggestions", comment: "A menu hint"))
        case .field:
            return MenuItem(verbatim: t, .action { edit(n, ctx, path: path) }, hint: String(localized: "Return edits it", comment: "A menu hint"))
        case .focusField:
            return MenuItem(verbatim: t, .action { focus(n) }, hint: String(localized: "Return puts the keyboard in it", comment: "A menu hint"))
        case .button, .link, .row:
            if WindowListLogic.isDestructive(n.label) {
                return MenuItem(verbatim: t, .submenu {
                    [MenuItem(verbatim: String(localized: "Cancel", comment: "A choice that changes nothing"), .action { Speech.speakMessage(String(localized: "cancelled", comment: "Spoken message")) }),
                     MenuItem(verbatim: String(localized: "Yes, \(n.label)", comment: "A choice that goes ahead: %@ is what the button says"), .action { press(n, ctx, generation: nil) })]
                }, hint: String(localized: "asks first", comment: "A menu hint"))
            }
            return MenuItem(verbatim: t, .select { press(n, ctx, generation: TurnOverMenu.shared.listGeneration) })
        case .stamp(let date, let time):
            let how = date && time ? String(localized: "Return types it: the day, then the time", comment: "A menu hint")
                : date ? String(localized: "Return types it: day, month and year, like 5 12 2026, or 5 dec, or tomorrow", comment: "A menu hint")
                : String(localized: "Return types it: the time, like 2:30 pm or 1430", comment: "A menu hint")
            return MenuItem(verbatim: t, .action { editStamp(n, ctx, path: path) }, hint: how)
        case .popup:
            return MenuItem(verbatim: t, .action { _ = press(n.element); Speech.speakMessage(n.label) }, hint: String(localized: "Return opens it in the app", comment: "A menu hint"))
        case .toggle:
            return MenuItem(verbatim: t, .toggle(get: { if case .toggle(let on) = n.kind { return on } else { return false } }, set: { _ in
                _ = press(n.element)
                Poll.pumping(every: 0.05, limit: 0.15) { false }
                if let e = n.element { n.kind = .toggle((e.attr(kAXValueAttribute) as? NSNumber)?.intValue == 1) }
            }))
        case .slider(let lo, let hi):
            let range = hi - lo
            return MenuItem(verbatim: t, .number(get: { Double(n.value) ?? lo }, set: { v in
                guard let e = n.element, AXUIElementSetAttributeValue(e, kAXValueAttribute as CFString, NSNumber(value: v)) == .success else { Tones.edge(); return }
                n.value = String(v)
            }, step: range / 20, min: lo, max: hi, format: { String(format: "%g", $0) }))
        case .document:
            return MenuItem(verbatim: t, .submenu {
                var items = [MenuItem(verbatim: String(localized: "Read the text", comment: "A choice: reads a page's text"), .select { Speech.cancel(); Speech.speakMessage(n.value) })]
                items += n.children.map { l in MenuItem(verbatim: title(l), .select { press(l, ctx, generation: TurnOverMenu.shared.listGeneration) }) }
                return items
            })
        case .group:
            return MenuItem(verbatim: t, .submenu { n.children.enumerated().map { menuItem($1, ctx, path: path + [$0]) } })
        }
    }

    // MARK: What a press does

    @discardableResult
    private static func press(_ e: AXUIElement?) -> Bool {
        guard let e else { return false }
        return AXUIElementPerformAction(e, kAXPressAction as CFString) == .success
    }

    /// Presses, then looks at what happened: a window that took the keyboard becomes the list; otherwise the list is
    /// read again where it is, so it shows what the press changed.
    private static func press(_ n: Node, _ ctx: Context, generation: Int?) {
        var ok = press(n.element)
        if !ok, let e = n.element { ok = AXUIElementSetAttributeValue(e, kAXSelectedAttribute as CFString, kCFBooleanTrue) == .success }
        guard ok else { Tones.edge(); Speech.speakMessage(String(localized: "\(n.label) did not respond", comment: "Spoken message: a press had no effect")); return }
        var pid: pid_t = 0
        AXUIElementGetPid(ctx.window, &pid)
        let app = AXUIElementCreateApplication(pid)
        var current: AXUIElement?
        let moved = Poll.pumping(every: 0.05, limit: 0.6) {
            current = app.element(kAXFocusedWindowAttribute)
            return current.map { !CFEqual($0, ctx.window) } ?? false
        }
        if moved, let current { open(window: current, hints: ctx.hints); return }
        guard let generation else { return }
        Poll.pumping(every: 0.05, limit: 0.15) { false }
        let items = scan(ctx.window, hints: ctx.hints).enumerated().map { menuItem($1, ctx, path: [$0]) }
        TurnOverMenu.shared.refreshList(generation: generation, items: items) { $0 }
    }

    /// Asks for the new text, sets it, and checks Outlook (or whatever app) took it. When it did not, the field has the
    /// keyboard so the change can be typed there; nothing is forced.
    private static func edit(_ n: Node, _ ctx: Context, path: [Int]) {
        guard let e = n.element else { return }
        LineInput.ask(n.label.isEmpty ? String(localized: "text", comment: "Asking for text to put in a field") : n.label, initial: n.value) { text in
            guard let text else { reopen(ctx, path: path); return }
            _ = AXUIElementSetAttributeValue(e, kAXValueAttribute as CFString, text as CFString)
            Poll.pumping(every: 0.05, limit: 0.3) { e.string(kAXValueAttribute) == text }
            if e.string(kAXValueAttribute) == text {
                reopen(ctx, path: path)
            } else {
                focus(n)
                Speech.speakMessage(String(localized: "the app did not take the change. The field has the keyboard, type it there", comment: "Spoken message"))
            }
        }
    }

    /// A field that suggests as it is typed in (people, places): the keyboard goes to the field and every key is sent on
    /// to the app, so the app's own suggestions work. What the field turns into is said as it changes: the completed
    /// part as you type, the whole field as Up and Down go through the suggestions. Return (or Tab) goes on with what
    /// is there and comes back to the list; Escape comes back leaving the field as it is. Observed with new Outlook's
    /// people field on 3 Dec 2026: it puts the suggestion in the box while typing, but shows its suggestions in nothing
    /// accessibility can read.
    private static func typeInto(_ n: Node, _ ctx: Context, path: [Int]) {
        guard let e = n.element else { return }
        onMain(after: 0.2) {
            guard AXUIElementSetAttributeValue(e, kAXFocusedAttribute as CFString, kCFBooleanTrue) == .success else { focus(n); return }
            Poll.pumping(every: 0.05, limit: 0.3) { (e.attr(kAXFocusedAttribute) as? NSNumber)?.boolValue == true }
            var last = e.string(kAXValueAttribute) ?? ""
            var end = CFRange(location: last.utf16.count, length: 0)
            if let at = AXValueCreate(.cfRange, &end) { _ = AXUIElementSetAttributeValue(e, kAXSelectedTextRangeAttribute as CFString, at) }
            Speech.clearTypedWordBuffer()
            let name = n.label.isEmpty ? String(localized: "text", comment: "Asking for text to put in a field") : n.label
            Speech.speakMessage(config.presentation.speakHints
                                ? String(localized: "\(name), typing. Return goes on with it. Escape leaves it as it is", comment: "Spoken message: the keyboard is in a field that suggests")
                                : String(localized: "\(name), typing", comment: "Spoken message: the keyboard is in a field that suggests"))
            var generation = 0

            @MainActor func leave(after delay: Double) {
                generation += 1
                Speech.clearTypedWordBuffer()
                onMain(after: delay) { reopen(ctx, path: path) }
            }

            @MainActor func said(_ g: KeyboardGesture, typed: Character?) {
                generation += 1
                let mine = generation
                onMain(after: 0.18) {
                    guard mine == generation else { return }
                    let value = e.string(kAXValueAttribute) ?? ""
                    let completion = e.string(kAXSelectedTextAttribute) ?? ""
                    if g.keyName == "upArrow" || g.keyName == "downArrow" {
                        Speech.cancel()
                        Speech.speakMessage(value.isEmpty ? String(localized: "empty", comment: "A text field with nothing in it") : value)
                    } else if !completion.isEmpty {
                        Speech.speakMessage(completion)
                    } else if typed == "\u{8}", last.count == value.count + 1, last.hasPrefix(value), let gone = last.last {
                        LineInput.echoDeleted(gone)
                    }
                    last = value
                }
            }

            @MainActor func next() {
                InputManager.captureNext = { g in
                    guard let g else { leave(after: 0.05); return }
                    switch g.keyName {
                    case "enter", "numpadEnter", "tab":
                        g.send()
                        leave(after: 0.4)
                        return
                    default:
                        g.send()
                        var typed: Character?
                        if let ch = g.typedCharacter, g.modifiers.subtracting(.shift).isEmpty {
                            typed = ch
                            if ch != "\u{8}" { LineInput.echoTyped(ch) }
                        }
                        said(g, typed: typed)
                    }
                    next()
                }
            }
            next()
        }
    }

    /// The list put back where it was, read again, so it shows what the change did (Outlook moves the end time with the start).
    private static func reopen(_ ctx: Context, path: [Int]) {
        var levels: [(title: String, items: [MenuItem], index: Int)] = []
        var nodes = scan(ctx.window, hints: ctx.hints)
        var title = ctx.title
        var walked: [Int] = []
        for index in path {
            guard nodes.indices.contains(index) else { break }
            let here = walked
            levels.append((title, nodes.enumerated().map { menuItem($1, ctx, path: here + [$0]) }, index))
            title = nodes[index].label
            nodes = nodes[index].children
            walked.append(index)
        }
        if levels.isEmpty { open(window: ctx.window, hints: ctx.hints) } else { TurnOverMenu.shared.restoreList(levels) }
    }

    /// A date or time typed in words and numbers. Each piece it cannot read is said, nothing is changed from it, and
    /// the list comes back either way. When the app does not take the new value, the picker has the keyboard.
    private static func editStamp(_ n: Node, _ ctx: Context, path: [Int]) {
        guard let e = n.element, case .stamp(let hasDate, let hasTime) = n.kind else { return }
        let calendar = Calendar.current
        let current = (e.attr(kAXValueAttribute) as? Date) ?? Date()
        func give(_ reason: String) { Tones.edge(); Speech.speakMessage(reason); reopen(ctx, path: path) }

        func finish(day: DateComponents?, clock: (hour: Int, minute: Int)?) {
            var c = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: current)
            if let day { c.year = day.year; c.month = day.month; c.day = day.day }
            if let clock { c.hour = clock.hour; c.minute = clock.minute }
            guard let target = calendar.date(from: c) else { give(String(localized: "that is not a date I can set", comment: "Spoken message")); return }
            _ = AXUIElementSetAttributeValue(e, kAXValueAttribute as CFString, target as NSDate)
            let took = Poll.pumping(every: 0.05, limit: 0.4) { ((e.attr(kAXValueAttribute) as? Date).map { abs($0.timeIntervalSince(target)) < 60 }) ?? false }
            if took { reopen(ctx, path: path); return }
            focus(n)
            Speech.speakMessage(String(localized: "the app did not take the change. The picker has the keyboard, type it there", comment: "Spoken message"))
        }

        func askTime(day: DateComponents?) {
            guard hasTime else { finish(day: day, clock: nil); return }
            LineInput.ask(String(localized: "\(n.label), time", comment: "Asking for a time: %@ is the picker's name")) { text in
                let typed = text?.trimmingCharacters(in: .whitespaces) ?? ""
                if text == nil { reopen(ctx, path: path); return }
                if typed.isEmpty { finish(day: day, clock: nil); return }
                guard let clock = WindowListLogic.parseClock(typed) else { give(String(localized: "I could not read \(typed) as a time", comment: "Spoken message")); return }
                finish(day: day, clock: clock)
            }
        }

        if hasDate {
            LineInput.ask(String(localized: "\(n.label), day, month and year", comment: "Asking for a date: %@ is the picker's name")) { text in
                let typed = text?.trimmingCharacters(in: .whitespaces) ?? ""
                if text == nil { reopen(ctx, path: path); return }
                if typed.isEmpty { askTime(day: nil); return }
                guard let day = WindowListLogic.parseDay(typed, now: Date(), calendar: calendar) else { give(String(localized: "I could not read \(typed) as a date", comment: "Spoken message")); return }
                askTime(day: day)
            }
        } else {
            askTime(day: nil)
        }
    }

    private static func focus(_ n: Node) {
        guard let e = n.element else { return }
        if AXUIElementSetAttributeValue(e, kAXFocusedAttribute as CFString, kCFBooleanTrue) == .success {
            Speech.speakMessage(String(localized: "\(n.label), editing", comment: "Spoken message: a field has the keyboard"))
        } else {
            Tones.edge()
            Speech.speakMessage(String(localized: "could not move the keyboard to \(n.label)", comment: "Spoken message"))
        }
    }
}

private extension WindowList.Node.Kind {
    var isRow: Bool { if case .row = self { return true } else { return false } }
}
