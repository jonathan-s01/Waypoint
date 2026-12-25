// SPDX-License-Identifier: GPL-3.0-or-later
// What applications hand over that is no number, notifications refused one at a time, and what is kept about an
// application that has ended (the whole-project review, 24 Dec 2026).
import Foundation
import ApplicationServices
import TurnOverCore

func appEndedTests() {
    test("percentages: a value that is no number is not said, and does not end the reader") {
        expect(Phrases.percent(0.45, from: 0, to: 1), Phrases.percent(45))
        expect(Phrases.percent(30, from: 20, to: 40), Phrases.percent(50))
        for (value, low, high) in [(Double.nan, 0.0, 1.0), (.infinity, 0, 1), (1, 0, .infinity), (1, .nan, 1), (1e300, 0, 1), (5, 3, 3), (5, 4, 3)] {
            check(Phrases.percent(value, from: low, to: high) == nil, "\(value) from \(low) to \(high) has no percentage")
        }
    }
    test("selection count: taking one out says so") {
        expect(Phrases.selectedCount(3, afterRemoving: false), "3 selected")
        expect(Phrases.selectedCount(3, afterRemoving: true), "not selected, 3 selected")
    }
    test("notifications: an essential one that timed out is asked for again; one the app lacks is not") {
        let focus = kAXFocusedUIElementChangedNotification, caret = kAXSelectedTextChangedNotification
        expect(AXHandler.askedAgain(failed: [], of: 27), [])
        expect(AXHandler.askedAgain(failed: [(focus, true), (kAXDrawerCreatedNotification, true)], of: 27), [focus])
        expect(AXHandler.askedAgain(failed: [(caret, false), (kAXHelpTagCreatedNotification, true)], of: 27), [])
        let most = (0..<24).map { (name: "n\($0)", worthAsking: false) }
        expect(AXHandler.askedAgain(failed: most, of: 27).count, 24, "an application still starting refuses most: all again")
    }
}
