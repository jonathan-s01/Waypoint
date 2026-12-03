// SPDX-License-Identifier: GPL-3.0-or-later
// Waypoint's hub (27 Nov 2026): VO-H opens a short menu of your own places, one letter each, and the letter goes
// there at once (O is Outlook's calendar), from any app. Places are registered by the module that knows how to reach
// them (Hub.register), so the hub is a list that grows without this file changing. It is a TurnOverMenu list, so Up
// and Down and Return work as everywhere, and Escape closes it.
import Foundation

enum Hub {
    struct Entry {
        /// One letter, lower case.
        let key: String
        let title: String
        let hint: String
        let run: () -> Void
    }

    private static var entries: [Entry] = []

    static func register(_ entry: Entry) {
        entries.removeAll { $0.key == entry.key }
        entries.append(entry)
        entries.sort { $0.key < $1.key }
    }

    static var keys: [String] { entries.map(\.key) }

    static func open() {
        guard !entries.isEmpty else { Speech.speakMessage(String(localized: "the hub is empty", comment: "Spoken message")); return }
        let items = entries.map { e in MenuItem(verbatim: "\(e.title), \(e.key.uppercased())", .action { e.run() }, hint: e.hint) }
        TurnOverMenu.shared.openList(verbatim: String(localized: "Hub", comment: "The hub menu's title"), items: items)
        TurnOverMenu.shared.keyHook = { g in key(g) }
    }

    /// A plain letter runs its entry at once; any other plain letter is not the menu's to jump by (there are few entries).
    nonisolated private static func key(_ g: KeyboardGesture) -> Bool {
        guard g.modifiers.isEmpty, g.keyName.count == 1, g.keyName.first?.isLetter == true else { return false }
        let k = g.keyName.lowercased()
        onMain { run(k) }
        return true
    }

    private static func run(_ k: String) {
        guard let e = entries.first(where: { $0.key == k }) else { Tones.edge(); return }
        TurnOverMenu.shared.close()
        e.run()
    }
}

final class HubPlugin: GlobalPlugin {
    required init() {
        super.init()
        Hub.register(Hub.Entry(key: "w", title: String(localized: "List this window", comment: "A Hub entry"),
                               hint: String(localized: "Reads the window in front as a list to go through with Up and Down, and change what can be changed", comment: "A Hub entry's hint")) { WindowList.open() })
        script("hub", String(localized: "The hub: a menu of your own places, a letter each; O is Outlook's calendar (VO-H)", comment: "A command, as the key list and keyboard help say it"),
               gestures: ["kb:turnover+h"], category: "Waypoint") { _ in Hub.open() }.isAvailable = { config.general.macKeys }
    }
}
