// SPDX-License-Identifier: GPL-3.0-or-later
// Waypoint's Outlook calendar (27 Nov 2026): the new Outlook's calendar read as a diary, from its own window, with no
// network and no account access. Outlook's AppleScript is empty in the new app (1 calendar, 0 events, 27 Nov 2026),
// and this account allows no app registration, so the only way in is accessibility.
//
// What Outlook gives accessibility (new Outlook 16.115.2, probed 27 Nov 2026, Day, Week and New event):
// - the window is titled "Calendar"; the header has buttons with identifiers cal_grid_header_today, _previous, _next,
//   the range text cal_grid_header_date_range and the view switcher cal_grid_header_view_switcher (a popup);
// - each calendar shown is a group "Calendar view with tabs: <name>", beside the others; in it an all-day row
//   ("All day and multi-day events for <date>") and one group per day ("Fri, Nov 27, 2026") of event buttons;
// - an event button says only "Title, Microsoft Teams Meeting" (no time, no place); its child button has the actions
//   "Show event" and "Open event". "Show event" opens an AXPopover (a child of the event button) with subjectField,
//   dateField, timeField, locationField and joinOnlineMeeting: the only place the time is. It answers in about 100 ms;
//   Outlook cancels it with AXCancel;
// - the calendars are checkbox rows "Name; Shown" or "Name; Hidden" in the navigation pane's outline.
import Foundation
import AppKit
import ApplicationServices

enum OutlookCalendar {
    static let bundleID = "com.microsoft.Outlook"

    /// The Hub's O: Outlook (started if it is not running, brought forward), then its Calendar.
    static func registerHub() {
        Hub.register(Hub.Entry(key: "o", title: String(localized: "Outlook calendar", comment: "A Hub entry"),
                               hint: String(localized: "Goes to Outlook's calendar, from anywhere", comment: "A Hub entry's hint")) { open() })
        Hub.register(Hub.Entry(key: "n", title: String(localized: "New Outlook event", comment: "A Hub entry"),
                               hint: String(localized: "Goes to the new event already open, or starts one, in its subject", comment: "A Hub entry's hint")) { newEvent() })
    }

    /// What the window list calls the parts of Outlook's event window (probed 3 Dec 2026: an invitation, and a new event).
    static let eventHints = WindowList.Hints(
        labels: ["subjectField": "subject", "recurrenceField": "when", "dateField": "date", "timeField": "time", "locationField": "location",
                 "organizerField": "", "acceptedAttendeesField": "", "tentativelyAcceptedAttendeesField": "",
                 "declinedAttendeesField": "", "noResponseAttendeesField": ""],
        hiddenNames: ["More Items", "Collapse the event header", "View with a light background", "Copilot"],
        typedWords: ["attendees", "location", "people"])

    private static func isNewEvent(_ window: AXUIElement?) -> Bool {
        (window?.string(kAXTitleAttribute) ?? "").hasPrefix("New Event")
    }

    /// The Hub's N: a new event window already open is brought forward (its Window menu entry); only when there is none
    /// is one started, from the File menu, which works from any view (the New Event button is on the calendar only).
    static func newEvent() {
        guard let running = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first, !running.isTerminated else {
            open { window in startNewEvent(in: window) }
            return
        }
        let front = NSWorkspace.shared.frontmostApplication
        if front?.processIdentifier != running.processIdentifier {
            ApplicationChooser.switchTo(.init(pid: running.processIdentifier, name: "Outlook", windows: []), window: nil, previous: front)
        }
        let app = AXUIElementCreateApplication(running.processIdentifier)
        func settled(_ done: () -> Bool) -> Bool { Poll.pumping(every: 0.05, limit: 1.5, done) }
        if isNewEvent(focusedWindow(app)) {
            Speech.cancel(); Speech.speakMessage(String(localized: "new event, already open", comment: "Spoken message")); return
        }
        if pressMenu(app, ["Window", "New Event"], contains: true), settled({ isNewEvent(focusedWindow(app)) }) {
            Speech.cancel(); Speech.speakMessage(String(localized: "new event, already open", comment: "Spoken message")); return
        }
        startNewEvent(app: app)
    }

    /// File > New > Event, then waits for the new window to take the keyboard.
    private static func startNewEvent(app: AXUIElement) {
        guard pressMenu(app, ["File", "New", "Event"]) else {
            if let window = mainWindow(app) { startNewEvent(in: window) }
            else { Tones.edge(); Speech.speakMessage(String(localized: "could not start a new event", comment: "Spoken message")) }
            return
        }
        let opened = Poll.pumping(every: 0.05, limit: 2.0) { isNewEvent(focusedWindow(app)) }
        Speech.cancel()
        Speech.speakMessage(opened ? String(localized: "new event, subject", comment: "Spoken message") : String(localized: "the new event did not open", comment: "Spoken message"))
    }

    /// Presses New Event on the calendar's window; Outlook opens its window with the keyboard in the subject.
    static func startNewEvent(in window: AXUIElement) {
        guard let button = window.elements(kAXChildrenAttribute).first(where: { $0.role == "AXButton" && $0.string(kAXDescriptionAttribute) == "New Event" }) else {
            Tones.edge(); Speech.speakMessage(String(localized: "could not find Outlook's New Event button", comment: "Spoken message")); return
        }
        var pid: pid_t = 0
        AXUIElementGetPid(window, &pid)
        let app = AXUIElementCreateApplication(pid)
        _ = AXUIElementPerformAction(button, kAXPressAction as CFString)
        let opened = Poll.pumping(every: 0.05, limit: 2.0) { focusedWindow(app).map { $0.string(kAXIdentifierAttribute) != mainWindowID } ?? false }
        Speech.cancel()
        Speech.speakMessage(opened ? String(localized: "new event, subject", comment: "Spoken message") : String(localized: "the new event did not open", comment: "Spoken message"))
    }

