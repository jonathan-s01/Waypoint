// SPDX-License-Identifier: GPL-3.0-or-later
// Waypoint's Outlook calendar: the reading of Outlook's labels and the order of events. All pure; the keys and the
// hub need Outlook running and are tried by ear (Sources/Apps/Outlook/OutlookAppModule.swift).
import Foundation
import TurnOverCore

func outlookCalendarTests() {
    typealias L = OutlookCalendarLogic
    test("outlook calendar: a calendar row says its name and whether it shows") {
        expect(L.calendarRow("Birthdays; Hidden"), L.CalendarRow(name: "Birthdays", shown: false))
        expect(L.calendarRow("Web & Portal Services Team (TI); Shown"), L.CalendarRow(name: "Web & Portal Services Team (TI)", shown: true))
        expect(L.calendarRow("Team; north; Shown"), L.CalendarRow(name: "Team; north", shown: true), "a name may hold a semicolon")
        check(L.calendarRow("Calendar") == nil, "not a row")
        check(L.calendarRow("Tasks; Maybe") == nil, "not a state")
    }
    test("outlook calendar: an event label, with or without a Teams meeting") {
        expect(L.eventLabel("PARABLE Team meeting, Microsoft Teams Meeting").title, "PARABLE Team meeting")
        check(L.eventLabel("PARABLE Team meeting, Microsoft Teams Meeting").online, "online")
        expect(L.eventLabel("Leanne appt.").title, "Leanne appt.")
        check(!L.eventLabel("Leanne appt.").online, "not online")
    }
    test("outlook calendar: the view in use, and the key for a view") {
        expect(L.currentView("Calendar View, currently selected item Day"), "Day")
        check(L.currentView("Calendar View") == nil, "none said")
        expect(L.viewName(forKey: "W"), "Week")
        check(L.viewName(forKey: "x") == nil, "no such key")
    }
    test("outlook calendar: days read from the grid and from the all-day row") {
        let a = L.day("Fri, Nov 27, 2026"), b = L.day("All day and multi-day events for Friday, November 27, 2026")
        check(a != nil && a == b, "the same day, both ways")
        check(L.day("Calendar") == nil, "not a day")
    }
    test("outlook calendar: events read by day, all-day first, down the grid, then by calendar") {
        let fri = L.day("Fri, Nov 27, 2026"), sat = L.day("Sat, Nov 28, 2026")
        func e(_ t: String, _ day: Date?, allDay: Bool = false, pane: Int = 0, top: Double = 0) -> L.Found {
            L.Found(title: t, online: false, allDay: allDay, calendar: "c\(pane)", day: day, paneOrder: pane, top: top)
        }
        let got = L.ordered([e("late", fri, top: 900), e("sat", sat, top: 100), e("other early", fri, pane: 1, top: 273), e("all", fri, allDay: true, pane: 1, top: 197), e("mid", fri, top: 480), e("tie b", fri, pane: 1, top: 480)])
        expect(got.map(\.title), ["all", "other early", "mid", "tie b", "late", "sat"])
    }
    test("outlook calendar: two events with one title on one day are two stops, each with its own time") {
        let fri = L.day("Fri, Nov 27, 2026")
        func e(_ t: String, top: Double) -> L.Found { L.Found(title: t, online: false, allDay: false, calendar: "c", day: fri, paneOrder: 0, top: top) }
        let events = [e("Standup", top: 600), e("Lunch", top: 400), e("Standup", top: 200)]
        expect(L.order(events), [2, 1, 0])
        let got = L.numbered(L.order(events).map { events[$0] })
        expect(Set(got.map(\.key)).count, 3, "no two alike")
        expect(got.map(\.occurrence), [0, 0, 1])
        expect(L.numbered(got), got, "numbering again changes nothing")
        expect(got[0].key, e("Standup", top: 0).key, "a lone event's key is as it was, wherever it is on the grid")
    }
    test("outlook calendar: what is said on arriving at an event") {
        let said = L.spoken(title: "Standup", time: "9:00 AM to 9:15 AM", place: nil, online: true, calendar: "Team", allDay: false, position: 2, of: 5, multipleCalendars: true)
        check(said.hasPrefix("9:00 AM to 9:15 AM, Standup, Teams meeting, Team, "), "time, title, kind, calendar: \(said)")
        let one = L.spoken(title: "Away", time: nil, place: "Home", online: false, calendar: "Me", allDay: true, position: 1, of: 1, multipleCalendars: false)
        check(one.hasPrefix("all day, Away, Home, "), "all day, no calendar name with one calendar: \(one)")
    }
    test("outlook calendar: the dates the header shows, and the day a jump aims for") {
        func ymd(_ d: Date) -> String {
            let f = DateFormatter(); f.timeZone = TimeZone(identifier: "UTC"); f.dateFormat = "yyyy-MM-dd"; return f.string(from: d)
        }
        func span(_ t: String) -> String? { L.span(t).map { "\(ymd($0.start)) \(ymd($0.end))" } }
        expect(span("Friday, November 27, 2026"), "2026-11-27 2026-11-27")
        expect(span("Nov 22 - 28, 2026"), "2026-11-22 2026-11-28")
        expect(span("Nov 29 - Dec 5, 2026"), "2026-11-29 2026-12-05")
        expect(span("Dec 28 - Jan 3, 2027"), "2026-12-28 2027-01-03")
        expect(span("November 2026"), "2026-11-01 2026-11-30")
        check(span("Calendar") == nil, "not dates")
        let week = L.span("Nov 22 - 28, 2026")!
        expect(ymd(L.jumpTarget(from: week, weeks: 1)), "2026-11-29")
        expect(ymd(L.jumpTarget(from: week, months: -1)), "2026-10-22")
        check(week.contains(L.day("Fri, Nov 27, 2026")!) && !week.contains(L.day("Sun, Nov 29, 2026")!), "the week holds Friday, not the next Sunday")
    }
    test("outlook calendar: an event's window, its title, guests and summary") {
        expect(L.subject(fromWindowTitle: "Team sync • Calendar • a@b.ca"), "Team sync")
        check(L.subject(fromWindowTitle: "Calendar") == nil, "the main window is not an event")
        expect(L.invitee("Jo Bloggs, Required")?.name, "Jo Bloggs")
        expect(L.invitee("Room 4, Resource")?.role, "Resource")
        check(L.invitee("Delete") == nil, "a button that is not a guest")
        let said = L.eventSummary(subject: "Sync", when: "Thursday, 12:00 PM", place: "Sync", response: "You accepted", organizer: "Jo", online: true, invitees: 3)
        expect(said, "Sync. Thursday, 12:00 PM. Teams meeting. You accepted. organizer Jo. 3 invitees")
    }
}
