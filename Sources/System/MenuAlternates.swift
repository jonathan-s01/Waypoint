import AppKit
import ApplicationServices

/// The Option-key alternates of a native menu ("Move Item Here" for Paste, "Copy as Pathname"): items that sit in the
/// menu's children at the place and size of the item they replace, and show only while Option is held. Holding Option
/// while a menu opens from a key command works badly, so Waypoint lists them as a group after the last item (Down at
/// the end of the menu enters it, Up leaves it), in the menu bar lists and in the menu search.
/// While a menu is open an alternate names its visible twin as its AXMenuItemPrimaryUIElement; 10 Dec 2026, Finder on
/// macOS 27.2.1 (the Edit menu and a folder's context menu).
@MainActor
public enum MenuAlternates {

    struct Alternate {
        let element: AXUIElement
        let title: String
        let primaryTitle: String
        let shortcut: String?
        let enabled: Bool
        var spoken: String { MenuAlternates.spoken(title: title, primaryTitle: primaryTitle, shortcut: shortcut, enabled: enabled) }
    }

    /// "Move Item Here, alternate of Paste Item, option command v".
    nonisolated public static func spoken(title: String, primaryTitle: String, shortcut: String?, enabled: Bool) -> String {
        var parts = [title, String(localized: "alternate of \(primaryTitle)", comment: "A menu item shown only while Option is held: %@ is the item it replaces")]
        if let shortcut { parts.append(shortcut) }
        if !enabled { parts.append(String(localized: "dimmed", comment: "A menu item that can't be chosen now")) }
        return parts.joined(separator: ", ")
    }

    /// The alternates of an open menu, in menu order.
    static func of(menu: AXUIElement) -> [Alternate] {
        menu.elements(kAXChildrenAttribute).compactMap { c in
            let a = c.attrs([kAXRoleAttribute, kAXTitleAttribute, kAXEnabledAttribute, "AXMenuItemPrimaryUIElement", "AXMenuItemCmdChar", "AXMenuItemCmdModifiers"])
            guard (a[kAXRoleAttribute] as? String) == "AXMenuItem",
                  let p = a["AXMenuItemPrimaryUIElement"], CFGetTypeID(p) == AXUIElementGetTypeID(), !CFEqual(p, c) else { return nil }
            let title = ((a[kAXTitleAttribute] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !title.isEmpty else { return nil }
            let primaryTitle = ((p as! AXUIElement).string(kAXTitleAttribute) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let keys = MenuBarList.shortcut(char: a["AXMenuItemCmdChar"] as? String, modifiers: (a["AXMenuItemCmdModifiers"] as? NSNumber)?.intValue)
            return Alternate(element: c, title: title, primaryTitle: primaryTitle, shortcut: keys, enabled: (a[kAXEnabledAttribute] as? Bool) != false)
        }
    }

    /// Whether an item is an alternate.
    static func isAlternate(_ item: AXUIElement) -> Bool { TurnOverObject.alternatePrimary(of: item) != nil }

    /// The alternate chosen: pressed through accessibility, and when the menu is still open a moment later (the press
    /// ran nothing) a click on its twin's place with the Option (and other) keys the alternate asks for held.
    static func choose(_ alt: Alternate, menu: AXUIElement) {
        guard alt.enabled else { Speech.speakMessage(String(localized: "dimmed", comment: "A menu item that can't be chosen now")); return }
        AXUIElementSetMessagingTimeout(alt.element, 0.5)
        let r = AXUIElementPerformAction(alt.element, kAXPressAction as CFString)
        AXUIElementSetMessagingTimeout(alt.element, 0)
        let closed = Poll.pumping(every: 0.02, limit: 0.4) { !AXHandler.shared.isMenuOpen }
        Log.io("menu alternates: pressed \"\(Log.words(alt.title))\" → \(r.rawValue), menu \(closed ? "closed" : "still open")")
        if r == .success, closed { return }
        guard let twin = TurnOverObject.alternatePrimary(of: alt.element), let f = TurnOverObject.frame(twin), f.width > 0, f.height > 0 else { return }
        var flags: CGEventFlags = [.maskAlternate]
        let mods = (alt.element.int("AXMenuItemCmdModifiers")) ?? 0
        if mods & 1 != 0 { flags.insert(.maskShift) }
        if mods & 4 != 0 { flags.insert(.maskControl) }
        if mods & 8 == 0 { flags.insert(.maskCommand) }
        clickHolding(flags, at: CGPoint(x: f.midX, y: f.midY))
        Log.io("menu alternates: clicked the twin of \"\(Log.words(alt.title))\" with the modifiers held")
    }

    /// A left click at `p` with `flags` held, the pointer put back after.
    private static func clickHolding(_ flags: CGEventFlags, at p: CGPoint) {
        let src = CGEventSource(stateID: .hidSystemState)
        let before = CGEvent(source: nil)?.location
        for type in [CGEventType.mouseMoved, .leftMouseDown, .leftMouseUp] {
            let e = CGEvent(mouseEventSource: src, mouseType: type, mouseCursorPosition: p, mouseButton: .left)
            e?.flags = flags
            e?.post(tap: .cghidEventTap)
        }
        if let before { DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { CGWarpMouseCursorPosition(before) } }
    }
}
