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
        /// 0 for the first event with its title on its day, 1 for the next one with the same (see `numbered`).
        public var occurrence = 0
        public init(title: String, online: Bool, allDay: Bool, calendar: String, day: Date?, paneOrder: Int, top: Double) {
            self.title = title; self.online = online; self.allDay = allDay; self.calendar = calendar; self.day = day; self.paneOrder = paneOrder; self.top = top
        }
        public var key: String { "\(title)|\(calendar)|\(day.map { String(Int($0.timeIntervalSince1970)) } ?? "")|\(allDay ? "all" : "timed")" + (occurrence > 0 ? "|\(occurrence)" : "") }
    }

    /// Reading order: by day, the all-day events first, then down the grid (the calendars share one time scale), then
    /// by calendar, left to right.
    public static func ordered(_ events: [Found]) -> [Found] { order(events).map { events[$0] } }

    /// Events in reading order, with those that look the same (two "Standup" on one day) numbered. Without the number they
    /// were one event to the arrows: Down stayed on the first, and the second was said with the first one's time.
    public static func numbered(_ events: [Found]) -> [Found] {
        var seen: [String: Int] = [:]
        return events.map { e in
            var e = e
            e.occurrence = 0
            let n = seen[e.key, default: 0]
            seen[e.key] = n + 1
            e.occurrence = n
            return e
        }
    }

    /// The places of the events in reading order.
    public static func order(_ events: [Found]) -> [Int] {
        events.enumerated().sorted { a, b in
            let (x, y) = (a.element, b.element)
            if let dx = x.day, let dy = y.day, dx != dy { return dx < dy }
            if x.allDay != y.allDay { return x.allDay }
            if abs(x.top - y.top) > 2 { return x.top < y.top }
            if x.paneOrder != y.paneOrder { return x.paneOrder < y.paneOrder }
            return a.offset < b.offset
        }.map(\.offset)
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

    // MARK: Jumping by week and month

    /// The dates the header says it shows, as UTC day numbers (the end is the last day shown).
    public struct Span: Equatable {
        public var start: Date; public var end: Date
        public init(start: Date, end: Date) { self.start = start; self.end = end }
        public func contains(_ d: Date) -> Bool { d >= start && d <= end }
    }

    private static var utc: Calendar {
        var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!; return c
    }

    private static func parse(_ text: String, _ formats: [String]) -> Date? {
        for format in formats {
            let f = DateFormatter()
            f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = TimeZone(identifier: "UTC"); f.dateFormat = format
            if let d = f.date(from: text) { return d }
        }
        return nil
    }

    /// The header's range text: Day "Friday, November 27, 2026", Week "Nov 22 - 28, 2026" (Day, Week and Work Week seen
    /// 27 Nov 2026); the Month, month-crossing and year-crossing forms are what Outlook is expected to say, and are tried
    /// on the first use.
    public static func span(_ text: String) -> Span? {
        let t = text.replacingOccurrences(of: "–", with: "-").replacingOccurrences(of: "—", with: "-")
            .trimmingCharacters(in: .whitespaces)
        if let d = day(t) { return Span(start: d, end: d) }
        if let m = parse(t, ["MMMM yyyy", "MMM yyyy"]), let next = utc.date(byAdding: .month, value: 1, to: m), let last = utc.date(byAdding: .day, value: -1, to: next) {
            return Span(start: m, end: last)
        }
        let parts = t.components(separatedBy: " - ").map { $0.trimmingCharacters(in: .whitespaces) }
        guard parts.count == 2, let year = parts[1].split(separator: ",").last.flatMap({ Int($0.trimmingCharacters(in: .whitespaces)) }) else { return nil }
        let (left, right) = (parts[0], parts[1])
        // "22 - 28, 2026" cannot be told from "Nov 22 - 28": the left holds the month, the right only a day.
        if let day = Int(right.split(separator: ",").first.map(String.init) ?? ""), right.contains(",") {
            let l = left.contains(",") ? left : "\(left), \(year)"
            guard let start = parse(l, ["MMM d, yyyy", "MMMM d, yyyy"]) else { return nil }
            let c = utc.dateComponents([.year, .month], from: start)
            guard let end = utc.date(from: DateComponents(year: c.year, month: c.month, day: day)) else { return nil }
            return Span(start: start, end: end)
        }
        guard let end = parse(right, ["MMM d, yyyy", "MMMM d, yyyy"]) else { return nil }
        let start = parse(left.contains(",") ? left : "\(left), \(year)", ["MMM d, yyyy", "MMMM d, yyyy"]).map { s in
            s > end ? (utc.date(byAdding: .year, value: -1, to: s) ?? s) : s
        }
        return start.map { Span(start: $0, end: end) }
    }

    /// The day to reach for a jump of `weeks` or `months` from what the header shows now.
    public static func jumpTarget(from span: Span, weeks: Int = 0, months: Int = 0) -> Date {
        var d = span.start
        if weeks != 0 { d = utc.date(byAdding: .day, value: 7 * weeks, to: d) ?? d }
        if months != 0 { d = utc.date(byAdding: .month, value: months, to: d) ?? d }
        return d
    }

    // MARK: An event's own window

    /// An event window is titled "Subject • Calendar • account": the subject is what comes first.
    public static func subject(fromWindowTitle title: String) -> String? {
        guard let r = title.range(of: " • Calendar") else { return nil }
        let s = String(title[..<r.lowerBound]).trimmingCharacters(in: .whitespaces)
        return s.isEmpty ? nil : s
    }

    /// An invitee's button says "Name, Required" (or Optional, or Resource).
    public static func invitee(_ label: String) -> (name: String, role: String)? {
        for role in ["Required", "Optional", "Resource"] where label.hasSuffix(", \(role)") {
            let name = String(label.dropLast(role.count + 2)).trimmingCharacters(in: .whitespaces)
            return name.isEmpty ? nil : (name, role)
        }
        return nil
    }

    /// What is said on arriving in an event's window.
    public static func eventSummary(subject: String, when: String, place: String, response: String, organizer: String, online: Bool, invitees: Int) -> String {
        var parts = [subject]
        if !when.isEmpty { parts.append(when) }
        if !place.isEmpty, place != subject { parts.append(place) }
        if online { parts.append(String(localized: "Teams meeting", comment: "An event with an online meeting")) }
        if !response.isEmpty { parts.append(response) }
        if !organizer.isEmpty { parts.append(String(localized: "organizer \(organizer)", comment: "Spoken: who runs the meeting")) }
        if invitees > 0 { parts.append(invitees == 1 ? String(localized: "1 invitee", comment: "A meeting's guests") : String(localized: "\(String(invitees)) invitees", comment: "A meeting's guests")) }
        return parts.joined(separator: ". ")
    }
}