    static func open(then: (@MainActor @Sendable (AXUIElement) -> Void)? = nil) {
        let front = NSWorkspace.shared.frontmostApplication
        if let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first, !app.isTerminated {
            if front?.processIdentifier != app.processIdentifier {
                ApplicationChooser.switchTo(.init(pid: app.processIdentifier, name: "Outlook", windows: []), window: nil, previous: front)
            }
            show(pid: app.processIdentifier, tries: 0, then: then)
            return
        }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else {
            Speech.speakMessage(String(localized: "Outlook is not installed", comment: "Spoken message"))
            return
        }
        Speech.speakMessage(String(localized: "opening Outlook", comment: "Spoken message"))
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration()) { app, error in
            onMain {
                guard let app else {
                    Speech.speakMessage(String(localized: "could not open Outlook: \(error?.localizedDescription ?? "")", comment: "An app could not open: why"))
                    return
                }
                show(pid: app.processIdentifier, tries: 0, then: then)
            }
        }
    }

    /// Waits (a launch takes a while) for a window, then presses the Calendar button on Outlook's side bar.
    private static func show(pid: pid_t, tries: Int, then: (@MainActor @Sendable (AXUIElement) -> Void)?) {
        let app = AXUIElementCreateApplication(pid)
        // An event's window in front: Calendar on the Window menu brings the calendar back to the keyboard.
        if tries == 0, let fw = focusedWindow(app), fw.string(kAXIdentifierAttribute) != mainWindowID { _ = pressMenu(app, ["Window", "Calendar"]) }
        guard let window = mainWindow(app) else {
            if tries < 40 { DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { show(pid: pid, tries: tries + 1, then: then) } }
            else { Speech.speakMessage(String(localized: "Outlook has no window", comment: "Spoken message")) }
            return
        }
        if isCalendar(window) { if let then { then(window) } else { arrived(window) }; return }
        guard let button = navigationButton("Calendar", in: window) else {
            if tries < 40 { DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { show(pid: pid, tries: tries + 1, then: then) } }
            else { Speech.speakMessage(String(localized: "could not find Outlook's Calendar button", comment: "Spoken message")) }
            return
        }
        _ = AXUIElementPerformAction(button, kAXPressAction as CFString)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { show(pid: pid, tries: tries + 8, then: then) }
    }

    private static func arrived(_ window: AXUIElement) {
        let range = header("cal_grid_header_date_range", in: window)?.string(kAXValueAttribute) ?? ""
        Speech.cancel()
        Speech.speakMessage(range.isEmpty ? String(localized: "Outlook calendar", comment: "Spoken message") : String(localized: "Outlook calendar, \(range)", comment: "Spoken message: then the dates showing"))
    }

    static let mainWindowID = "OutlookWindow"

    static func focusedWindow(_ app: AXUIElement) -> AXUIElement? {
        app.element(kAXFocusedWindowAttribute) ?? app.element(kAXMainWindowAttribute)
    }

    /// With an event's window open, Outlook's window list came back empty (probed 3 Dec 2026), so the calendar's own
    /// window is also looked for as the main window.
    static func mainWindow(_ app: AXUIElement) -> AXUIElement? {
        for w in [app.element(kAXFocusedWindowAttribute), app.element(kAXMainWindowAttribute)] {
            if let w, w.string(kAXIdentifierAttribute) == mainWindowID { return w }
        }
        return app.elements(kAXWindowsAttribute).first { $0.string(kAXIdentifierAttribute) == mainWindowID }
    }

    static func raise(_ window: AXUIElement) {
        _ = AXUIElementPerformAction(window, kAXRaiseAction as CFString)
        _ = AXUIElementSetAttributeValue(window, kAXMainAttribute as CFString, kCFBooleanTrue)
        _ = AXUIElementSetAttributeValue(window, kAXFocusedAttribute as CFString, kCFBooleanTrue)
    }

    /// Presses a menu item of Outlook's menu bar by its titles (Window, Calendar). The last title may be part of the
    /// item's title when `contains`. Menu items answer AXPress without being opened (probed 3 Dec 2026).
    @discardableResult
    static func pressMenu(_ app: AXUIElement, _ path: [String], contains: Bool = false) -> Bool {
        guard let first = path.first else { return false }
        let bars = app.elements(kAXChildrenAttribute).filter { $0.role == "AXMenuBar" } + [app.element(kAXMenuBarAttribute)].compactMap { $0 }
        func item(_ parent: AXUIElement, _ title: String, partial: Bool) -> AXUIElement? {
            let all = parent.elements(kAXChildrenAttribute)
            let items = all.first { $0.role == "AXMenu" }?.elements(kAXChildrenAttribute) ?? all
            return items.first { ($0.string(kAXTitleAttribute) ?? "") == title }
                ?? (partial ? items.first { ($0.string(kAXTitleAttribute) ?? "").contains(title) } : nil)
        }
        for bar in bars {
            guard var node = item(bar, first, partial: false) else { continue }
            var found = true
            for (i, title) in path.dropFirst().enumerated() {
                guard let next = item(node, title, partial: contains && i == path.count - 2) else { found = false; break }
                node = next
            }
            if found { return AXUIElementPerformAction(node, kAXPressAction as CFString) == .success }
        }
        return false
    }

    static func isCalendar(_ window: AXUIElement) -> Bool {
        let t = window.string(kAXTitleAttribute) ?? ""
        return t == "Calendar" || t.hasPrefix("Calendar •")
    }

    /// The header's controls are children of the window itself.
    static func header(_ id: String, in window: AXUIElement) -> AXUIElement? {
        window.elements(kAXChildrenAttribute).first { $0.string(kAXIdentifierAttribute) == id }
    }

    /// A button of the side bar (Mail, Calendar, People…): its help is its name.
    static func navigationButton(_ name: String, in window: AXUIElement) -> AXUIElement? {
        for group in window.elements(kAXChildrenAttribute) where group.role == "AXGroup" {
            for b in group.elements(kAXChildrenAttribute) where b.role == "AXButton" && b.string(kAXHelpAttribute) == name { return b }
        }
        return nil
    }
}

