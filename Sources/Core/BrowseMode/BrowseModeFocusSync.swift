// SPDX-License-Identifier: GPL-3.0-or-later
// Waypoint: the page's own focus and caret follow the reading position when focus mode starts.
import Foundation
import ApplicationServices
import TurnOverAX

/// 11 Dec 2026: the reading position of browse mode lives only in TurnOver's copy. After a heading jump the page
/// still had its focus and DOM caret at the old place, so the first arrow key in focus mode started from there
/// (MD Reader, found by the owner). As NVDA does when it leaves browse mode (_focusLastFocusableObject, then the
/// selection), the page's keyboard focus and its selection are moved to the reading position at the switch.
package struct FocusSyncRecord {
    let target: AXUIElement
    let expires: Date
    package init(target: AXUIElement, expires: Date) { self.target = target; self.expires = expires }
}

extension BrowseModeDocument {
    private static let textEntryRoles: Set<String> = ["AXTextField", "AXTextArea", "AXComboBox", "AXSearchField"]
    /// How far up from the reading position a focusable element is looked for.
    private static let focusSyncHops = 8
    /// The focus and selection events the page sends for our own writes arrive within this time.
    private static let focusSyncQuiet: TimeInterval = 0.6

    /// WebKit's index for a place in the copy. The two index spaces are not the same (the copy has its own
    /// line breaks), so the offset inside the element is used only when both count the element's text alike;
    /// otherwise the start of the element is the nearest honest answer.
    package static func webIndex(forPosition position: Int, segmentStart: Int, segmentEnd: Int, webStart: Int, webEnd: Int) -> Int {
        let length = segmentEnd - segmentStart
        guard length >= 0, webEnd - webStart == length else { return webStart }
        return webStart + min(max(position - segmentStart, 0), length)
    }

    /// Moves the page's keyboard focus and caret to the reading position, if the caret has moved since the focus did.
    /// Called when browse mode is left by the person (TurnOver Space). Writes are made only to the page, and the
    /// events they bring are recognised by `consumeFocusSyncEvent` and `focusSyncQuiet`, so nothing is said twice.
    func syncPageToReadingPosition() {
        guard passThrough, API.focusTreeInterceptor === self else { return }
        guard position != positionAtFocus else { return }
        guard !pageSilent else { return }
        guard let element = elementAtPosition() else { return }
        let textEntry = Self.textEntryRoles.contains(element.role)
        let app = AXUIElementCreateApplication(webArea.pid)
        let focused = app.element(kAXFocusedUIElementAttribute)

        var target: AXUIElement?
        var alreadyThere = false
        var x: AXUIElement? = element
        var hops = 0
        while let y = x, hops < Self.focusSyncHops {
            if y.isSame(webArea) { break }
            if let focused, y.isSame(focused) { alreadyThere = true; break }
            var settable: DarwinBoolean = false
            if AXUIElementIsAttributeSettable(y, kAXFocusedAttribute as CFString, &settable) == .success, settable.boolValue {
                target = y
                break
            }
            x = y.element(kAXParentAttribute); hops += 1
        }

        if !alreadyThere, let target {
            // The focus event of this write is ours: not spoken, and the reading position stays (see .gainFocus).
            if !textEntry { focusSync = FocusSyncRecord(target: target, expires: Date().addingTimeInterval(Self.focusSyncQuiet)) }
            if target.set(kAXFocusedAttribute, kCFBooleanTrue) == .success {
                PageWatch.keySent(to: target.pid)
                Log.io("browse mode: focus mode; page focus to \(target.role) at the reading position \(position)")
            } else {
                focusSync = nil
            }
        }
        // A field keeps its own caret.
        guard !textEntry else { return }
        guard let segment = buffer.segment(at: position) else { return }
        // Focusing may itself move the selection; the reading position is written last.
        guard let web = bridge.range(of: element) else { return }
        let index = Self.webIndex(forPosition: position, segmentStart: segment.start, segmentEnd: segment.end, webStart: web.0, webEnd: web.1)
        bridge.setSelection(index, index)
        // What WebKit now selects is ours, not a Find or a selection the page made (followWebKitSelection).
        lastWebSelection = bridge.selection() ?? lastWebSelection
        focusSyncQuietUntil = Date().addingTimeInterval(Self.focusSyncQuiet)
        positionAtFocus = position
        Log.io("browse mode: focus mode; page caret to WebKit index \(index)")
    }

    /// The focus event that our own write brought: true when it is to be consumed (nothing spoken, the reading
    /// position kept). A focus on the target, its parent or its child counts.
    package func consumeFocusSyncEvent(_ object: TurnOverObject) -> Bool {
        guard let record = focusSync else { return false }
        guard Date() < record.expires else { focusSync = nil; return false }
        let element = object.element
        guard Self.related(element, record.target) else { return false }
        focusSync = nil
        lastFocusElement = element
        positionAtFocus = position
        focusSyncQuietUntil = max(focusSyncQuietUntil, Date().addingTimeInterval(Self.focusSyncQuiet))
        Log.io("browse mode: the focus event of the page sync consumed")
        return true
    }

    /// Whether a caret event is the echo of our own selection write.
    package var isFocusSyncEcho: Bool { Date() < focusSyncQuietUntil }

    private static func related(_ a: AXUIElement, _ b: AXUIElement) -> Bool {
        if a.isSame(b) { return true }
        func isAncestor(_ top: AXUIElement, of start: AXUIElement) -> Bool {
            var x: AXUIElement? = start.element(kAXParentAttribute)
            var hops = 0
            while let y = x, hops < 6 {
                if y.isSame(top) { return true }
                x = y.element(kAXParentAttribute); hops += 1
            }
            return false
        }
        return isAncestor(a, of: b) || isAncestor(b, of: a)
    }
}
