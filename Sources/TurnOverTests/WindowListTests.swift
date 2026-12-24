// SPDX-License-Identifier: GPL-3.0-or-later
// Waypoint's window list: the grouping and naming of a window's controls, and the typed dates and times. All pure;
// the list itself needs a running app and is tried by ear (Sources/Core/Objects/WindowList.swift).
import Foundation
import TurnOverCore

func windowListTests() {
    typealias L = WindowListLogic
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "America/Edmonton")!
    let now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 3, hour: 10))!
    func day(_ text: String) -> [Int]? {
        L.parseDay(text, now: now, calendar: calendar).map { [$0.year!, $0.month!, $0.day!] }
    }
    func clock(_ text: String) -> [Int]? { L.parseClock(text).map { [$0.hour, $0.minute] } }

    test("window list: a heading over three or more controls is a group, over one is its prefix") {
        expect(L.plan([.header, .control, .control, .control, .other]), [.group(header: 0, range: 1..<4), .single(4)])
        expect(L.plan([.header, .control, .other]), [.prefixed(0), .single(2)])
        expect(L.plan([.header, .control, .control]), [.single(0), .single(1), .single(2)])
        expect(L.plan([.control, .control]), [.single(0), .single(1)])
        expect(L.plan(Array(repeating: .control, count: 12)), [.group(header: nil, range: 0..<12)])
    }
    test("window list: a password is not typed into a list that says each character") {
        check(!L.takesSpokenTyping(subrole: "AXSecureTextField"), "a password field gets the keyboard itself")
        check(L.takesSpokenTyping(subrole: nil) && L.takesSpokenTyping(subrole: "AXSearchField"), "other fields are typed into as before")
    }
    test("window list: a control with no name is called by its identifier") {
        expect(L.humanise("subjectField"), "subject")
        expect(L.humanise("openMeetingChat"), "open meeting chat")
        expect(L.label(title: nil, description: "Save", help: "Saves", id: "x"), "Save")
        expect(L.label(title: "", description: nil, help: nil, id: "_NS:89"), "")
        expect(L.label(title: nil, description: nil, help: nil, id: "locationField"), "location")
    }
    test("window list: buttons that remove something ask first") {
        check(L.isDestructive("Delete"), "delete")
        check(L.isDestructive("Discard"), "discard")
        check(L.isDestructive("Cancel meeting"), "cancel meeting")
        check(!L.isDestructive("Save"), "save")
        check(!L.isDestructive("Cancel"), "cancel is the way out, not a removal")
    }
    test("window list: a date as it is typed") {
        expect(day("5 12 2026"), [2026, 12, 5])
        expect(day("5/12/26"), [2026, 12, 5])
        expect(day("5"), [2026, 12, 5], "a day alone is this month")
        expect(day("25 1"), [2026, 1, 25], "a day and month are this year")
        expect(day("5 dec"), [2026, 12, 5])
        expect(day("dec 5 2027"), [2027, 12, 5])
        expect(day("15th March 2027"), [2027, 3, 15])
        expect(day("today"), [2026, 12, 3])
        expect(day("tomorrow"), [2026, 12, 4])
        check(day("31 2") == nil, "31 February is not a day")
        check(day("banana") == nil, "words that are not a date")
        check(day("5 13") == nil, "month 13")
    }
    test("window list: a time as it is typed") {
        expect(clock("2:30 pm"), [14, 30])
        expect(clock("230p"), [14, 30])
        expect(clock("1430"), [14, 30])
        expect(clock("9"), [9, 0])
        expect(clock("3"), [15, 0], "a meeting at 3 is not at night")
        expect(clock("12 am"), [0, 0])
        expect(clock("12:15 pm"), [12, 15])
        expect(clock("noon"), [12, 0])
        check(clock("25:00") == nil, "hour 25")
        check(clock("13 pm") == nil, "13 pm")
        check(clock("soon") == nil, "not a time")
    }
    test("hub: a letter jumps only when one place has it") {
        let keys = ["b", "n", "o", "w", "m", "m", ""]
        expect(HubLogic.jump("o", keys: keys), HubLogic.Jump.one(2))
        expect(HubLogic.jump("m", keys: keys), HubLogic.Jump.several(2))
        expect(HubLogic.jump("z", keys: keys), HubLogic.Jump.none)
        expect(HubLogic.letter(of: "  Mail"), "m")
        expect(HubLogic.letter(of: "7-Zip"), "", "a name that does not start with a letter has none")
    }
}

func appKeysTests() {
    test("App keys: a command's keys are its own, minus those taken away, plus those given") {
        expect(AppKeysLogic.keys(own: ["kb:t", "kb:d"], removed: ["kb:d"], added: ["kb:y", "kb:t"]), ["kb:t", "kb:y"])
    }
    test("App keys: a plain key needs a command that answers only where it applies") {
        check(AppKeysLogic.mayBePlain(gated: true, hasModifier: false, isFunctionKey: false), "a gated command may have a plain key")
        check(!AppKeysLogic.mayBePlain(gated: false, hasModifier: false, isFunctionKey: false), "an ungated command may not")
        check(AppKeysLogic.mayBePlain(gated: false, hasModifier: true, isFunctionKey: false), "a modifier makes it fine")
        check(AppKeysLogic.mayBePlain(gated: false, hasModifier: false, isFunctionKey: true), "so does a function key")
    }
    test("App keys: a menu path is split on arrows") {
        expect(AppKeysLogic.menuPath("File > Export > Export G-code…"), ["File", "Export", "Export G-code…"])
        expect(AppKeysLogic.menuPath("  "), [])
    }
}