final class OutlookAppModule: AppModule {
    static let bundleID = OutlookCalendar.bundleID

    private struct Event {
        var found: OutlookCalendarLogic.Found
        var element: AXUIElement
    }
    private struct Details { var date: String; var time: String; var place: String }

    /// The event the reading is on (its key), and what was learned of events from their pop-ups, kept until the page
    /// or the view changes.
    private var cursor: String?
    private var details: [String: Details] = [:]

    required init(pid: pid_t, bundleIdentifier: String, appName: String) {
        super.init(pid: pid, bundleIdentifier: bundleIdentifier, appName: appName)
        let cat = "Outlook calendar"
        func add(_ name: String, _ description: String, _ key: String, _ run: @escaping (OutlookAppModule) -> Void) {
            script("ol_\(name)", description, gestures: ["kb:\(key)"], category: cat) { [weak self] _ in if let self { run(self) } }
                .isAvailable = { [weak self] in self?.inGrid() == true }
        }
        add("next", String(localized: "The next day, week or month", comment: "A command, as the key list and keyboard help say it"), "rightArrow") { $0.turn(forward: true) }
        add("previous", String(localized: "The previous day, week or month", comment: "A command, as the key list and keyboard help say it"), "leftArrow") { $0.turn(forward: false) }
        add("nextEvent", String(localized: "The next event, with its time", comment: "A command, as the key list and keyboard help say it"), "downArrow") { $0.moveEvent(1) }
        add("previousEvent", String(localized: "The previous event, with its time", comment: "A command, as the key list and keyboard help say it"), "upArrow") { $0.moveEvent(-1) }
        add("today", String(localized: "Back to today", comment: "A command, as the key list and keyboard help say it"), "t") { $0.today() }
        add("day", String(localized: "Day view", comment: "A command, as the key list and keyboard help say it"), "d") { $0.setView("d") }
        add("week", String(localized: "Week view", comment: "A command, as the key list and keyboard help say it"), "w") { $0.setView("w") }
        add("month", String(localized: "Month view", comment: "A command, as the key list and keyboard help say it"), "m") { $0.setView("m") }
        add("workWeek", String(localized: "Work week view", comment: "A command, as the key list and keyboard help say it"), "k") { $0.setView("k") }
        add("agenda", String(localized: "Reads every event showing, with times", comment: "A command, as the key list and keyboard help say it"), "r") { $0.readAll() }
        add("calendars", String(localized: "Lists your calendars; Return shows or hides one", comment: "A command, as the key list and keyboard help say it"), "c") { $0.calendarsMenu() }
        add("newEvent", String(localized: "A new event, in its subject", comment: "A command, as the key list and keyboard help say it"), "n") { $0.newEvent() }
        add("join", String(localized: "Joins the event's Teams meeting", comment: "A command, as the key list and keyboard help say it"), "j") { $0.join() }
        add("weekBack", String(localized: "A week back, in any view", comment: "A command, as the key list and keyboard help say it"), "shift+leftArrow") { $0.jump(weeks: -1) }
        add("weekForward", String(localized: "A week forward, in any view", comment: "A command, as the key list and keyboard help say it"), "shift+rightArrow") { $0.jump(weeks: 1) }
        add("monthBack", String(localized: "A month back, in any view", comment: "A command, as the key list and keyboard help say it"), "option+leftArrow") { $0.jump(months: -1) }
        add("monthForward", String(localized: "A month forward, in any view", comment: "A command, as the key list and keyboard help say it"), "option+rightArrow") { $0.jump(months: 1) }
        add("search", String(localized: "Goes to Outlook's search box", comment: "A command, as the key list and keyboard help say it"), "/") { $0.search() }
        add("help", String(localized: "Lists the calendar's keys", comment: "A command, as the key list and keyboard help say it"), "shift+/") { $0.gridHelp() }
        script("ol_open", String(localized: "Opens the event, and moves into its window", comment: "A command, as the key list and keyboard help say it"), gestures: ["kb:enter"], category: cat) { [weak self] _ in self?.openCursor() }
            .isAvailable = { [weak self] in
                guard let self, self.cursor != nil, self.inGrid(), let f = self.focused() else { return false }
                return ["AXGroup", "AXWindow", "AXScrollArea"].contains(f.role)
            }

        let ev = "Outlook event"
        func addEvent(_ name: String, _ description: String, _ key: String, _ run: @escaping (OutlookAppModule) -> Void) {
            script("olev_\(name)", description, gestures: ["kb:\(key)"], category: ev) { [weak self] _ in if let self { run(self) } }
                .isAvailable = { [weak self] in self?.inEvent() == true }
        }
        addEvent("read", String(localized: "In an event's window: reads the event again", comment: "A command, as the key list and keyboard help say it"), "r") { $0.speakEvent() }
        addEvent("people", String(localized: "In an event's window: lists who is invited", comment: "A command, as the key list and keyboard help say it"), "a") { $0.peopleMenu() }
        addEvent("body", String(localized: "In an event's window: reads the invitation's text", comment: "A command, as the key list and keyboard help say it"), "b") { $0.readBody() }
        addEvent("join", String(localized: "In an event's window: joins its Teams meeting", comment: "A command, as the key list and keyboard help say it"), "j") { $0.joinFromEvent() }
        addEvent("close", String(localized: "In an event's window: closes it, back to the calendar", comment: "A command, as the key list and keyboard help say it"), "escape") { $0.closeEvent() }
        addEvent("list", String(localized: "In an event's window: lists everything in it, to go through with Up and Down and change", comment: "A command, as the key list and keyboard help say it"), "downArrow") { $0.listEvent() }
        addEvent("listUp", String(localized: "In an event's window: lists everything in it, from the end", comment: "A command, as the key list and keyboard help say it"), "upArrow") { $0.listEvent() }
        addEvent("help", String(localized: "In an event's window: lists its keys", comment: "A command, as the key list and keyboard help say it"), "shift+/") { $0.eventHelp() }
        // Outlook starts an event's window with the keyboard on Delete (probed 3 Dec 2026); Return or Space there asks
        // to delete the event or its series. Waypoint takes the key and moves the keyboard off it.
        script("olev_guard", String(localized: "In an event's window, on Delete: does not press it, and moves off it", comment: "A command, as the key list and keyboard help say it"), gestures: ["kb:enter", "kb:space"], category: ev) { [weak self] _ in self?.guardDelete() }
            .isAvailable = { [weak self] in self?.onDelete() == true }
    }

