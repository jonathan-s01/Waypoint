// SPDX-License-Identifier: GPL-3.0-or-later
// Waypoint's window list (4 Dec 2026): the parts of turning any window into a list that need no running app, so they
// can be tested. The walk of the window and the list itself are in WindowList.swift.
import Foundation

nonisolated public enum WindowListLogic {
    /// What a sibling is, for grouping: a short line of text that could head the controls after it, a control, or
    /// anything else (long text, a document).
    public enum Shape: Equatable { case header, control, other }

    public enum Plan: Equatable {
        case single(Int)
        /// A short text and the one control after it: the text is the control's prefix ("Organizer: Alan").
        case prefixed(Int)
        /// A header and the run of controls after it, or a long run of controls with no header.
        case group(header: Int?, range: Range<Int>)
    }

    /// Whether a field's new text may be typed into the list itself, which says each character. Never a password: it
    /// would be spoken aloud, so the field gets the keyboard instead (24 Dec 2026).
    public static func takesSpokenTyping(subrole: String?) -> Bool { subrole != "AXSecureTextField" }

    /// A header with this many controls after it makes a group; fewer stay in the list as they are.
    public static let groupAt = 3
    /// A run of controls this long with no header makes a group anyway: a big meeting's guests are not twenty items.
    public static let longRun = 12

    public static func plan(_ shapes: [Shape]) -> [Plan] {
        var out: [Plan] = []
        var i = 0
        while i < shapes.count {
            switch shapes[i] {
            case .header:
                var end = i + 1
                while end < shapes.count, shapes[end] == .control { end += 1 }
                let run = end - (i + 1)
                if run >= groupAt { out.append(.group(header: i, range: (i + 1)..<end)); i = end }
                else if run == 1 { out.append(.prefixed(i)); i = end }
                else { out.append(.single(i)); i += 1 }
            case .control:
                var end = i + 1
                while end < shapes.count, shapes[end] == .control { end += 1 }
                if end - i >= longRun { out.append(.group(header: nil, range: i..<end)); i = end }
                else { out.append(.single(i)); i += 1 }
            case .other:
                out.append(.single(i)); i += 1
            }
        }
        return out
    }

    /// "subjectField" is "subject", "openMeetingChat" is "open meeting chat", "cal_grid_header_next" is "cal grid header next".
    public static func humanise(_ id: String) -> String {
        var words: [String] = []
        var word = ""
        for ch in id {
            if ch == "_" || ch == "-" || ch == " " || ch == ":" { if !word.isEmpty { words.append(word); word = "" }; continue }
            if ch.isUppercase, let last = word.last, last.isLowercase || last.isNumber { words.append(word); word = "" }
            word.append(ch)
        }
        if !word.isEmpty { words.append(word) }
        var lower = words.map { $0.lowercased() }
        if lower.count > 1, ["field", "button", "label"].contains(lower.last!) { lower.removeLast() }
        return lower.joined(separator: " ")
    }

    /// The name a control is spoken by: its title, else its description, else its help, else its identifier made into
    /// words. Empty when it has none, and a name that is only an automatic identifier ("_NS:89") is none.
    public static func label(title: String?, description: String?, help: String?, id: String?) -> String {
        for s in [title, description, help] {
            if let t = s?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty { return t }
        }
        guard let id, !id.isEmpty, !id.hasPrefix("_NS:") else { return "" }
        return humanise(id)
    }

    /// Words that make a press ask first: it is a spoken question with Yes and Cancel, never one key from done.
    public static func isDestructive(_ label: String) -> Bool {
        let l = label.lowercased()
        return ["delete", "remove", "discard", "erase", "decline", "cancel meeting", "cancel event"].contains { l.hasPrefix($0) }
    }

    /// A line of text short enough to head a group or prefix a control.
    public static func isHeaderText(_ text: String) -> Bool {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return !t.isEmpty && t.count <= 40 && !t.contains("\n")
    }

    // MARK: Typed dates and times

    /// A picker's value as it is said: "Thursday, December 3, 2026", "12:30 PM", or both.
    public static func describe(_ date: Date, date hasDate: Bool, time hasTime: Bool) -> String {
        let f = DateFormatter()
        f.dateStyle = hasDate ? .full : .none
        f.timeStyle = hasTime ? .short : .none
        return f.string(from: date)
    }

    private static let months = ["jan": 1, "feb": 2, "mar": 3, "apr": 4, "may": 5, "jun": 6, "jul": 7, "aug": 8, "sep": 9, "sept": 9, "oct": 10, "nov": 11, "dec": 12]

    private static func words(_ text: String) -> [String] {
        text.lowercased().split(whereSeparator: { " /,.-:".contains($0) }).map(String.init)
    }

    /// A day typed as day, month and year ("5 12 2026"), or less: a day alone is in this month, a day and a month in
    /// this year; a month may be a name ("5 dec", "dec 5 2027"); "today" and "tomorrow". A two-digit year is this century.
    /// Nil when it is not a day on the calendar (31 2 is not).
    public static func parseDay(_ text: String, now: Date, calendar: Calendar) -> DateComponents? {
        let now = calendar.dateComponents([.year, .month, .day], from: now)
        var parts = words(text)
        if parts == ["today"] { return now }
        if parts == ["tomorrow"] {
            guard let d = calendar.date(from: now), let t = calendar.date(byAdding: .day, value: 1, to: d) else { return nil }
            return calendar.dateComponents([.year, .month, .day], from: t)
        }
        parts = parts.map { w in
            var w = w
            for suffix in ["st", "nd", "rd", "th"] where w.count > 2 && w.hasSuffix(suffix) && w.dropLast(2).allSatisfy(\.isNumber) { w = String(w.dropLast(2)) }
            return w
        }
        var month: Int?
        var numbers: [Int] = []
        for w in parts {
            if let n = Int(w) { numbers.append(n) }
            else if let m = months[String(w.prefix(w.hasPrefix("sept") ? 4 : 3))], w.count >= 3 { guard month == nil else { return nil }; month = m }
            else { return nil }
        }
        var day: Int?, year: Int?
        if let month {
            var rest = numbers
            if let i = rest.firstIndex(where: { $0 > 31 }) { year = rest.remove(at: i) }
            if year == nil, rest.count == 2 { year = rest.removeLast() }
            guard rest.count == 1 else { return nil }
            day = rest[0]
            return valid(year: year.map { $0 < 100 ? 2000 + $0 : $0 } ?? now.year!, month: month, day: day!, calendar)
        }
        switch numbers.count {
        case 1: return valid(year: now.year!, month: now.month!, day: numbers[0], calendar)
        case 2: return valid(year: now.year!, month: numbers[1], day: numbers[0], calendar)
        case 3: return valid(year: numbers[2] < 100 ? 2000 + numbers[2] : numbers[2], month: numbers[1], day: numbers[0], calendar)
        default: return nil
        }
    }

    private static func valid(year: Int, month: Int, day: Int, _ calendar: Calendar) -> DateComponents? {
        let c = DateComponents(year: year, month: month, day: day)
        guard let d = calendar.date(from: c) else { return nil }
        let back = calendar.dateComponents([.year, .month, .day], from: d)
        return back.year == year && back.month == month && back.day == day ? c : nil
    }

    /// A time of day as typed: "2:30 pm", "230p", "1430", "14 30", "9", "noon". Without am or pm, 8 to 11 is the
    /// morning, 12 noon and 1 to 7 the afternoon (a meeting at 3 is not at night); 13 to 23 and 0 are as said.
    public static func parseClock(_ text: String) -> (hour: Int, minute: Int)? {
        var t = text.lowercased().trimmingCharacters(in: .whitespaces)
        if t == "noon" { return (12, 0) }
        if t == "midnight" { return (0, 0) }
        var meridiem: Bool?
        for (suffix, pm) in [("am", false), ("a.m.", false), ("pm", true), ("p.m.", true), ("a", false), ("p", true)] where t.hasSuffix(suffix) {
            t = String(t.dropLast(suffix.count)).trimmingCharacters(in: .whitespaces); meridiem = pm; break
        }
        let parts = t.split(whereSeparator: { " :.".contains($0) }).map(String.init)
        guard !parts.isEmpty, parts.count <= 2, parts.allSatisfy({ !$0.isEmpty && $0.allSatisfy(\.isNumber) }) else { return nil }
        var h: Int, m = 0
        if parts.count == 2 { guard let a = Int(parts[0]), let b = Int(parts[1]) else { return nil }; h = a; m = b }
        else if parts[0].count >= 3 { guard let n = Int(parts[0]), parts[0].count <= 4 else { return nil }; h = n / 100; m = n % 100 }
        else { guard let a = Int(parts[0]) else { return nil }; h = a }
        guard (0...23).contains(h), (0...59).contains(m) else { return nil }
        if let pm = meridiem {
            guard (1...12).contains(h) else { return nil }
            if pm, h < 12 { h += 12 } else if !pm, h == 12 { h = 0 }
        } else if (1...7).contains(h) { h += 12 }
        return (h, m)
    }
}
