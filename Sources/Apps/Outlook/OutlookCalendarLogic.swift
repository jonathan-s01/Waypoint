// SPDX-License-Identifier: GPL-3.0-or-later
// Waypoint's Outlook calendar (27 Nov 2026): the parts that need no running app, so they can be tested. What Outlook
// gives accessibility is in OutlookAppModule.swift (new Outlook 16.115.2, probed 27 Nov 2026).
import Foundation

nonisolated public enum OutlookCalendarLogic {
    /// One row of Outlook's calendar list: "Birthdays; Hidden" is the calendar Birthdays, not shown.
    public struct CalendarRow: Equatable {
        public var name: String; public var shown: Bool
        public init(name: String, shown: Bool) { self.name = name; self.shown = shown }
    }

    public static func calendarRow(_ description: String) -> CalendarRow? {
        guard let semi = description.lastIndex(of: ";") else { return nil }
        let state = description[description.index(after: semi)...].trimmingCharacters(in: .whitespaces)
        let name = description[..<semi].trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty, state == "Shown" || state == "Hidden" else { return nil }
        return CalendarRow(name: name, shown: state == "Shown")
    }

    /// An event's button says "Title, Microsoft Teams Meeting" for an online meeting and just the title otherwise.
    public static func eventLabel(_ description: String) -> (title: String, online: Bool) {
        let suffix = ", Microsoft Teams Meeting"
        if description.hasSuffix(suffix) { return (String(description.dropLast(suffix.count)), true) }
        return (description, false)
    }

    /// The view the switcher shows: "Calendar View, currently selected item Day".
    public static func currentView(_ description: String) -> String? {
        guard let r = description.range(of: "currently selected item ") else { return nil }
        let v = description[r.upperBound...].trimmingCharacters(in: .whitespaces)
        return v.isEmpty ? nil : v
    }

    /// The menu entry for a view key: Outlook's own names.
    public static func viewName(forKey key: String) -> String? {
        ["d": "Day", "w": "Week", "m": "Month", "k": "Work Week"][key.lowercased()]
    }

    /// A day's label in the grid ("Fri, Nov 27, 2026") or on the all-day row ("All day and multi-day events for Friday,
    /// November 27, 2026"), as a day number, so the same day in two calendars sorts together.
    public static func day(_ label: String) -> Date? {
        let all = "All day and multi-day events for "
        let text = label.hasPrefix(all) ? String(label.dropFirst(all.count)) : label
        for format in ["EEE, MMM d, yyyy", "EEEE, MMMM d, yyyy"] {
            let f = DateFormatter()
            f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = TimeZone(identifier: "UTC"); f.dateFormat = format
            if let d = f.date(from: text) { return d }
        }
        return nil
    }

    public struct Found: Equatable {
        public var title: String
        public var online: Bool
        public var allDay: Bool
        public var calendar: String
        public var day: Date?
        public var paneOrder: Int
        public var top: Double
        public init(title: String, online: Bool, allDay: Bool, calendar: String, day: Date?, paneOrder: Int, top: Double) {
            self.title = title; self.online = online; self.allDay = allDay; self.calendar = calendar; self.day = day; self.paneOrder = paneOrder; self.top = top
        }
        public var key: String { "\(title)|\(calendar)|\(day.map { String(Int($0.timeIntervalSince1970)) } ?? "")|\(allDay ? "all" : "timed")" }
    }

    /// Reading order: by day, the all-day events first, then down the grid (the calendars share one time scale), then
    /// by calendar, left to right.
    public static func ordered(_ events: [Found]) -> [Found] {
        events.enumerated().sorted { a, b in
            let (x, y) = (a.element, b.element)
            if let dx = x.day, let dy = y.day, dx != dy { return dx < dy }
            if x.allDay != y.allDay { return x.allDay }
            if abs(x.top - y.top) > 2 { return x.top < y.top }
            if x.paneOrder != y.paneOrder { return x.paneOrder < y.paneOrder }
            return a.offset < b.offset
        }.map(\.element)
    }

    /// What is said on arriving at an event.
    public static func spoken(title: String, time: String?, place: String?, online: Bool, calendar: String, allDay: Bool,
                       position: Int, of count: Int, multipleCalendars: Bool) -> String {
        var parts: [String] = []
        if let t = time, !t.isEmpty { parts.append(t) } else if allDay { parts.append(String(localized: "all day", comment: "An event that lasts the day")) }
        parts.append(title)
        if online { parts.append(String(localized: "Teams meeting", comment: "An event with an online meeting")) }
        else if let p = place, !p.isEmpty, p != title { parts.append(p) }
        if multipleCalendars, !calendar.isEmpty { parts.append(calendar) }
        parts.append(Phrases.position(position, of: count))
        return parts.joined(separator: ", ")
    }
}
