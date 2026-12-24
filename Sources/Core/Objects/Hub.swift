// SPDX-License-Identifier: GPL-3.0-or-later
// Waypoint's hub (27 Nov 2026): VO-H opens a short menu of your own places, one letter each, and the letter goes
// there at once (O is Outlook's calendar), from any app. Places are registered by the module that knows how to reach
// them (Hub.register), so the hub is a list that grows without this file changing. It is a TurnOverMenu list, so Up
// and Down and Return work as everywhere, and Escape closes it.
//
// A place that opens something looks for it first: what is already open is brought forward, and only when there is
// nothing is a new one made (VO-H N goes to the new event already being written before it starts another).
//
// Bookmarks (4 Dec 2026) are places of your own: VO-H B bookmarks the app in front, and its first letter then jumps to
// it. When several places start with the same letter the letter jumps to none of them (it would be a guess): they are
// still in the list, to reach with Up and Down.
import Foundation
import AppKit

/// Which place a letter means, pure.
nonisolated public enum HubLogic {
    public enum Jump: Equatable {
        case none
        case one(Int)
        case several(Int)
    }

    /// The index the letter jumps to: only when exactly one place has it.
    public static func jump(_ letter: String, keys: [String]) -> Jump {
        let hits = keys.indices.filter { keys[$0] == letter }
        switch hits.count {
        case 0: return .none
        case 1: return .one(hits[0])
        default: return .several(hits.count)
        }
    }

    /// A bookmark's letter: the first letter of its name, lower case; empty when the name does not start with one.
    public static func letter(of name: String) -> String {
        guard let c = name.trimmingCharacters(in: .whitespaces).first, c.isLetter else { return "" }
        return String(c).lowercased()
    }
}

enum Hub {
    struct Entry {
        /// One letter, lower case; empty for no letter.
        let key: String
        let title: String
        let hint: String
        let run: () -> Void
        var isBookmark = false
    }

    struct Bookmark: Codable, Equatable {
        var name: String
        var bundle: String
    }

    private static var entries: [Entry] = []
    private static var bookmarks: [Bookmark] = []

    static func register(_ entry: Entry) {
        entries.removeAll { $0.title == entry.title && $0.isBookmark == entry.isBookmark }
        entries.append(entry)
        entries.sort { ($0.isBookmark ? 1 : 0, $0.key, $0.title) < ($1.isBookmark ? 1 : 0, $1.key, $1.title) }
    }

    static var keys: [String] { entries.map(\.key) }

    static func open() {
        guard !entries.isEmpty else { Speech.speakMessage(String(localized: "the hub is empty", comment: "Spoken message")); return }
        let items = entries.map { e in MenuItem(verbatim: e.key.isEmpty ? e.title : "\(e.title), \(e.key.uppercased())", .action { e.run() }, hint: e.hint) }
        TurnOverMenu.shared.openList(verbatim: String(localized: "Hub", comment: "The hub menu's title"), items: items)
        TurnOverMenu.shared.keyHook = { g in key(g) }
        TurnOverMenu.shared.setKeyHelp([
            String(localized: "A letter: go to the place with that letter, shown after its name", comment: "A key's use, in the hub's key help"),
            String(localized: "Up and Down: move through the places. Return: open one", comment: "A key's use, in the hub's key help"),
            String(localized: "Escape: close the hub", comment: "A key's use, in the hub's key help"),
            String(localized: "Question mark: this list", comment: "A key's use, in the hub's key help"),
        ])
    }

    /// A plain letter runs its entry at once; any other plain letter is not the menu's to jump by (there are few entries).
    nonisolated private static func key(_ g: KeyboardGesture) -> Bool {
        guard g.modifiers.isEmpty, g.keyName.count == 1, g.keyName.first?.isLetter == true else { return false }
        let k = g.keyName.lowercased()
        onMain { run(k) }
        return true
    }

    private static func run(_ k: String) {
        switch HubLogic.jump(k, keys: entries.map(\.key)) {
        case .none:
            Tones.edge()
        case .several(let count):
            Tones.edge()
            Speech.speakMessage(String(localized: "\(count) places start with \(k.uppercased()). Use Up and Down", comment: "Spoken message: a hub letter that more than one place has"))
        case .one(let i):
            let e = entries[i]
            TurnOverMenu.shared.close()
            e.run()
        }
    }

    // MARK: Bookmarks

    private static var file: URL { AppPaths.file("hub-bookmarks.json") }

    static func loadBookmarks() {
        guard let saved = KeptFile.load(file, as: [Bookmark].self) else { return }
        bookmarks = saved
        syncBookmarks()
    }

    /// False when it could not be written, which has then been said: the caller does not say it was done.
    private static func saveBookmarks() -> Bool {
        syncBookmarks()
        let ok = KeptFile.save(bookmarks, to: file)
        if !ok { Speech.speakMessage(String(localized: "the bookmarks could not be saved. The change lasts until Waypoint restarts", comment: "Spoken message")) }
        return ok
    }

    private static func syncBookmarks() {
        entries.removeAll { $0.isBookmark }
        for b in bookmarks {
            register(Entry(key: HubLogic.letter(of: b.name), title: b.name, hint: String(localized: "Goes to \(b.name)", comment: "A bookmark's hint in the hub"), run: { go(b) }, isBookmark: true))
        }
    }