    // MARK: Where the keyboard is

    private var app: AXUIElement { AXUIElementCreateApplication(pid) }
    private func focused() -> AXUIElement? { app.element(kAXFocusedUIElementAttribute) }
    private func window() -> AXUIElement? { OutlookCalendar.mainWindow(app) }

    private static let typing: Set<String> = ["AXTextField", "AXTextArea", "AXComboBox", "AXSearchField", "AXOutline", "AXGrid", "AXTable", "AXList",
                                              "AXMenu", "AXMenuItem", "AXPopover", "AXSheet", "AXPopUpButton", "AXRow", "AXCell"]

    /// The keyboard is on something that has its own keys: a field, a list, a menu (and `extra` roles).
    private func inField(extra: Set<String> = []) -> Bool {
        guard var e = focused() else { return false }
        for _ in 0..<10 {
            if Self.typing.contains(e.role) || extra.contains(e.role) { return true }
            guard let up = e.element(kAXParentAttribute) else { break }
            e = up
        }
        return false
    }

    /// The calendar's own window has the keyboard (not an event's window, which Outlook can leave open in front of it,
    /// with the grid's arrows still answering behind it), and the keyboard is not in a field, a list or a menu.
    private func inGrid() -> Bool {
        guard let w = OutlookCalendar.focusedWindow(app) ?? window(), w.string(kAXIdentifierAttribute) == OutlookCalendar.mainWindowID,
              OutlookCalendar.isCalendar(w) else { return false }
        return !inField()
    }

    // MARK: Events

    private func events(in w: AXUIElement) -> [Event] {
        var out: [Event] = []
        var visited = 0
        var panes = 0
        let start = Date()
        func walk(_ e: AXUIElement, pane: String?, paneOrder: Int, day: Date?, allDay: Bool, dayCount: Int, depth: Int) {
            visited += 1
            guard visited < 6000, depth < 26, Date().timeIntervalSince(start) < 1.5 else { return }
            let a = e.attrs([kAXRoleAttribute, kAXDescriptionAttribute])
            let role = a[kAXRoleAttribute] as? String ?? ""
            let desc = a[kAXDescriptionAttribute] as? String ?? ""
            var (pane, paneOrder, day, allDay, dayCount) = (pane, paneOrder, day, allDay, dayCount)
            if pane == nil, ["AXOutline", "AXGrid"].contains(role) { return }
            if role == "AXGroup" {
                if desc.hasPrefix("Calendar view with tabs: ") {
                    pane = String(desc.dropFirst("Calendar view with tabs: ".count)); paneOrder = panes; panes += 1; dayCount = 0
                } else if pane != nil, !desc.isEmpty {
                    if desc.hasPrefix("All day") { allDay = true; day = OutlookCalendarLogic.day(desc) }
                    else if let d = OutlookCalendarLogic.day(desc) { allDay = false; day = d; dayCount += 1 }
                }
            }
            if role == "AXButton" {
                guard let pane, !desc.isEmpty, Self.inner(e, "Show event") != nil else { return }
                let label = OutlookCalendarLogic.eventLabel(desc)
                let top = Double(TurnOverObject.frame(e)?.minY ?? 0)
                out.append(Event(found: .init(title: label.title, online: label.online, allDay: allDay, calendar: pane,
                                              day: day ?? Date(timeIntervalSince1970: Double(dayCount) * 86400), paneOrder: paneOrder, top: top), element: e))
                return
            }
            for c in e.elements(kAXChildrenAttribute) { walk(c, pane: pane, paneOrder: paneOrder, day: day, allDay: allDay, dayCount: dayCount, depth: depth + 1) }
        }
        walk(w, pane: nil, paneOrder: 0, day: nil, allDay: false, dayCount: 0, depth: 0)
        let order = OutlookCalendarLogic.order(out.map(\.found))
        let found = OutlookCalendarLogic.numbered(order.map { out[$0].found })
        return zip(found, order).map { Event(found: $0, element: out[$1].element) }
    }

    private static func actions(_ e: AXUIElement) -> [String] {
        var names: CFArray?
        guard AXUIElementCopyActionNames(e, &names) == .success else { return [] }
        return (names as? [String]) ?? []
    }

    /// The event button's child that carries "Show event" and "Open event".
    private static func inner(_ event: AXUIElement, _ action: String) -> (element: AXUIElement, name: String)? {
        for c in event.elements(kAXChildrenAttribute) {
            if let n = actions(c).first(where: { $0.contains(action) }) { return (c, n) }
        }
        return nil
    }

    /// Opens the event's pop-up, reads it, and closes it again (or leaves it open when `keepOpen`).
    private func readDetails(_ ev: Event, keepOpen: Bool = false) -> (details: Details, popover: AXUIElement)? {
        guard let show = Self.inner(ev.element, "Show event") else { return nil }
        _ = AXUIElementPerformAction(show.element, show.name as CFString)
        var popover: AXUIElement?
        Poll.pumping(every: 0.03, limit: 0.7) {
            popover = ev.element.elements(kAXChildrenAttribute).first { $0.role == "AXPopover" }
            guard let p = popover else { return false }
            return Self.field("timeField", in: p) != nil
        }
        guard let p = popover else { return nil }
        let d = Details(date: Self.field("dateField", in: p) ?? "", time: Self.field("timeField", in: p) ?? "", place: Self.field("locationField", in: p) ?? "")
        if !keepOpen { _ = AXUIElementPerformAction(p, kAXCancelAction as CFString) }
        return (d, p)
    }

