// SPDX-License-Identifier: GPL-3.0-or-later
// Rectangles as applications give them. An application can answer with a position that is infinite, not a number, or
// far past any screen (a view not laid out yet), and Swift ends the program when such a number is made an Int, which
// layout order and the log both do. So a rectangle is checked once, where it comes in.
import Foundation
import ApplicationServices

nonisolated public enum ScreenFrame {
    /// Far past any screen or any scrolled document, and far inside what an Int holds.
    public static let limit: CGFloat = 1e9

    /// The rectangle when it is one that could be on a screen or in a scrolled view; nil otherwise.
    public static func usable(_ r: CGRect) -> CGRect? {
        [r.origin.x, r.origin.y, r.size.width, r.size.height].allSatisfy { $0.isFinite && abs($0) <= limit } ? r : nil
    }

    /// An `AXFrame` answer; zero when there is none or it is not usable.
    public static func rect(_ value: AnyObject?) -> CGRect {
        guard let value, CFGetTypeID(value) == AXValueGetTypeID() else { return .zero }
        var r = CGRect.zero
        return AXValueGetValue(value as! AXValue, .cgRect, &r) ? usable(r) ?? .zero : .zero
    }
}
