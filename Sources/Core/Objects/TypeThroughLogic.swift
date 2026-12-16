// SPDX-License-Identifier: GPL-3.0-or-later
// Type and read (Waypoint, not in upstream TurnOver; 16 Dec 2026, the owner): the review layer latched the other way
// round. The keyboard stays in a text field and the typing keys type into it; the arrows, Home, End and the page keys
// are the second reader's, and Left Option with a letter is the document's quick key (heading, link, list), so a chat
// can be read and answered without changing mode. These are the pure decisions; TypeThrough.swift does the rest.
import Foundation

nonisolated extension ReviewLayerLogic {

    /// What a key means while type and read is on, nil when the key is the field's own (it goes on as typed).
    ///
    /// - Typing keys, Space, Return, Backspace, Tab, Escape and every key with Shift, Control or Command are the
    ///   field's: Shift with an arrow selects, Left Option with an arrow moves by word and Left Command with an arrow
    ///   goes to the line's edge, as in any field.
    /// - A bare arrow, Home, End, Page Up and Page Down read (an arrow's own Quick Nav state decides what it steps by).
    /// - Right Option with an arrow reads by word; Right Command with an arrow moves the caret one step in the field.
    /// - Left Option with a letter or digit is the document's quick key, with a Shift added in reverse; Left Option with
    ///   Return presses what the reader is on, and with Tab goes to the next control.
    public static func decideTypeThrough(flags: UInt, keyName: String, turnOverKey: Bool) -> Decision? {
        guard !turnOverKey else { return nil }
        let held = flags & Device.all
        let shifts = Device.leftShift | Device.rightShift
        if arrows.contains(keyName) {
            switch held {
            case 0: return .review("kb:" + keyName)
            case Device.rightOption: return .review("kb:option+" + keyName)
            case Device.rightCommand: return .select("kb:" + keyName)
            default: return nil
            }
        }
        if positionKeys.contains(keyName) { return held == 0 ? .review("kb:" + keyName) : nil }
        guard held & Device.leftOption != 0, held & ~(Device.leftOption | shifts) == 0 else { return nil }
        let shift = held & shifts != 0
        if keyName == "enter" || keyName == "numpadEnter" { return shift ? nil : .activate }
        if keyName == "tab" { return .review(shift ? "kb:shift+tab" : "kb:tab") }
        if keyName.count == 1, let c = keyName.first, (c.isLetter && c.isASCII) || c.isNumber || c == "," {
            return .review("kb:" + (shift ? "shift+" : "") + keyName)
        }
        return nil
    }
}

/// Which text fields have type and read on, remembered (the table is kept by TypeThrough).
nonisolated public enum TypeThroughLogic {
    public typealias Place = LetterJumpPlaces.Place
    /// Fields come and go; the oldest choices are dropped past this many.
    public static let limit = 300

    /// A text field's place: the app and what names the field (its identifier, placeholder, description or title) and
    /// its role, so the message box of a chat is one place and a rename field in the same app is another. A field with
    /// no name is the app's unnamed fields of that role.
    public static func key(bundle: String, label: String?, role: String) -> String {
        let name = (label ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return "field|\(bundle)|\(String(name.prefix(80)))|\(role)"
    }

    /// What holds for a field: the remembered choice, else the app recipe's default, else off.
    public static func wanted(_ key: String, in table: [String: Place], recipe: Bool?) -> Bool {
        table[key]?.on ?? recipe ?? false
    }

    /// The table with one choice written.
    public static func remembering(_ on: Bool, key: String, in table: [String: Place], now: Date) -> [String: Place] {
        var t = table
        t[key] = Place(on: on, at: now)
        if t.count > limit {
            for k in t.sorted(by: { $0.value.at < $1.value.at }).prefix(t.count - limit).map(\.key) { t[k] = nil }
        }
        return t
    }
}