    private static func field(_ id: String, in popover: AXUIElement) -> String? {
        var seen = 0
        func walk(_ e: AXUIElement, _ depth: Int) -> String? {
            seen += 1
            guard seen < 80, depth < 8 else { return nil }
            if e.string(kAXIdentifierAttribute) == id { return e.string(kAXValueAttribute) ?? e.string(kAXTitleAttribute) }
            for c in e.elements(kAXChildrenAttribute) { if let v = walk(c, depth + 1) { return v } }
            return nil
        }
        return walk(popover, 0)
    }

    private func details(of ev: Event) -> Details? {
        if let d = details[ev.found.key] { return d }
        guard let d = readDetails(ev)?.details else { return nil }
        details[ev.found.key] = d
        return d
    }

    private func sentence(_ ev: Event, position: Int, of count: Int, multiple: Bool) -> String {
        let d = ev.found.allDay ? nil : details(of: ev)
        return OutlookCalendarLogic.spoken(title: ev.found.title, time: d?.time, place: d?.place, online: ev.found.online, calendar: ev.found.calendar,
                                           allDay: ev.found.allDay, position: position, of: count, multipleCalendars: multiple)
    }

    private func moveEvent(_ step: Int) {
        guard let w = window() else { return }
        let all = events(in: w)
        guard !all.isEmpty else { Speech.speakMessage(String(localized: "no events", comment: "Spoken message")); return }
        let at = cursor.flatMap { c in all.firstIndex { $0.found.key == c } }
        let next = at.map { $0 + step } ?? (step > 0 ? 0 : all.count - 1)
        guard all.indices.contains(next) else { Tones.edge(); return }
        cursor = all[next].found.key
        Speech.cancel()
        Speech.speakMessage(sentence(all[next], position: next + 1, of: all.count, multiple: Set(all.map(\.found.calendar)).count > 1))
    }

    private func readAll() {
        guard let w = window() else { return }
        let all = events(in: w)
        guard !all.isEmpty else { Speech.speakMessage(String(localized: "no events", comment: "Spoken message")); return }
        let multiple = Set(all.map(\.found.calendar)).count > 1
        let shown = all.prefix(15)
        var lines = shown.enumerated().map { i, ev in sentence(ev, position: i + 1, of: all.count, multiple: multiple) }
        if all.count > shown.count { lines.append(String(localized: "and \(all.count - shown.count) more", comment: "Spoken message: how many events were not read")) }
        Speech.cancel()
        Speech.speakMessage("\(range() ?? ""). " + lines.joined(separator: ". "))
    }

    private func openCursor() {
        guard let w = window(), let c = cursor, let ev = events(in: w).first(where: { $0.found.key == c }),
              let open = Self.inner(ev.element, "Open event") else { Tones.edge(); return }
        let title = ev.found.title
        // Another event of the same name may be open already (Monday's "Standup", for Tuesday's): a window that was
        // there before is taken only when no new one comes (24 Dec 2026).
        let before = app.elements(kAXWindowsAttribute)
        details = [:]   // it may be changed there
        _ = AXUIElementPerformAction(open.element, open.name as CFString)
        var event: AXUIElement?
        let known = eventWindow(matching: title) != nil
        Poll.pumping(every: 0.05, limit: known ? 1.5 : 2.5) { event = self.eventWindow(matching: title, except: before); return event != nil }
        if event == nil { event = eventWindow(matching: title) }
        if event == nil {
            OutlookCalendar.pressMenu(app, ["Window", title], contains: true)
            Poll.pumping(every: 0.05, limit: 1.0) { event = self.eventWindow(matching: title); return event != nil }
        }
        guard let event else { Speech.speakMessage(String(localized: "the event did not open", comment: "Spoken message")); return }
        // Outlook opens the window without giving it the keyboard: take it, or the arrows go on moving the grid behind.
        OutlookCalendar.raise(event)
        var held = Poll.pumping(every: 0.05, limit: 0.6) { self.inEventWindow() }
        if !held {
            OutlookCalendar.pressMenu(app, ["Window", title], contains: true)
            held = Poll.pumping(every: 0.05, limit: 0.8) { self.inEventWindow() }
        }
        Poll.pumping(every: 0.1, limit: 1.0) { self.read(event).subject != "" }
        moveOffDelete(in: read(event))
        let said = summary(of: read(event))
        Speech.cancel()
        Speech.speakMessage(held ? said : said + ". " + String(localized: "the keyboard may still be on the calendar", comment: "Spoken message"))
    }

    private func join() {
        guard let w = window() else { return }
        let all = events(in: w)
        guard let c = cursor, let ev = all.first(where: { $0.found.key == c }) else { Speech.speakMessage(String(localized: "no event chosen", comment: "Spoken message")); return }
        guard ev.found.online, let (_, popover) = readDetails(ev, keepOpen: true) else { Speech.speakMessage(String(localized: "not a Teams meeting", comment: "Spoken message")); return }
        var seen = 0
        func find(_ e: AXUIElement, _ depth: Int) -> AXUIElement? {
            seen += 1
            guard seen < 80, depth < 8 else { return nil }
            if e.string(kAXIdentifierAttribute) == "joinOnlineMeeting" { return e }
            for c in e.elements(kAXChildrenAttribute) { if let f = find(c, depth + 1) { return f } }
            return nil
        }
        guard let button = find(popover, 0) else {
            _ = AXUIElementPerformAction(popover, kAXCancelAction as CFString)   // left open, it takes the grid's keys
            Speech.speakMessage(String(localized: "no Join button", comment: "Spoken message")); return
        }
        _ = AXUIElementPerformAction(button, kAXPressAction as CFString)
        Speech.speakMessage(String(localized: "joining \(ev.found.title)", comment: "Spoken message: then the meeting's name"))
    }

    // MARK: The page

