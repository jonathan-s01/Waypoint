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
    test("outlook calendar: what is said on arriving at an event") {
        let said = L.spoken(title: "Standup", time: "9:00 AM to 9:15 AM", place: nil, online: true, calendar: "Team", allDay: false, position: 2, of: 5, multipleCalendars: true)
        check(said.hasPrefix("9:00 AM to 9:15 AM, Standup, Teams meeting, Team, "), "time, title, kind, calendar: \(said)")
        let one = L.spoken(title: "Away", time: nil, place: "Home", online: false, calendar: "Me", allDay: true, position: 1, of: 1, multipleCalendars: false)
        check(one.hasPrefix("all day, Away, Home, "), "all day, no calendar name with one calendar: \(one)")
    }
}
