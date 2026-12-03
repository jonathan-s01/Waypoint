# Microsoft Outlook

- Bundle id: com.microsoft.Outlook
- Support: Partial
- Effort:
- Being worked on: Unclaimed
- Checked: 27 November 2026 (new Outlook 16.115.2, macOS 27.2) by reading its accessibility tree; earlier, 10 October 2026 plan; setup details are in the linked evidence.

## Findings

The five-day app plan listed this app for later work. No completed task result was found in the recovered 10–15 October notes. Being on the plan, or being installed later, does not establish a successful trial.

Next check: Confirm the current app identity and setup, then assess public sample mail and calendar navigation.

Waypoint's calendar (27 November 2026): `OutlookAppModule.swift` and `OutlookCalendarLogic.swift`. VO-H, O opens Outlook's calendar from anywhere. With focus on the
grid: arrows (day, week or month; event by event), T, D/W/K/M, R, C, N, J, Return. AppleScript is no use (new Outlook reports
no events), so it reads the window through accessibility; a popover ("Show event") gives the time and place. Not built: setting
a new event's time, length or Teams switch; mail; Teams. Untested: speech by ear, busy days (the popover wait is capped at 0.7 s),
and whether plain letters clash with Outlook's own keys.

Added 4 Dec 2026 (built, tests pass, not tried by ear): the event window as a list. Up or Down in an event's window opens
`WindowList` (Sources/Core/Objects/WindowList.swift, not Outlook-specific) with Outlook's names (`eventHints`). Probed 3 Dec
2026: an invitation from someone else has no settable field (buttons and text only); a new event has settable Subject,
people, location and body fields, and date and time pickers (AXDateTimeArea, value a Date, settable). Dates and times are
typed. Whether Outlook accepts a set on an event you organised is not yet known. VO-H, N: a new event from anywhere.

Added 3 Dec 2026 (coded, not yet built or tried): Return on an event raises its window and moves the keyboard off Delete
(Outlook starts an event's window there; Return or Space on it is refused); in the event window R, A, B, J and Escape; Shift
and Option with Left and Right jump a week or a month; Slash is Outlook's search box; Shift-Slash lists the keys. The Month,
month-crossing and year-crossing range texts and the menu paths (Window, Edit, Find) are not yet confirmed. Not built: replying
to or deleting an event, a guided new event, reading search results.

## Evidence

[Dated observations and limits](Experiments/2026-10-historical-checks.md).