    private func range() -> String? {
        guard let w = window() else { return nil }
        let r = OutlookCalendar.header("cal_grid_header_date_range", in: w)?.string(kAXValueAttribute)
        return r?.isEmpty == false ? r : nil
    }

    /// Presses a header button and waits for the dates to change, then says them.
    private func changePage(_ press: () -> Void) {
        let before = range()
        cursor = nil; details = [:]
        press()
        Poll.pumping(every: 0.03, limit: 1.2) { self.range() != before }
        sayPage()
    }

    private func sayPage() {
        guard let w = window() else { return }
        let n = events(in: w).count
        let count = n == 0 ? String(localized: "no events", comment: "Spoken message") : n == 1 ? String(localized: "1 event", comment: "A day's events") : String(localized: "\(String(n)) events", comment: "A day's events")
        Speech.cancel()
        Speech.speakMessage("\(range() ?? ""), \(count)")
    }

    private func turn(forward: Bool) {
        guard let w = window(), let b = OutlookCalendar.header(forward ? "cal_grid_header_next" : "cal_grid_header_previous", in: w) else { Tones.edge(); return }
        changePage { _ = AXUIElementPerformAction(b, kAXPressAction as CFString) }
    }

    private func today() {
        guard let w = window(), let b = OutlookCalendar.header("cal_grid_header_today", in: w) else { Tones.edge(); return }
        changePage { _ = AXUIElementPerformAction(b, kAXPressAction as CFString) }
    }

    private func setView(_ key: String) {
        guard let w = window(), let name = OutlookCalendarLogic.viewName(forKey: key), let popup = OutlookCalendar.header("cal_grid_header_view_switcher", in: w) else { return }
        if OutlookCalendarLogic.currentView(popup.string(kAXDescriptionAttribute) ?? "") == name { sayPage(); return }
        _ = AXUIElementPerformAction(popup, kAXPressAction as CFString)
        var item: AXUIElement?
        Poll.pumping(every: 0.03, limit: 0.8) {
            item = popup.elements(kAXChildrenAttribute).first { $0.role == "AXMenu" }?.elements(kAXChildrenAttribute).first { $0.string(kAXTitleAttribute) == name }
            return item != nil
        }
        guard let item else { Speech.speakMessage(String(localized: "could not change the view", comment: "Spoken message")); return }
        changePage { _ = AXUIElementPerformAction(item, kAXPressAction as CFString) }
    }

    private func newEvent() {
        guard let w = window(), let b = w.elements(kAXChildrenAttribute).first(where: { $0.role == "AXButton" && $0.string(kAXDescriptionAttribute) == "New Event" }) else { Tones.edge(); return }
        _ = AXUIElementPerformAction(b, kAXPressAction as CFString)
        details = [:]
        let opened = Poll.pumping(every: 0.05, limit: 4) { self.inEventWindow() || self.focused()?.role == "AXTextField" }
        Speech.speakMessage(opened ? String(localized: "new event, subject", comment: "Spoken message") : String(localized: "the new event did not open", comment: "Spoken message"))
    }

    // MARK: An event's window

    private func isEventWindow(_ w: AXUIElement) -> Bool {
        w.string(kAXIdentifierAttribute) != OutlookCalendar.mainWindowID
            && OutlookCalendarLogic.subject(fromWindowTitle: w.string(kAXTitleAttribute) ?? "") != nil
    }

    /// An event's window: the one with the keyboard, the main one, or any of the app's (an event's window left open
    /// in front of the calendar). With `matching`, the one for that event, when there is one.
    private func eventWindow(matching title: String? = nil, except: [AXUIElement] = []) -> AXUIElement? {
        var all = [app.element(kAXFocusedWindowAttribute), app.element(kAXMainWindowAttribute)].compactMap { $0 } + app.elements(kAXWindowsAttribute)
        all = all.filter { w in isEventWindow(w) && !except.contains { $0.isSame(w) } }
        guard let title, !title.isEmpty else { return all.first }
        let subjects = all.map { OutlookCalendarLogic.subject(fromWindowTitle: $0.string(kAXTitleAttribute) ?? "") ?? "" }
        // (An empty subject is every title's beginning.)
        let at = subjects.firstIndex(of: title) ?? subjects.firstIndex { !$0.isEmpty && ($0.hasPrefix(title) || title.hasPrefix($0)) }
        return at.map { all[$0] }
    }

    /// An event's window has the keyboard.
    private func inEventWindow() -> Bool {
        OutlookCalendar.focusedWindow(app).map { isEventWindow($0) } ?? false
    }

    /// The event's keys answer when its window has the keyboard and it is not in a field, or the invitation's text
    /// (the web browsing keys are theirs there).
    private func inEvent() -> Bool { inEventWindow() && !inField(extra: ["AXWebArea"]) }

    private struct EventInfo {
        var subject = "", when = "", place = "", response = "", organizer = ""
        var online = false
        var people: [(name: String, role: String)] = []
        var buttons: [String: AXUIElement] = [:]
    }

