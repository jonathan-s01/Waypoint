import AppKit
import ApplicationServices

/// VO-F in a native menu that is open (a context menu left open by the actions command, a menu bar menu): every item in
/// it and in its submenus becomes a list you type into, and choosing one presses it, opening the submenus on the way.
/// The menu itself stays as macOS made it; only the search is Waypoint's.
@MainActor
public enum OpenMenuSearch {

    /// The outermost menu open in the process of the innermost one.
    private static func rootMenu() -> AXUIElement? {
        let menus = AXHandler.shared.openMenus
        guard let last = menus.last else { return nil }
        return menus.first { $0.pid == last.pid && $0.role == "AXMenu" }
    }

    static func open() {
        guard let root = rootMenu() else { Tones.edge(); return }
        var found: [MenuItem] = []
        // A bounded walk on main (AGENTS.md): stops at 2000 items or 1.5 s.
        let deadline = Date().addingTimeInterval(1.5)
        let dimmed = String(localized: "dimmed", comment: "A menu item that can't be chosen now")
        func walk(_ menu: AXUIElement, path: [String], chain: [AXUIElement], depth: Int) {
            for i in MenuBarList.infos(of: menu) {
                guard found.count < 2000, Date() < deadline else { return }
                if let sub = i.submenu, depth < 4, !MenuBarList.infos(of: sub).isEmpty {
                    walk(sub, path: path + [i.title], chain: chain + [i.element], depth: depth + 1)
                    continue
                }
                var item = MenuItem(verbatim: i.spoken, .action { press(chain + [i.element], enabled: i.enabled, dimmed: dimmed) },
                                    hint: path.isEmpty ? nil : path.joined(separator: ", "))
                if i.submenu != nil { item = MenuItem(verbatim: i.title + ", " + String(localized: "submenu", comment: "A menu item that opens another menu"),
                                                      .action { press(chain + [i.element], enabled: i.enabled, dimmed: dimmed) }, hint: item.hint) }
                found.append(item)
            }
            for alt in MenuAlternates.of(menu: menu) {
                guard found.count < 2000, Date() < deadline else { return }
                found.append(MenuItem(verbatim: alt.spoken, .action {
                    if !chain.isEmpty { press(chain, enabled: true, dimmed: dimmed) }
                    MenuAlternates.choose(alt, menu: menu)
                }, hint: path.isEmpty ? nil : path.joined(separator: ", ")))
            }
        }
        walk(root, path: [], chain: [], depth: 1)
        Log.io("menu search: \(found.count) items in the open menu")
        guard !found.isEmpty else { Tones.edge(); return }
        TurnOverMenu.shared.openChooser(verbatim: String(localized: "Search menu", comment: "Waypoint's search of the open menu's items"), items: found)
    }

    /// The item at the end of `chain` pressed; each item before it pressed first, which opens its submenu.
    private static func press(_ chain: [AXUIElement], enabled: Bool, dimmed: String) {
        guard enabled else { Speech.speakMessage(dimmed); return }
        for (n, item) in chain.enumerated() {
            AXUIElementSetMessagingTimeout(item, 0.5)
            let r = AXUIElementPerformAction(item, kAXPressAction as CFString)
            AXUIElementSetMessagingTimeout(item, 0)
            Log.io("menu search: pressed \(n + 1) of \(chain.count) → \(r.rawValue)")
            if n < chain.count - 1 {
                let sub = item.elements(kAXChildrenAttribute).first { $0.role == "AXMenu" }
                Poll.pumping(every: 0.02, limit: 0.5) { sub.map { AXHandler.hasSize($0) } ?? true }
            }
        }
    }
}