    /// Brings the app forward, started first when it is not running. Its windows are as they were: nothing new is opened.
    private static func go(_ b: Bookmark) {
        let front = NSWorkspace.shared.frontmostApplication
        if let app = NSRunningApplication.runningApplications(withBundleIdentifier: b.bundle).first, !app.isTerminated {
            if front?.processIdentifier != app.processIdentifier {
                ApplicationChooser.switchTo(.init(pid: app.processIdentifier, name: b.name, windows: []), window: nil, previous: front)
            }
            Speech.speakMessage(b.name)
            return
        }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: b.bundle) else {
            Speech.speakMessage(String(localized: "\(b.name) is not installed", comment: "Spoken message: a bookmarked app is gone"))
            return
        }
        Speech.speakMessage(String(localized: "opening \(b.name)", comment: "Spoken message"))
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration()) { _, error in
            if let error { onMain { Speech.speakMessage(String(localized: "could not open \(b.name): \(error.localizedDescription)", comment: "An app could not open: the app, then why")) } }
        }
    }

    /// The bookmarks list: the first row bookmarks the app in front; each bookmark below can be removed.
    static func bookmarksMenu() {
        let front = NSWorkspace.shared.frontmostApplication
        var items: [MenuItem] = []
        if let front, let bundle = front.bundleIdentifier, front.processIdentifier != ProcessInfo.processInfo.processIdentifier {
            let name = front.localizedName ?? bundle
            items.append(MenuItem(verbatim: String(localized: "Bookmark \(name)", comment: "A hub choice: the app in front"), .action { addBookmark(name: name, bundle: bundle) },
                                  hint: String(localized: "Asks what to call it. Its first letter then jumps to it from the hub", comment: "A menu hint")))
        }
        for b in bookmarks {
            items.append(MenuItem(verbatim: b.name, .submenu {
                [MenuItem(verbatim: String(localized: "Remove \(b.name)", comment: "A hub choice"), .action {
                    bookmarks.removeAll { $0 == b }
                    guard saveBookmarks() else { return }
                    Speech.speakMessage(String(localized: "removed \(b.name)", comment: "Spoken message"))
                })]
            }))
        }
        guard !items.isEmpty else { Speech.speakMessage(String(localized: "no bookmarks, and no app in front to bookmark", comment: "Spoken message")); return }
        TurnOverMenu.shared.openList(verbatim: String(localized: "Bookmarks", comment: "A list's title"), items: items)
    }

    private static func addBookmark(name: String, bundle: String) {
        LineInput.ask(String(localized: "Name for the bookmark", comment: "Asking for text"), initial: name) { text in
            guard let text, !text.trimmingCharacters(in: .whitespaces).isEmpty else { return }
            let clean = text.trimmingCharacters(in: .whitespaces)
            bookmarks.removeAll { $0.name == clean }
            bookmarks.append(Bookmark(name: clean, bundle: bundle))
            guard saveBookmarks() else { return }
            let letter = HubLogic.letter(of: clean)
            let shared = entries.filter { $0.key == letter }.count > 1
            Speech.speakMessage(letter.isEmpty ? String(localized: "bookmarked \(clean). It has no letter", comment: "Spoken message")
                                : shared ? String(localized: "bookmarked \(clean). \(letter.uppercased()) is shared, so the letter will not jump", comment: "Spoken message")
                                : String(localized: "bookmarked \(clean), letter \(letter.uppercased())", comment: "Spoken message"))
        }
    }
}

final class HubPlugin: GlobalPlugin {
    required init() {
        super.init()
        Hub.register(Hub.Entry(key: "w", title: String(localized: "List this window", comment: "A Hub entry"),
                               hint: String(localized: "Reads the window in front as a list to go through with Up and Down, and change what can be changed", comment: "A Hub entry's hint")) { WindowList.open() })
        Hub.register(Hub.Entry(key: "b", title: String(localized: "Bookmarks", comment: "A Hub entry"),
                               hint: String(localized: "Bookmarks the app in front, or removes a bookmark", comment: "A Hub entry's hint")) { Hub.bookmarksMenu() })
        Hub.register(Hub.Entry(key: "r", title: String(localized: "Edit recipe for this app", comment: "A Hub entry"),
                               hint: String(localized: "Choose which parts of the window Tab goes round, and in what order", comment: "A Hub entry's hint"), run: { RecipeEditor.open() }))
        Hub.register(Hub.Entry(key: "k", title: String(localized: "Keys for this app", comment: "A Hub entry"),
                               hint: String(localized: "Lists the keys of the app in front to run, change, take away or add to", comment: "A Hub entry's hint")) { AppKeys.open() })
        Hub.register(Hub.Entry(key: "c", title: String(localized: "Command bar", comment: "A Hub entry"),
                               hint: String(localized: "Type what you want: matching commands come as you type, and a model on this Mac can plan the rest", comment: "A Hub entry's hint")) { CommandBar.open() })
        Hub.loadBookmarks()
        script("hub", String(localized: "The hub: a menu of your own places, a letter each; O is Outlook's calendar (VO-H)", comment: "A command, as the key list and keyboard help say it"),
               gestures: ["kb:turnover+h"], category: "Waypoint") { _ in Hub.open() }.isAvailable = { config.general.macKeys }
    }
}
