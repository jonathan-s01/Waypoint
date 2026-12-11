// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
import TurnOverCore
import TurnOverAX
import AXFixtures

// The page's focus and caret follow the reading position when focus mode starts (11 Dec 2026). The writes themselves
// need a live page; what is tested here is the arithmetic and the recognition of the page's echo of them.
func focusSyncTests() {
    test("focus sync: the offset inside an element carries over only when both sides count its text alike") {
        expect(BrowseModeDocument.webIndex(forPosition: 14, segmentStart: 10, segmentEnd: 20, webStart: 100, webEnd: 110), 104, "same length: the same offset")
        expect(BrowseModeDocument.webIndex(forPosition: 14, segmentStart: 10, segmentEnd: 20, webStart: 100, webEnd: 112), 100, "different length: the start")
        expect(BrowseModeDocument.webIndex(forPosition: 3, segmentStart: 10, segmentEnd: 20, webStart: 100, webEnd: 110), 100, "before the element: clamped to its start")
        expect(BrowseModeDocument.webIndex(forPosition: 50, segmentStart: 10, segmentEnd: 20, webStart: 100, webEnd: 110), 110, "after the element: clamped to its end")
    }

    test("focus sync: the focus event of our own write is consumed once, and only the target's") {
        AXReplay.load(.init(app: "Public sync trial", bundle: "test.focus-sync", recorded: "synthetic", root: 0, application: 1, focus: 2, nodes: [
            .init(id: 0, attrs: ["AXRole": .string("AXWebArea"), "AXURL": .url("https://example.com/sync"), "AXParent": .element(1), "AXChildren": .elements([2, 3])]),
            .init(id: 1, attrs: ["AXRole": .string("AXApplication"), "AXFocusedUIElement": .element(2)]),
            .init(id: 2, attrs: ["AXRole": .string("AXHeading"), "AXTitle": .string("One"), "AXParent": .element(0), "AXChildren": .elements([4])]),
            .init(id: 3, attrs: ["AXRole": .string("AXHeading"), "AXTitle": .string("Two"), "AXParent": .element(0)]),
            .init(id: 4, attrs: ["AXRole": .string("AXStaticText"), "AXValue": .string("One"), "AXParent": .element(2)])
        ]))
        defer { AXReplay.unload() }
        let page = BrowseModeDocument(webArea: AXReplay.element(0))
        let one = ObjectFactory.make(AXReplay.element(2)), two = ObjectFactory.make(AXReplay.element(3)), text = ObjectFactory.make(AXReplay.element(4))
        check(!page.consumeFocusSyncEvent(one), "nothing was written: nothing is consumed")
        page.focusSync = FocusSyncRecord(target: AXReplay.element(2), expires: Date().addingTimeInterval(5))
        check(!page.consumeFocusSyncEvent(two), "a focus on another heading is the person's, not ours")
        check(page.focusSync != nil, "and the record stays for the event that is ours")
        check(page.consumeFocusSyncEvent(text), "the target's own text counts as the target")
        check(page.focusSync == nil, "the record is used up")
        check(!page.consumeFocusSyncEvent(one), "a second focus on it is read as usual")
        page.focusSync = FocusSyncRecord(target: AXReplay.element(2), expires: Date().addingTimeInterval(-1))
        check(!page.consumeFocusSyncEvent(one), "an event after the record's time is not consumed")
        check(page.focusSync == nil, "and the stale record is dropped")
        page.focusSyncQuietUntil = Date().addingTimeInterval(5)
        check(page.isFocusSyncEcho, "a caret event within the quiet time is the echo of our selection")
        page.focusSyncQuietUntil = Date().addingTimeInterval(-1)
        check(!page.isFocusSyncEcho, "later, a caret move is the person's")
    }
}
