// SPDX-License-Identifier: GPL-3.0-or-later
// Waypoint: in a dialog nobody has moved around in, Return is the default (blue) button. macOS can put the focus on
// another button when an alert opens (Cancel, the first of its buttons; 3 Dec 2026), and the "Enter presses the focused
// button" commands then pressed Cancel instead of OK or Save. They now step aside until a key has moved the focus in
// that dialog, so Return reaches the application, which presses its default button.
import Foundation
import ApplicationServices
import AppKit
import TurnOverAX

public enum DialogReturn {
    /// The dialog or window in which the person has pressed Tab, Shift+Tab or an arrow since it opened (main thread).
    public static var moved: AXUIElement?

    /// A dialog is read afresh: nobody has moved in it yet.
    static func opened() { moved = nil }

    /// Tab, Shift+Tab and the arrows with the focus on a button of a dialog: remember the dialog.
    static func noteKey(_ g: KeyboardGesture) {
        guard g.modifiers.subtracting(.shift).isEmpty,
              ["tab", "leftArrow", "rightArrow", "upArrow", "downArrow"].contains(g.keyName) else { return }
        DispatchQueue.main.async {
            guard let f = API.focusObject, f.axRole == "AXButton", let c = container(of: f.element) else { return }
            moved = c.element
        }
    }

    /// The nearest window or sheet round a button that names a default button, and that default button.
    private static func container(of e: AXUIElement) -> (element: AXUIElement, defaultButton: AXUIElement)? {
        var p = e.element(kAXParentAttribute); var hops = 0
        while let x = p, hops < 30 {
            if let def = x.element(kAXDefaultButtonAttribute) { return (x, def) }
            if x.role == "AXWindow" { break }
            p = x.element(kAXParentAttribute); hops += 1
        }
        guard let window = e.element(kAXWindowAttribute) ?? e.element(kAXTopLevelUIElementAttribute),
              let def = window.element(kAXDefaultButtonAttribute) else { return nil }
        return (window, def)
    }

    /// The focus is a button that is not the default, in a dialog where no key has moved the focus: Return is the default's.
    static var leavesReturnToDefault: Bool {
        guard let f = API.focusObject, f.axRole == "AXButton", let c = container(of: f.element), !CFEqual(c.defaultButton, f.element) else { return false }
        if let m = moved, CFEqual(m, c.element) { return false }
        return true
    }
}
