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

## Evidence

[Dated observations and limits](Experiments/2026-10-historical-checks.md).
