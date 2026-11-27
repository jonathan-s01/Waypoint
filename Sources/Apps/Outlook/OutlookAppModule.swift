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
    }

    static func open() {
        let front = NSWorkspace.shared.frontmostApplication
        if let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first, !app.isTerminated {
            if front?.processIdentifier != app.processIdentifier {
                ApplicationChooser.switchTo(.init(pid: app.processIdentifier, name: "Outlook", windows: []), window: nil, previous: front)
            }
            show(pid: app.processIdentifier, tries: 0)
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
                show(pid: app.processIdentifier, tries: 0)
            }
        }
    }

    /// Waits (a launch takes a while) for a window, then presses the Calendar button on Outlook's side bar.
    private static func show(pid: pid_t, tries: Int) {
        let app = AXUIElementCreateApplication(pid)
        guard let window = mainWindow(app) else {
            if tries < 40 { DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { show(pid: pid, tries: tries + 1) } }
            else { Speech.speakMessage(String(localized: "Outlook has no window", comment: "Spoken message")) }
            return
        }
        if isCalendar(window) { arrived(window); return }
        guard let button = navigationButton("Calendar", in: window) else {
            if tries < 40 { DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { show(pid: pid, tries: tries + 1) } }
            else { Speech.speakMessage(String(localized: "could not find Outlook's Calendar button", comment: "Spoken message")) }
            return
        }
        _ = AXUIElementPerformAction(button, kAXPressAction as CFString)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { show(pid: pid, tries: tries + 8) }
    }

    private static func arrived(_ window: AXUIElement) {
        let range = header("cal_grid_header_date_range", in: window)?.string(kAXValueAttribute) ?? ""
        Speech.cancel()
        Speech.speakMessage(range.isEmpty ? String(localized: "Outlook calendar", comment: "Spoken message") : String(localized: "Outlook calendar, \(range)", comment: "Spoken message: then the dates showing"))
    }

    static func mainWindow(_ app: AXUIElement) -> AXUIElement? {
        if let w = app.element(kAXFocusedWindowAttribute), w.string(kAXIdentifierAttribute) == "OutlookWindow" { return w }
        return app.elements(kAXWindowsAttribute).first { $0.string(kAXIdentifierAttribute) == "OutlookWindow" }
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
        script("ol_open", String(localized: "Opens the event", comment: "A command, as the key list and keyboard help say it"), gestures: ["kb:enter"], category: cat) { [weak self] _ in self?.openCursor() }
            .isAvailable = { [weak self] in
                guard let self, self.cursor != nil, self.inGrid(), let f = self.focused() else { return false }
                return ["AXGroup", "AXWindow", "AXScrollArea"].contains(f.role)
            }
    }

    // MARK: Where the keyboard is

    private var app: AXUIElement { AXUIElementCreateApplication(pid) }
    private func focused() -> AXUIElement? { app.element(kAXFocusedUIElementAttribute) }
    private func window() -> AXUIElement? { OutlookCalendar.mainWindow(app) }

    private static let typing: Set<String> = ["AXTextField", "AXTextArea", "AXComboBox", "AXSearchField", "AXOutline", "AXGrid", "AXTable", "AXList",
                                              "AXMenu", "AXMenuItem", "AXPopover", "AXSheet", "AXPopUpButton", "AXRow", "AXCell"]

    /// The calendar is showing and the keyboard is not in a field, a list or a menu (the arrows and letters are theirs).
    private func inGrid() -> Bool {
        guard let w = window(), OutlookCalendar.isCalendar(w) else { return false }
        guard var e = focused() else { return true }
        for _ in 0..<10 {
            if Self.typing.contains(e.role) { return false }
            guard let up = e.element(kAXParentAttribute) else { break }
            e = up
        }
        return true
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
        let order = OutlookCalendarLogic.ordered(out.map(\.found))
        return order.compactMap { f in out.first { $0.found == f } }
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
        _ = AXUIElementPerformAction(open.element, open.name as CFString)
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
        guard let button = find(popover, 0) else { Speech.speakMessage(String(localized: "no Join button", comment: "Spoken message")); return }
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
        Speech.speakMessage(String(localized: "new event", comment: "Spoken message"))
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