    /// Reads an event's window (not its text, which is a web page): the fields have identifiers (probed 3 Dec 2026).
    private func read(_ w: AXUIElement) -> EventInfo {
        var info = EventInfo()
        var recurrence = "", date = "", time = "", lastText = ""
        var afterOrganizer = false
        var visited = 0
        func walk(_ e: AXUIElement, _ depth: Int) {
            visited += 1
            guard visited < 700, depth < 18 else { return }
            let a = e.attrs([kAXRoleAttribute, kAXIdentifierAttribute, kAXValueAttribute, kAXTitleAttribute, kAXDescriptionAttribute])
            let role = a[kAXRoleAttribute] as? String ?? ""
            let id = a[kAXIdentifierAttribute] as? String ?? ""
            let text = (a[kAXValueAttribute] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? (a[kAXTitleAttribute] as? String) ?? ""
            if role == "AXWebArea" { return }
            switch id {
            case "subjectField": info.subject = text; return
            case "recurrenceField": recurrence = text; return
            case "dateField": date = text; return
            case "timeField": time = text; return
            case "locationField": info.place = text; return
            case "organizerField": afterOrganizer = true; return
            default: break
            }
            if role == "AXStaticText" { if !text.isEmpty { lastText = text }; return }
            if role == "AXButton" {
                if !id.isEmpty { info.buttons[id] = e }
                if id == "editRSVP", lastText.count <= 40 { info.response = lastText }
                if id == "joinOnlineMeeting" { info.online = true }
                let label = (a[kAXTitleAttribute] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? (a[kAXDescriptionAttribute] as? String) ?? ""
                if let p = OutlookCalendarLogic.invitee(label) {
                    info.people.append(p)
                    if afterOrganizer, info.organizer.isEmpty { info.organizer = p.name }
                }
                return
            }
            for c in e.elements(kAXChildrenAttribute) { walk(c, depth + 1) }
        }
        walk(w, 0)
        if info.subject.isEmpty { info.subject = OutlookCalendarLogic.subject(fromWindowTitle: w.string(kAXTitleAttribute) ?? "") ?? "" }
        info.when = recurrence.isEmpty ? [date, time].filter { !$0.isEmpty }.joined(separator: ", ") : recurrence
        return info
    }

    private func summary(of info: EventInfo) -> String {
        OutlookCalendarLogic.eventSummary(subject: info.subject, when: info.when, place: info.place, response: info.response,
                                          organizer: info.organizer, online: info.online, invitees: info.people.count)
    }

    /// Puts the keyboard on something that does nothing alarming when Return is pressed: the series, then a guest.
    /// Never Delete, where Outlook starts, and not the response button either (it offers Accept and Decline).
    private func moveOffDelete(in info: EventInfo) {
        let target = info.buttons["viewSeries"] ?? info.buttons["openMeetingChat"] ?? info.buttons["editRSVP"]
        guard let target else { return }
        _ = AXUIElementSetAttributeValue(target, kAXFocusedAttribute as CFString, kCFBooleanTrue)
    }

    private func onDelete() -> Bool {
        guard inEventWindow(), let f = focused(), f.role == "AXButton" else { return false }
        let label = f.string(kAXTitleAttribute) ?? f.string(kAXDescriptionAttribute) ?? ""
        return label.hasPrefix("Delete")
    }

    private func guardDelete() {
        if let w = eventWindow() { moveOffDelete(in: read(w)) }
        Speech.speakMessage(String(localized: "that is the Delete button, not pressed. R reads the event, Escape closes it", comment: "Spoken message"))
    }

    private func speakEvent() {
        guard let w = eventWindow() else { return }
        Speech.cancel()
        Speech.speakMessage(summary(of: read(w)))
    }

    private func listEvent() {
        guard let w = eventWindow() else { return }
        WindowList.open(window: w, hints: OutlookCalendar.eventHints)
    }

    private func peopleMenu() {
        guard let w = eventWindow() else { return }
        let info = read(w)
        guard !info.people.isEmpty else { Speech.speakMessage(String(localized: "no invitees", comment: "Spoken message")); return }
        let items = info.people.map { p in
            MenuItem(verbatim: "\(p.name), \(p.role)", .action { Speech.speakMessage(p.name) })
        }
        TurnOverMenu.shared.openList(verbatim: String(localized: "Invitees", comment: "A list's title"), items: items)
    }

    /// The invitation's text, from the web page in the window, up to a limit (it is mostly Teams boilerplate).
    private func readBody() {
        guard let w = eventWindow() else { return }
        var parts: [String] = []
        var visited = 0
        func walk(_ e: AXUIElement, _ depth: Int, inBody: Bool) {
            visited += 1
            guard visited < 1500, depth < 30 else { return }
            let role = e.role
            if inBody, role == "AXStaticText", let v = e.string(kAXValueAttribute), !v.isEmpty { parts.append(v); return }
            for c in e.elements(kAXChildrenAttribute) { walk(c, depth + 1, inBody: inBody || role == "AXWebArea") }
        }
        walk(w, 0, inBody: false)
        let text = parts.joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        Speech.cancel()
        guard !text.isEmpty else { Speech.speakMessage(String(localized: "no text in the invitation", comment: "Spoken message")); return }
        Speech.speakMessage(text.count > 1200 ? String(text.prefix(1200)) + ". " + String(localized: "and more", comment: "Spoken: the text goes on") : text)
    }

    private func joinFromEvent() {
        guard let w = eventWindow(), let b = read(w).buttons["joinOnlineMeeting"] else { Speech.speakMessage(String(localized: "not a Teams meeting", comment: "Spoken message")); return }
        _ = AXUIElementPerformAction(b, kAXPressAction as CFString)
        Speech.speakMessage(String(localized: "joining", comment: "Spoken message"))
    }

    /// Closes the event's window and says the calendar has the keyboard again. The reading keeps its place.
    private func closeEvent() {
        guard let w = eventWindow() else { return }
        details = [:]   // its time may have been changed
        let subject = OutlookCalendarLogic.subject(fromWindowTitle: w.string(kAXTitleAttribute) ?? "") ?? ""
        if let close = w.element(kAXCloseButtonAttribute) { _ = AXUIElementPerformAction(close, kAXPressAction as CFString) }
        else { OutlookCalendar.pressMenu(app, ["File", "Close"]) }
        func back() -> Bool { OutlookCalendar.focusedWindow(app)?.string(kAXIdentifierAttribute) == OutlookCalendar.mainWindowID }
        var ok = Poll.pumping(every: 0.05, limit: 1.5) { back() }
        if !ok {
            OutlookCalendar.pressMenu(app, ["Window", "Calendar"])
            ok = Poll.pumping(every: 0.05, limit: 1.0) { back() }
        }
        Speech.cancel()
        Speech.speakMessage(ok ? String(localized: "back to the calendar, \(subject)", comment: "Spoken message: then the event just closed")
                               : String(localized: "closed, but the calendar does not have the keyboard", comment: "Spoken message"))
    }

    private func eventHelp() {
        let keys: [(String, String)] = [
            ("R", String(localized: "reads the event again", comment: "Calendar help")),
            ("A", String(localized: "lists who is invited", comment: "Calendar help")),
            ("B", String(localized: "reads the invitation's text", comment: "Calendar help")),
            ("J", String(localized: "joins the Teams meeting", comment: "Calendar help")),
            ("Escape", String(localized: "closes the event, back to the calendar", comment: "Calendar help")),
        ]
        TurnOverMenu.shared.openList(verbatim: String(localized: "Event keys", comment: "A list's title"),
                                     items: keys.map { MenuItem(verbatim: "\($0.0), \($0.1)", .action {}) })
    }

    // MARK: Jumps, search and help

    /// A week or a month on, whatever the view: presses Next or Previous until the dates shown hold the day wanted.
    /// A bounded number of presses, and it stops if the dates stop changing.
    private func jump(weeks: Int = 0, months: Int = 0) {
        guard let w = window() else { return }
        let forward = weeks + months > 0
        guard let button = OutlookCalendar.header(forward ? "cal_grid_header_next" : "cal_grid_header_previous", in: w) else { Tones.edge(); return }
        let first = range()
        guard let span = first.flatMap({ OutlookCalendarLogic.span($0) }) else { turn(forward: forward); return }
        let target = OutlookCalendarLogic.jumpTarget(from: span, weeks: weeks, months: months)
        cursor = nil; details = [:]
        var presses = 0
        var last = first
        // Six seconds at most: a slow Outlook could otherwise hold every key for the best part of a minute (24 Dec 2026).
        let until = Date().addingTimeInterval(6)
        var stopped = true   // before the day wanted
        while presses < 45, Date() < until {
            _ = AXUIElementPerformAction(button, kAXPressAction as CFString)
            presses += 1
            let before = last
            Poll.pumping(every: 0.03, limit: 1.2) { self.range() != before }
            last = range()
            if last == before { break }
            guard let now = last.flatMap({ OutlookCalendarLogic.span($0) }) else { break }
            if now.contains(target) || (forward ? now.start > target : now.end < target) { stopped = false; break }
        }
        sayPage()
        if stopped { Speech.speakMessage(String(localized: "stopped before the day you asked for", comment: "Spoken message: Outlook's calendar was too slow to go the whole way")) }
    }

    private func search() {
        if OutlookCalendar.pressMenu(app, ["Edit", "Find", "Outlook Items Search"], contains: true) { Speech.speakMessage(String(localized: "search", comment: "Spoken message")) }
        else { Speech.speakMessage(String(localized: "could not find Outlook's search", comment: "Spoken message")) }
    }

    private func gridHelp() {
        let keys: [(String, String)] = [
            ("Left and Right", String(localized: "the previous or next day, week or month", comment: "Calendar help")),
            ("Up and Down", String(localized: "the previous or next event, with its time", comment: "Calendar help")),
            ("Return", String(localized: "opens the event and moves into its window", comment: "Calendar help")),
            ("Shift Left and Right", String(localized: "a week back or forward", comment: "Calendar help")),
            ("Option Left and Right", String(localized: "a month back or forward", comment: "Calendar help")),
            ("T", String(localized: "today", comment: "Calendar help")),
            ("D, W, K, M", String(localized: "day, week, work week or month view", comment: "Calendar help")),
            ("R", String(localized: "reads every event showing", comment: "Calendar help")),
            ("C", String(localized: "your calendars: shows or hides one", comment: "Calendar help")),
            ("N", String(localized: "a new event", comment: "Calendar help")),
            ("J", String(localized: "joins the event's Teams meeting", comment: "Calendar help")),
            ("Slash", String(localized: "Outlook's search box", comment: "Calendar help")),
        ]
        TurnOverMenu.shared.openList(verbatim: String(localized: "Calendar keys", comment: "A list's title"),
                                     items: keys.map { MenuItem(verbatim: "\($0.0), \($0.1)", .action {}) })
    }

    // MARK: Calendars

    private func calendarsMenu() {
        guard let w = window() else { return }
        var rows: [(row: OutlookCalendarLogic.CalendarRow, box: AXUIElement)] = []
        var visited = 0
        func walk(_ e: AXUIElement, _ depth: Int) {
            visited += 1
            guard visited < 800, depth < 12 else { return }
            if e.role == "AXCheckBox", let row = OutlookCalendarLogic.calendarRow(e.string(kAXDescriptionAttribute) ?? "") { rows.append((row, e)); return }
            for c in e.elements(kAXChildrenAttribute) { walk(c, depth + 1) }
        }
        func outline(_ e: AXUIElement, _ depth: Int) -> AXUIElement? {
            guard depth < 12 else { return nil }
            if e.role == "AXOutline", e.string(kAXDescriptionAttribute) == "Navigation pane" { return e }
            for c in e.elements(kAXChildrenAttribute) where !["AXGrid", "AXButton"].contains(c.role) { if let o = outline(c, depth + 1) { return o } }
            return nil
        }
        guard let o = outline(w, 0) else { Speech.speakMessage(String(localized: "no calendar list", comment: "Spoken message")); return }
        walk(o, 0)
        let items = rows.map { r -> MenuItem in
            let state = r.row.shown ? String(localized: "shown", comment: "A calendar is showing") : String(localized: "hidden", comment: "A calendar is not showing")
            return MenuItem(verbatim: "\(r.row.name), \(state)", .action { [box = r.box, name = r.row.name, shown = r.row.shown] in
                _ = AXUIElementPerformAction(box, kAXPressAction as CFString)
                Speech.speakMessage(shown ? String(localized: "\(name) hidden", comment: "Spoken message: a calendar was hidden") : String(localized: "\(name) shown", comment: "Spoken message: a calendar was shown"))
            }, hint: String(localized: "Return shows or hides it", comment: "A menu hint"))
        }
        TurnOverMenu.shared.openList(verbatim: String(localized: "Calendars", comment: "A list's title"), items: items)
    }
}
