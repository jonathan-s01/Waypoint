// SPDX-License-Identifier: GPL-3.0-or-later
// The TurnOver menu (NVDA: the NVDA menu on NVDA+N, and its Preferences dialogs),
// spoken rather than drawn: Up and Down move, Right or Enter opens a submenu or
// changes a value, Left goes back or changes the other way, Escape closes.
// While it is open every key belongs to it. Settings save as they change.
import Foundation
import AVFoundation
import AppKit
import TurnOverSpeech

public struct MenuItem {
    public enum Kind {
        case submenu(() -> [MenuItem])
        case cycle(options: [String], get: () -> Int, set: (Int) -> Void)
        case toggle(get: () -> Bool, set: (Bool) -> Void)
        case number(get: () -> Double, set: (Double) -> Void, step: Double, min: Double, max: Double, format: (Double) -> String)
        case action(() -> Void)
        /// Runs and stays in the menu (choosing a voice, with a preview).
        case select(() -> Void)
    }
    public let title: String
    public let kind: Kind
    /// What it means, said after a pause on the item (docs/MENU-PLAN.md: names in titles, explanations after).
    public var hint: String?
    /// What Right does on an item that is not a submenu (a search result that is one: it opens it).
    public var onRight: (() -> Void)?
    /// Which thing a list's item stands for, when the list may be filled in after it opens (the Item Chooser): the
    /// cursor stays on the item with the same tag. Nil for every menu and list that is made once.
    public var tag: Int?
    /// TurnOver's own words, translated (Resources/Localizable.xcstrings): a literal title or hint is listed for
    /// translation as it is written. A number goes in as text ("\(String(n))"), so English reads as it did.
    public init(_ title: LocalizedStringResource, _ kind: Kind, hint: LocalizedStringResource? = nil) {
        self.init(verbatim: String(localized: title), kind, hint: hint.map { String(localized: $0) })
    }
    /// A title made elsewhere: an app's or a document's own words, or words already translated.
    public init(verbatim title: String, _ kind: Kind, hint: String? = nil, tag: Int? = nil) { self.title = title; self.kind = kind; self.hint = hint; self.tag = tag }

    var valueText: String? {
        switch kind {
        case .cycle(let options, let get, _): return options[max(0, min(options.count - 1, get()))]
        case .toggle(let get, _): return Phrases.onOff(get())
        case .number(let get, _, _, _, _, let format): return format(get())
        case .submenu: return State.hasPopup.displayString
        case .action, .select: return nil
        }
    }
}

public final class TurnOverMenu {
    public static let shared = TurnOverMenu()
    /// Read on the keyboard thread as well; written here, on the main thread.
    private let _isOpen = Locked(false)
    nonisolated public private(set) var isOpen: Bool {
        get { _isOpen.value }
        set {
            _isOpen.value = newValue; Self.anyOpen.value = newValue
            // The menu, a list, the chooser or the rotor opening closes Find's prompt: the keys are the menu's now (18 Nov 2026).
            if newValue { FindPrompt.shared.close(because: "TurnOver's menu opened") }
        }
    }
    /// The same, without the shared menu itself (main actor): for the key tap's thread.
    nonisolated public static let anyOpen = Locked(false)
    private var stack: [(title: String, items: [MenuItem], index: Int)] = []

    /// Extra top-level items the app or add-ons contribute (kept for add-ons; the app uses the hooks below).
    public var extraItems: [MenuItem] = []
    /// The app's own items: "Hand over to VoiceOver" (in Hand over or quit), and Updates, Uninstall (in
    /// About and updates). Set by the app (TurnOverApp).
    public var handOverItem: MenuItem?
    public var aboutItems: [MenuItem] = []
    /// Whether TurnOver reads an app (the lead watcher's answer), and the reader to give the app in front to.
    public var readsApp: ((String) -> Bool)?
    public var switchReader: ((Bool) -> Void)?
    /// Quitting, the app's way (coexisting: VoiceOver gets its apps back first).
    public var quit: (() -> Void)?
    /// The coexist option: VoiceOver stays on and is silenced in the apps of the list, instead of being turned off
    /// where TurnOver reads. Needs a restart.
    public static func setCoexist(_ on: Bool) {
        UserDefaults.standard.set(on, forKey: "coexist")
        Speech.speakMessage(on ? String(localized: "CoExist on. Waypoint restarts, then VoiceOver Utility opens and closes by itself to set VoiceOver up.", comment: "CoExist turned on") : String(localized: "CoExist off. Waypoint restarts, and VoiceOver's settings are put back.", comment: "CoExist turned off"))
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { TurnOverMenu.shared.relaunch?() }
    }
    /// Starts TurnOver again (set by the app): after a change of CoExist.
    public var relaunch: (() -> Void)?
    /// CoExist: VoiceOver's quiet list made again from the apps on the Mac now (set by the app). Nil without CoExist.
    /// The Screen Curtain setting changed: the app puts it into effect (the curtain lives in the app, not the core).
    public var onScreenCurtainChanged: (() -> Void)?

    public func open() {
        listGeneration += 1
        let title = String(localized: "Waypoint menu", comment: "The Waypoint menu, as it opens")
        stack = [(title, rootItems(), 0)]
        if !isOpen { Tones.listOpened() }
        isOpen = true
        Speech.cancel()
        Speech.speakMessage(title)
        announce()
    }

    /// NVDA's settings keys (NVDA+Control+V and the rest, Windows style), JAWS's Insert+F2, and VO-F8 when VoiceOver
    /// Utility isn't there: the Settings window, at one of its sections by title. The section names are the Settings
    /// window's own (Speech, Keyboard, Item details, Web pages, Documents); any other name opens the window as it was.
    /// Until 23 Oct 2026 this walked a Settings submenu of the TurnOver menu that no longer existed (Settings became
    /// an action opening the window), so every settings key fell through to the plain menu.
    public func openSettings(_ section: String? = nil) {
        SettingsBridge.open(section: section)
    }

    /// For tests: the open list as an outline, submenus expanded.
    public func debugOutline(depth maxDepth: Int = 2, values: Bool = false) -> String {
        func walk(_ items: [MenuItem], _ depth: Int) -> [String] {
            items.flatMap { it -> [String] in
                var out = [String(repeating: "  ", count: depth) + it.title + (values ? it.valueText.map { ": \($0)" } ?? "" : "")]
                if case .submenu(let make) = it.kind, depth < maxDepth { out += walk(make(), depth + 1) }
                return out
            }
        }
        return walk(stack.first?.items ?? [], 0).joined(separator: "\n")
    }

    /// A spoken list of the caller's own items (NVDA's elements list): Enter runs the item and closes.
    /// The reading mode was changed in the menu: the app now gets its reader (set by the app).
    public var leadModeChanged: (() -> Void)?
    public func openList(_ title: LocalizedStringResource, items: [MenuItem]) { openList(verbatim: String(localized: title), items: items) }
    public func openList(verbatim title: String, items: [MenuItem]) {
        guard !items.isEmpty else { Speech.speakMessage(Self.none(title)); return }
        keyHook = nil
        showingKeyHelp = false
        sidewaysAtTop = false
        // Opened from a search result or a rotor (a window list's button that opens another window), typing went on
        // narrowing the search it came from and put the old items back.
        filterSource = nil; filterMatcher = nil; filter = ""; browsingResults = false; rotor = nil
        popHooks.removeAll()
        listGeneration += 1
        stack = [(title, items, 0)]
        if !isOpen { Tones.listOpened() }
        isOpen = true
        countPending = false
        Speech.cancel()
        Speech.speakMessage("\(title), \(items.count)")
        announce()
    }

    /// Replaces the open list, search results included, with a list opened inside its parents: Left goes back up
    /// through them (Waypoint's menu search choosing a submenu). Each level says which of its items is open.
    public func revealPath(_ levels: [(title: String, items: [MenuItem], index: Int)]) {
        guard let last = levels.last, !last.items.isEmpty else { return }
        filterSource = nil; filterMatcher = nil; filter = ""; browsingResults = false
        stack = levels
        Speech.cancel()
        Speech.speakMessage(last.title)
        announce()
    }

    /// A list put back where it was after a change made through a prompt closed it: opened in its parents, and only
    /// the item it was on is spoken (the title was heard when it first opened).
    package func restoreList(_ levels: [(title: String, items: [MenuItem], index: Int)]) {
        guard let last = levels.last, !last.items.isEmpty else { return }
        keyHook = nil
        sidewaysAtTop = false
        filterSource = nil; filterMatcher = nil; filter = ""; browsingResults = false
        listGeneration += 1
        stack = levels
        isOpen = true
        countPending = false
        announce()
    }

    /// The list at the top is laid out side by side, as the menu bar is on screen: Left and Right move along it (wrapping),
    /// Down opens the one it is on (VO-M and the status menus, the owner's choice, 9 Dec 2026). A list that opens or closes
    /// clears it, so the list that wants it sets it after opening.
    public var sidewaysAtTop = false

    /// Where Left or Right goes in a row of `count` items, wrapping at both ends.
    nonisolated public static func sidewaysTarget(index: Int, count: Int, forward: Bool) -> Int {
        guard count > 0 else { return 0 }
        return (index + (forward ? 1 : count - 1)) % count
    }

    /// Run when the menu or list closes, however it closes (the elements list restores Word's sidebar).
    public var onClose: (() -> Void)?
    /// A list's own keys, asked first, Command keys included (Waypoint's menu bar: VO-M again
    /// goes on to the status menus). True: the key was used. Cleared when a list opens or closes.
    public var keyHook: ((KeyboardGesture) -> Bool)?
    private var typeahead = ""
    private var typeaheadAt = Date.distantPast

    public func close() {
        if isOpen { Tones.listClosed() }
        isOpen = false
        keyHook = nil
        sidewaysAtTop = false
        filterMatcher = nil
        listGeneration += 1
        stack.removeAll()
        popHooks.removeAll()
        filterSource = nil; filter = ""; rotor = nil; browsingResults = false; countPending = false
        config.save()
        let hook = onClose; onClose = nil
        Braille.releaseItem()
        hook?()
        Speech.speakMessage(String(localized: "closed", comment: "The Waypoint menu or a list closed"))
    }

    private var hintWork: DispatchWorkItem?
    private func announce(valueOnly: Bool = false) {
        guard let top = stack.last, top.items.indices.contains(top.index) else { return }
        let item = top.items[top.index]
        hintWork?.cancel()
        // The menu's own hints follow "Hints after a pause" too (15 Nov 2026: they were still spoken with hints off).
        if config.presentation.speakHints, let hint = item.hint, !valueOnly {
            let depth = stack.count, index = top.index
            let work = DispatchWorkItem { [weak self] in
                guard let self, self.isOpen, self.stack.count == depth, self.stack.last?.index == index else { return }
                Speech.speakMessage(hint)
            }
            hintWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6, execute: work)
        }
        if valueOnly { Speech.speakItem("\(item.title): \(item.valueText ?? "")"); return }
        var parts = [item.title]
        if let v = item.valueText { parts.append(v) }
        if !countPending { parts.append(Phrases.position(top.index + 1, of: top.items.count)) }
        Speech.speakItem(Speech.joined(parts))
    }

    /// A list that narrows as you type (VoiceOver's Item Chooser): every item whose title contains the text.
    /// `partial`: these items are only the first of what is coming (the Item Chooser's rows on screen, with the rows out
    /// of sight to follow in `refillChooser`). No count and no "1 of 23" is said until the rest is in: a small number
    /// and then a big one was what was heard (10 Nov 2026).
    public func openChooser(_ title: LocalizedStringResource, items: [MenuItem], partial: Bool = false) { openChooser(verbatim: String(localized: title), items: items, partial: partial) }
    public func openChooser(verbatim title: String, items: [MenuItem], partial: Bool = false) {
        guard !items.isEmpty else { Speech.speakMessage(Self.none(title)); return }
        keyHook = nil
        sidewaysAtTop = false
        filterMatcher = nil
        filterSource = items; filter = ""; browsingResults = false; searchesList = false
        listGeneration += 1
        stack = [(title, items, 0)]
        if !isOpen { Tones.listOpened() }
        isOpen = true
        countPending = partial
        Speech.cancel()
        Speech.speakMessage(partial ? String(localized: "\(title), type to filter", comment: "A list that narrows as you type, opened before all its items are in: its title, with no count yet")
            : String(localized: "\(title), \(Phrases.items(items.count)), type to filter", comment: "A list that narrows as you type: its title, then the count of items"))
        announce()
    }
    /// True from a chooser or rotor opening on part of its items until the rest arrives: counts and positions are not
    /// said meanwhile, because they would be the part's.
    private var countPending = false
    private var filterSource: [MenuItem]?
    /// A chooser's own way of narrowing and ranking by what is typed (Waypoint's Anywhere); nil: titles containing it.
    /// Cleared whenever a list opens or closes, so a chooser sets it after opening.
    public var filterMatcher: ((String) -> [MenuItem])?
    private var filter = ""
    /// VO-F in a chooser: the results stay as they are and letters jump between them instead of narrowing them.
    private var browsingResults = false
    /// A chooser or rotor is open, so typing narrows it.
    public var isFiltering: Bool { filterSource != nil }

    /// VO-F in any list: every item in it and in its submenus becomes a chooser you type into, the menu it is in said
    /// after a pause. VO-F again in the chooser keeps the results and lets letters jump (first-letter navigation);
    /// once more goes back to typing.
    private func searchKey() {
        if filterSource != nil {
            browsingResults.toggle()
            Speech.cancel()
            Speech.speakMessage(browsingResults ? String(localized: "browsing results, letters jump", comment: "Spoken message: the search results stay, and a letter jumps to the next result starting with it")
                : String(localized: "typing to filter", comment: "Spoken message: typing narrows the search results"))
            return
        }
        guard let root = stack.first else { return }
        openChooser(verbatim: String(localized: "Search \(root.title)", comment: "A search of every item in a list: %@ is the list's title"), items: Self.flattened(root.items))
        searchesList = true
    }
    /// The open chooser is VO-F's search of a list: what refreshes the list refreshes the results (`refreshList`).
    private var searchesList = false

    /// Every item of a list and its submenus, the menu each is in as its hint.
    private static func flattened(_ items: [MenuItem]) -> [MenuItem] {
        var found: [MenuItem] = []
        // A bounded walk on main (AGENTS.md): submenus are built on demand, so this stops at 4000 items or 1.5 s.
        let deadline = Date().addingTimeInterval(1.5)
        func walk(_ items: [MenuItem], path: [String], depth: Int) {
            for it in items {
                guard found.count < 4000, Date() < deadline else { return }
                if case .submenu(let make) = it.kind {
                    if depth < 4 { walk(make(), path: path + [it.title], depth: depth + 1) }
                    continue
                }
                var copy = it
                if !path.isEmpty { copy.hint = path.joined(separator: ", ") }
                found.append(copy)
            }
        }
        walk(items, path: [], depth: 1)
        return found
    }

    /// Counts every chooser and rotor opened and every close: a list filled in later proves it is still the same one.
    public private(set) var listGeneration = 0 { didSet { keyHelpLines.value = [] } }

    /// What the keys of the open list do, said as a list when the person presses ? (Waypoint, 17 Dec 2026). Set by the
    /// list's owner after it opens; every open and close of a list empties it. Read on the keyboard thread.
    private let keyHelpLines = Locked<[String]>([])
    private var showingKeyHelp = false

    package func setKeyHelp(_ lines: [String]) { keyHelpLines.value = lines }

    /// The question mark: Shift with the slash key, or the character itself.
    nonisolated package static func isKeyHelp(_ g: KeyboardGesture) -> Bool {
        g.characters == "?" || (g.modifiers == [.shift] && g.keyName == "/")
    }

    /// Keyboard thread: is this the key help key, and does the open list have help to give? True: the key was used.
    nonisolated package func keyHelpKey(_ g: KeyboardGesture) -> Bool {
        guard Self.isKeyHelp(g), !keyHelpLines.value.isEmpty else { return false }
        onMain { self.showKeyHelp() }
        return true
    }

    /// The help as a list over the open one: Left goes back to the list and its own keys, Escape closes it all.
    private func showKeyHelp() {
        let lines = keyHelpLines.value
        guard isOpen, !showingKeyHelp, !lines.isEmpty else { return }
        showingKeyHelp = true
        let hook = keyHook
        keyHook = nil
        pushList(verbatim: String(localized: "Keys for this list", comment: "The title of the list of keys a list answers to"),
                 items: lines.map { MenuItem(verbatim: $0, .select {}) },
                 onBack: { [weak self] in self?.showingKeyHelp = false; self?.keyHook = hook })
    }

    /// Where the cursor is in the list that is showing.
    package var selectedIndex: Int { stack.last?.index ?? 0 }

    /// The open chooser's items replaced by a fuller list, quietly: nothing is spoken, what was typed still narrows
    /// it, and the cursor stays on the item it was on (by `tag`). The Item Chooser opens on what is on screen and
    /// fills in the rows scrolled out of sight a moment later (10 Nov 2026). Ignored unless `generation` is still the
    /// open list's.
    public func refillChooser(generation: Int, items: [MenuItem]) {
        guard isOpen, generation == listGeneration, rotor == nil, filterSource != nil, stack.count == 1, !items.isEmpty else { return }
        countPending = false
        replaceShownItems(items)
    }

    /// Which list is showing, for `refreshList`.
    package var currentGeneration: Int { listGeneration }

    /// Replace a spoken list after an action which changes its items in place.
    package func refreshList(generation: Int, items: [MenuItem], selection: (Int) -> Int) {
        guard isOpen, generation == listGeneration, stack.count == 1, !items.isEmpty else { return }
        let old = stack[0]
        // Search results are not the whole list: the same results from the new items, and the one acted on stays with
        // its new words, whether or not they still match (a switch said its old state again, 24 Dec 2026).
        if let source = filterSource {
            let fresh = searchesList ? Self.flattened(items) : items
            let acted = old.items.indices.contains(old.index) ? old.items[old.index] : nil
            func place(in list: [MenuItem]) -> Int? { acted.flatMap { a in list.firstIndex { $0.title == a.title && $0.hint == a.hint } } }
            let at = source.count == fresh.count ? place(in: source) : place(in: fresh)
            let shown = fresh.indices.filter { filter.isEmpty || $0 == at || fresh[$0].title.lowercased().contains(filter.lowercased()) }
            guard !shown.isEmpty else { announce(); return }
            filterSource = fresh
            stack[0] = (old.title, shown.map { fresh[$0] }, at.flatMap { shown.firstIndex(of: $0) } ?? min(old.index, shown.count - 1))
            announce()
            return
        }
        let index = min(max(0, selection(old.index)), items.count - 1)
        stack[0] = (old.title, items, index)
        announce()
    }

    /// The same for the rotor: each kind's list replaced, staying on the kind and the item it was on.
    public func refillRotor(generation: Int, categories: [(name: String, items: [MenuItem])]) {
        guard isOpen, generation == listGeneration, let old = rotor, stack.count == 1 else { return }
        countPending = false
        let kinds = categories.filter { !$0.items.isEmpty }
        guard let index = kinds.firstIndex(where: { $0.name == old[rotorIndex].name }) else { return }
        rotor = kinds
        rotorIndex = index
        replaceShownItems(kinds[index].items)
    }

    private func replaceShownItems(_ source: [MenuItem]) {
        let top = stack[0]
        let tag = top.items.indices.contains(top.index) ? top.items[top.index].tag : nil
        filterSource = source
        let matches = filter.isEmpty ? source : source.filter { $0.title.lowercased().contains(filter.lowercased()) }
        let shown = matches.isEmpty ? source : matches
        let index = tag.flatMap { t in shown.firstIndex { $0.tag == t } } ?? min(top.index, shown.count - 1)
        stack[0] = (top.title, shown, index)
    }

    /// For tests: where the cursor is in the open list, and how long the list is.
    public var debugPosition: (index: Int, count: Int, title: String)? {
        stack.last.flatMap { top in top.items.indices.contains(top.index) ? (top.index, top.items.count, top.items[top.index].title) : nil }
    }

    /// VoiceOver's Rotor (VO-U), NVDA's Elements List: kinds of item (Headings, Links, Form controls…). Left and
    /// Right change kind, Up and Down move through it, typing narrows it, Enter goes there. It opens on the kind
    /// used last, as VoiceOver's does.
    public func openRotor(_ categories: [(name: String, items: [MenuItem])], typeToFilter: Bool = true, intro: String? = nil, partial: Bool = false) {
        let kinds = categories.filter { !$0.items.isEmpty }
        guard !kinds.isEmpty else { Speech.speakMessage(String(localized: "nothing to list here", comment: "The rotor found nothing")); return }
        rotor = kinds
        rotorIndex = kinds.firstIndex { $0.name == lastRotorKind } ?? 0
        rotorTypesToFilter = typeToFilter
        if !isOpen { Tones.listOpened() }
        listGeneration += 1
        isOpen = true
        countPending = partial
        Speech.cancel()
        showRotorKind(intro: intro ?? String(localized: "rotor", comment: "VoiceOver's rotor, as it opens"))
    }

    /// The open rotor made again with new items, in place (the tools panel after a control was used): back to its top
    /// level, at the kind of that name (or the first) and the item at `index`, said as `say` when given.
    public func replaceRotor(_ categories: [(name: String, items: [MenuItem])], kind: String, index: Int, say: String?, announceItem: Bool = true) {
        let kinds = categories.filter { !$0.items.isEmpty }
        guard isOpen, rotor != nil, !kinds.isEmpty else { return }
        popHooks.removeAll()
        rotor = kinds
        rotorIndex = kinds.firstIndex { $0.name == kind } ?? 0
        let chosen = kinds[rotorIndex]
        lastRotorKind = chosen.name
        filterSource = rotorTypesToFilter ? chosen.items : nil; filter = ""; browsingResults = false
        stack = [(chosen.name, chosen.items, min(max(0, index), chosen.items.count - 1))]
        if let say { Speech.speakMessage(say) }
        if announceItem { announce() }
    }

    /// A list opened inside the open one (the choices of a pop-up button): Left or Escape-then-Left goes back up, running
    /// `onBack` when it does. Escape closes everything, which `onClose` of the owner must clean up after.
    public func pushList(verbatim title: String, items: [MenuItem], onBack: (() -> Void)? = nil) {
        guard isOpen, !items.isEmpty else { return }
        if let onBack { popHooks[stack.count] = onBack }
        stack.append((title, items, 0))
        Speech.cancel()
        Speech.speakMessage("\(title), \(items.count)")
        announce()
    }
    /// Back up to the list the rotor shows, running what the lists above it said to run.
    public func popToTop(say: String? = nil) {
        while stack.count > 1 { popHooks.removeValue(forKey: stack.count - 1)?(); stack.removeLast() }
        if let say { Speech.speakMessage(say) }
    }
    private var popHooks: [Int: () -> Void] = [:]
    private var rotor: [(name: String, items: [MenuItem])]?
    private var rotorIndex = 0
    /// Typing narrows the rotor's list (VO-U's way), or jumps by first letter as a menu does, with TurnOver+F to search.
    private var rotorTypesToFilter = true
    private var lastRotorKind = ""

    private func showRotorKind(intro: String? = nil) {
        guard let rotor else { return }
        let kind = rotor[rotorIndex]
        lastRotorKind = kind.name
        filterSource = rotorTypesToFilter ? kind.items : nil; filter = ""; browsingResults = false
        stack = [(kind.name, kind.items, 0)]
        Speech.speakMessage(Speech.joined([intro ?? "", kind.name, countPending ? "" : "\(kind.items.count)"]))
        announce()
    }

    /// Typing in a chooser: the list narrows to the items containing the text; Backspace widens it again.
    private func filterKey(_ g: KeyboardGesture) -> Bool {
        guard let source = filterSource, !browsingResults, stack.count == 1, g.modifiers.subtracting(.shift).isEmpty else { return false }
        var text = filter
        if g.keyName == "backspace" {
            guard !text.isEmpty else { Tones.edge(); return true }
            text.removeLast()
        } else {
            var ch = g.characters
            if ch.isEmpty || ch.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }) { ch = g.keyName == "space" ? " " : g.keyName.count == 1 ? g.keyName : "" }
            guard ch.count == 1, !(ch == " " && text.isEmpty) else { return false }
            text += ch
        }
        let matches = text.isEmpty ? source : (filterMatcher?(text) ?? source.filter { $0.title.lowercased().contains(text.lowercased()) })
        guard !matches.isEmpty else { Tones.edge(); Speech.speakMessage(String(localized: "no match for \(text)", comment: "Typing to filter a list found nothing: %@ is what was typed")); return true }
        filter = text
        stack[0] = (stack[0].title, matches, 0)
        Speech.cancel()
        Speech.speakMessage(text.isEmpty ? String(localized: "all \(String(matches.count)) items", comment: "A filtered list back to all its items")
            : String(localized: "\(String(matches.count)) matching", comment: "A filtered list: how many items match"))
        announce()
        return true
    }

    /// "Headings: none": a list with nothing in it.
    nonisolated static func none(_ title: String) -> String { String(localized: "\(title): none", comment: "A list with nothing in it: %@ is its title") }

    /// A key while the menu is open (main thread).
    public func handle(_ g: KeyboardGesture) {
        // Turnover with Right or Left act as plain Down and Up do here: next and previous item, as VoiceOver's own
        // VO-Right and VO-Left move along items (the owner's decision, 17 Nov 2026). Plain Right and Left keep their meanings.
        let turnoverOnly = g.modifiers == [.turnover]
        if sidewaysAtTop, stack.count == 1, filterSource == nil, rotor == nil, g.modifiers.isEmpty || turnoverOnly,
           g.keyName == "leftArrow" || g.keyName == "rightArrow", var top = stack.last {
            top.index = Self.sidewaysTarget(index: top.index, count: top.items.count, forward: g.keyName == "rightArrow")
            stack[0] = top
            announce()
            return
        }
        if turnoverOnly, g.keyName == "rightArrow", let down = KeyboardGesture(identifier: "kb:downArrow") { handle(down); return }
        if turnoverOnly, g.keyName == "leftArrow", let up = KeyboardGesture(identifier: "kb:upArrow") { handle(up); return }
        if let r = rotor, stack.count == 1, g.modifiers.isEmpty, g.keyName == "leftArrow" || g.keyName == "rightArrow" {
            rotorIndex = (rotorIndex + (g.keyName == "rightArrow" ? 1 : r.count - 1)) % r.count
            Speech.cancel()
            showRotorKind()
            return
        }
        if g.modifiers == [.turnover], g.keyName.lowercased() == "f" { searchKey(); return }
        if filterKey(g) { return }
        guard var top = stack.last else { return }
        let n = top.items.count
        switch g.keyName {
        case "downArrow" where sidewaysAtTop && stack.count == 1 && filterSource == nil && !g.modifiers.contains(.shift):
            activate(top.items[top.index], forward: true)
        case "upArrow" where sidewaysAtTop && stack.count == 1 && filterSource == nil && !g.modifiers.contains(.shift):
            Tones.edge()
        case "downArrow" where !g.modifiers.contains(.shift): top.index = (top.index + 1) % n; stack[stack.count - 1] = top; announce()
        case "upArrow" where !g.modifiers.contains(.shift): top.index = (top.index - 1 + n) % n; stack[stack.count - 1] = top; announce()
        case "home": top.index = 0; stack[stack.count - 1] = top; announce()
        case "end": top.index = n - 1; stack[stack.count - 1] = top; announce()
        case "rightArrow":
            // Right opens a submenu or steps a value, as in a menu; it never runs a command (that is Enter's job).
            let item = top.items[top.index]
            if let onRight = item.onRight { onRight() }
            else if case .action = item.kind { Tones.edge() } else if case .select = item.kind { Tones.edge() } else { activate(item, forward: true) }
        case "enter", "numpadEnter", "space": activate(top.items[top.index], forward: true)
        case "leftArrow":
            // On a value (rate, a choice, a switch) Left steps it back, as Right steps it on: Right could raise the
            // rate but Left left the menu, so it could not come down again (5 Oct 2026). Anywhere else, Left goes up
            // a level; at the top it stays (a bump).
            // Only a number (rate, volume) is turned down by Left: in a submenu made of choices and switches
            // (Preferences, General), Left on any of them left no way back up but Escape, which closes it all
            // (a tester, 6 Oct 2026). A choice steps back with Shift Up or Shift Down.
            switch top.items[top.index].kind {
            case .number: activate(top.items[top.index], forward: false)
            default: if stack.count > 1 { back() } else { Tones.edge() }
            }
        case "escape":
            // Escape closes the whole menu at once (the owner's choice, 5 Oct 2026); Left is for going up a level.
            close()
        case "upArrow" where g.modifiers.contains(.shift), "downArrow" where g.modifiers.contains(.shift):
            // Shift+Up/Down step a value the other way.
            activate(top.items[top.index], forward: false)
        default:
            // Letters typed quickly find the item that starts with them ("ma" for "Main navigation"); one letter
            // alone jumps to the next item starting with it, as in a menu.
            if g.characters.count == 1, let c = g.characters.lowercased().first, !c.isWhitespace || !typeahead.isEmpty {
                let now = Date()
                typeahead = now.timeIntervalSince(typeaheadAt) < 1 ? typeahead + String(c) : String(c)
                typeaheadAt = now
                let prefix = typeahead
                let start = prefix.count > 1 ? 0 : 1   // a longer prefix may still match the item we are on
                for step in start...n {
                    let i = (top.index + step) % n
                    if top.items[i].title.lowercased().hasPrefix(prefix) { top.index = i; stack[stack.count - 1] = top; announce(); return }
                }
                Tones.edge()
            }
        }
    }

    private func back() {
        if stack.count > 1 { popHooks.removeValue(forKey: stack.count - 1)?(); stack.removeLast(); Speech.speakMessage(stack.last!.title); announce() } else { close() }
    }

    private func activate(_ item: MenuItem, forward: Bool) {
        switch item.kind {
        case .submenu(let make):
            let items = make()
            guard !items.isEmpty else { Speech.speakMessage(String(localized: "empty", comment: "Spoken message")); return }
            stack.append((item.title, items, 0))
            Speech.speakMessage(item.title)
            announce()
        case .cycle(let options, let get, let set):
            let i = (get() + (forward ? 1 : options.count - 1)) % options.count
            set(i); config.save(); announce(valueOnly: true)
        case .toggle(let get, let set):
            set(!get()); config.save(); announce(valueOnly: true)
        case .number(let get, let set, let step, let lo, let hi, _):
            set(Swift.min(hi, Swift.max(lo, get() + (forward ? step : -step)))); config.save(); announce(valueOnly: true)
        case .action(let run):
            close()
            run()
        case .select(let run):
            run()
        }
    }

    // MARK: The tree

    /// The menu (docs/MENU-PLAN.md, 12 Oct 2026: "This app" first), in NVDA's shape since 21 Oct 2026: no settings in
    /// the menu, every setting in the Settings window; the menu is This app, Settings, Keys, Tools, Help, Support and
    /// Quit ("way too busy", the owner; "should all settings be moved there and the menu cleaned up", a contributor).
    private func rootItems() -> [MenuItem] {
        var items: [MenuItem] = []
        if let app = thisAppItem() { items.append(app) }
        items.append(MenuItem("Settings", .action { SettingsBridge.open() }, hint: "Every setting, in a window with sections down the side"))
        items.append(MenuItem("Keys", .submenu { self.keysItems() }, hint: "Every shortcut here, keyboard help, and your own keys"))
        items.append(MenuItem("Sounds", .submenu { SoundPreview.menuItems() }, hint: "Play every Waypoint sound, as it plays in use, and hear when each one is made"))
        items.append(MenuItem("Tools", .submenu { self.toolItems() }, hint: "The apps Waypoint reads, the VoiceOver settings copy, feedback, force quit, plugins"))
        items.append(MenuItem("Help", .submenu { self.helpItems() }, hint: "The guide, about Waypoint, updates and previous builds"))
        items.append(Self.supportItem)
        items.append(contentsOf: extraItems)
        // Your developer build beside the published TurnOver (issue 248, 7 Nov 2026): shown only when the other is installed.
        if let item = DeveloperSwitch.menuItem { items.append(item) }
        items.append(MenuItem("Quit Waypoint", .action { Speech.speakMessage(String(localized: "Waypoint quitting", comment: "Waypoint is about to quit")); DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { (TurnOverMenu.shared.quit ?? { NSApp.terminate(nil) })() } },
                              hint: "VoiceOver takes over everywhere. Command Control Period starts Waypoint again"))
        return items
    }

    /// Help: what is new to try, about, then the guide, updates, previous builds and uninstall (aboutItems, set by the app).
    private func helpItems() -> [MenuItem] {
        var items: [MenuItem] = []
        // Help make TurnOver (9 Nov 2026): the welcome's page about the ways to help, again, its button opening GitHub.
        if HelpMakeTurnOver.show != nil {
            items.append(MenuItem("Help make Waypoint", .action { DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { MainActor.assumeIsolated { HelpMakeTurnOver.show?() } } },
                                  hint: "The ways to help, from telling us what works to writing code, and Waypoint on GitHub"))
        }
        if let l = NewToTry.latest { items.append(MenuItem("What to test in build \(String(describing: l.build))", .submenu { NewToTry.menuItems() })) }
        items.append(MenuItem("About Waypoint", .action {
            let version = String(describing: Edition.version), build = String(describing: Edition.build)
            Speech.speakMessage(Coexist.on
                ? String(localized: "Waypoint \(version), build \(build), a screen reader for the Mac. It reads the apps you give it under Tools; with CoExist on, VoiceOver reads the rest. Feature requests and bug reports through GitHub.", comment: "About Waypoint")
                : String(localized: "Waypoint \(version), build \(build), a screen reader for the Mac. It reads the apps you give it under Tools. Feature requests and bug reports through GitHub.", comment: "About Waypoint"))
        }))
        items.append(contentsOf: aboutItems)
        return items
    }

    /// How items are read in this app (28 Oct 2026; Ash's idea, as the owner read it: the order the pieces of an
    /// announcement come in, and which are said, app by app). A list of the pieces in their spoken order; each opens
    /// a short submenu: said or not, move up, move down. Saved for this app; the Settings window keeps the default.
    private func readingOrderItem(bundle: String, name: String) -> MenuItem {
        func current() -> Config.Verbosity { config.presentation.verbosityByApp[bundle] ?? config.presentation.verbosity }
        func save(_ v: Config.Verbosity) { var t = v; t.tidy(); config.presentation.verbosityByApp[bundle] = t; config.save() }
        func title(_ piece: String, at i: Int, in v: Config.Verbosity) -> String {
            let t = Config.Verbosity.titles[piece] ?? piece
            return v.says(piece) ? String(localized: "\(String(i + 1)). \(t), said", comment: "A piece of an item's announcement in the reading order: its place and name")
                : String(localized: "\(String(i + 1)). \(t), not said", comment: "A piece of an item's announcement in the reading order: its place and name")
        }
        func list() -> [MenuItem] {
            let v = current()
            var out: [MenuItem] = []
            for (i, piece) in v.order.enumerated() {
                out.append(MenuItem(verbatim: title(piece, at: i, in: v), .submenu {
                    [MenuItem("Said", .toggle(get: { current().says(piece) }, set: { [weak self] on in
                         var v = current(); v.set(piece, said: on); save(v)
                         self?.refreshParent(with: list())   // the list under this submenu says "said" or "not said" (a review, 28 Oct 2026)
                     }), hint: "Return switches whether this piece is spoken in \(name)"),
                     MenuItem("Move up", .select { [weak self] in
                         var v = current(); guard let j = v.order.firstIndex(of: piece), j > 0 else { Speech.speakMessage(String(localized: "already first", comment: "Spoken message")); return }
                         v.order.swapAt(j, j - 1); save(v)
                         self?.popAndReplace(with: list(), index: j - 1, say: Self.movedTo(Config.Verbosity.titles[piece] ?? piece, j))
                     }, hint: "Said earlier"),
                     MenuItem("Move down", .select { [weak self] in
                         var v = current(); guard let j = v.order.firstIndex(of: piece), j < v.order.count - 1 else { Speech.speakMessage(String(localized: "already last", comment: "Spoken message")); return }
                         v.order.swapAt(j, j + 1); save(v)
                         self?.popAndReplace(with: list(), index: j + 1, say: Self.movedTo(Config.Verbosity.titles[piece] ?? piece, j + 2))
                     }, hint: "Said later")]
                }, hint: "Return: said or not, move up, move down"))
            }
            if config.presentation.verbosityByApp[bundle] != nil {
                out.append(MenuItem("Use the default order in \(name) again", .select { [weak self] in
                    config.presentation.verbosityByApp[bundle] = nil; config.save()
                    self?.replaceTop(with: list(), index: 0, say: String(localized: "the default order", comment: "Spoken message: an app's reading order back to the default"))
                }, hint: "Forgets this app's own order; the Settings window's default applies"))
            }
            return out
        }
        return MenuItem("How items are read in \(name)", .submenu { list() },
                        hint: "The pieces of an announcement in the order they are said; each can be moved or switched off, for this app only")
    }
    /// "Role is now 2nd": a piece moved in the reading order, its new place said as an ordinal.
    private static func movedTo(_ piece: String, _ n: Int) -> String {
        String(localized: "\(piece) is now \(ordinal(n))", comment: "A piece of the reading order moved: its name, then its new place (2nd)")
    }
    private static func ordinal(_ n: Int) -> String {
        let s = String(n)
        switch n % 10 {
        case 1 where n % 100 != 11: return String(localized: "\(s)st", comment: "An ordinal number: 1st, 21st")
        case 2 where n % 100 != 12: return String(localized: "\(s)nd", comment: "An ordinal number: 2nd, 22nd")
        case 3 where n % 100 != 13: return String(localized: "\(s)rd", comment: "An ordinal number: 3rd, 23rd")
        default: return String(localized: "\(s)th", comment: "An ordinal number: 4th, 11th")
        }
    }
    /// The list on top of the menu rebuilt in place (a change made from a submenu of it): back to it, at `index`.
    private func popAndReplace(with items: [MenuItem], index: Int, say: String) {
        if stack.count > 1 { stack.removeLast() }
        replaceTop(with: items, index: index, say: say)
    }
    /// The list under the top one rebuilt, its place kept (a toggle in a submenu changed what the parent shows).
    private func refreshParent(with items: [MenuItem]) {
        guard stack.count > 1 else { return }
        let parent = stack[stack.count - 2]
        stack[stack.count - 2] = (parent.title, items, max(0, min(items.count - 1, parent.index)))
    }
    private func replaceTop(with items: [MenuItem], index: Int, say: String) {
        guard !stack.isEmpty else { return }
        let top = stack.removeLast()
        stack.append((top.title, items, max(0, min(items.count - 1, index))))
        Speech.speakMessage(say)
        announce()
    }

    package func thisAppReaderItem(name: String, bundle: String) -> MenuItem {
        let turnOver = readsApp?(bundle) ?? config.applications.listedForTurnOver(bundle)
        let reader = turnOver ? "Waypoint" : "VoiceOver", other = turnOver ? "VoiceOver" : "Waypoint"
        // 10 Dec 2026: a temporary menu takeover can differ from the reader this row names.
        return MenuItem("\(name) is read by \(reader)", .action { self.switchReader?(!turnOver) },
                        hint: "Return gives it to \(other), and remembers")
    }

    private func thisAppItem() -> MenuItem? {
        guard let pid = API.focusPid, let app = NSRunningApplication(processIdentifier: pid), let bundle = app.bundleIdentifier,
              bundle != Bundle.main.bundleIdentifier else { return nil }
        let name = app.bundleIdentifier == Games.steamHelperBundle ? "Steam" : (app.localizedName ?? String(localized: "this app", comment: "An application with no name"))   // Big Picture's process, to the person: Steam
        let module = AppModuleHandler.shared.appModule(for: pid)
        let experimental = Edition.experimentalApps.contains(bundle)
        let own = module.menuItems()
        return MenuItem(experimental ? "This app: \(name), experimental support" : "This app: \(name)", .submenu {
            var items = [self.thisAppReaderItem(name: name, bundle: bundle)]
            items += own
            items.append(self.readingOrderItem(bundle: bundle, name: name))
            items.append(MenuItem("Describe the image at the cursor", .action { GlobalCommands.shared.script(named: "describeImage")?.handler(KeyboardGesture(keyCode: 0, modifiers: [], characters: "", timestamp: 0, isRepeat: false, flags: [])) },
                                  hint: "What the picture shows and any text in it"))
            if Edition.includesPlugins {
                items.append(MenuItem("Change the item I'm on", .action { DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { PluginMaker.open() } },
                                      hint: "Label it, give it a key, read it when it changes, or keep it quiet. With VoiceOver keys, VO-Slash does the same"))
            }
            // Help improve this app (7 Nov 2026): tell the project what's wrong, build the app's module with your own AI
            // or by hand, or ask for a building block. It took over from Ask for this app to be tuned, which emailed.
            items.append(MenuItem("Help improve \(name)", .submenu { HelpImprove.menuItems(pid: pid, name: name) },
                                  hint: "Tell the project what's wrong, build \(name)'s module with your AI or by hand, or ask for something Waypoint needs"))
            return items
        })
    }

    private func keysItems() -> [MenuItem] {
        [
            MenuItem("Every shortcut here", .action { GlobalCommands.openShortcutsList() }, hint: "Return runs one"),
            MenuItem("Keyboard help", .action { InputManager.toggleInputHelp() }, hint: "Each key says what it does, without doing it; VO-K turns it off again"),
            // Back (19 Oct 2026): it went with the small TurnOver of 16 Oct and stayed out when the full one came back,
            // though testers used it (a tester).
            MenuItem("My own keys", .submenu { self.userKeyItems() }, hint: "Give any key to a command or an app, or take a key away from Waypoint"),
        ]
    }

    /// Support TurnOver: opens Ko-fi, which needs no account. (GitHub Sponsors joins it as a second item once
    /// GitHub has approved the project's profile; Edition.sponsorsURL is ready for that.)
    static var supportItem: MenuItem {
        MenuItem("Support Waypoint", .action {
            NSWorkspace.shared.open(URL(string: Edition.kofiURL)!)
            Speech.speakMessage(String(localized: "Ko-fi is open in your browser", comment: "Support Waypoint opened the tip page"))
        }, hint: "Waypoint is free, made in spare time; a tip on Ko-fi helps cover its running costs. No account needed")
    }

    private func feedbackItems() -> [MenuItem] {
        var items: [MenuItem] = []
        if !Feedback.marks.isEmpty {
            let n = Feedback.marks.count
            items.append(MenuItem(n == 1 ? "Send your 1 marked moment" : "Send your \(String(n)) marked moments", .action { Self.saveFeedback(includeSpeech: true) },
                                  hint: "The moments you marked, with what Waypoint said"))
            // Marks only went with a report, so they mounted up (13 on one Mac, a tester's too, 13 Oct 2026): forget them here.
            items.append(MenuItem(n == 1 ? "Forget the 1 marked moment" : "Forget the \(String(n)) marked moments", .action {
                Feedback.clearMarks(); Speech.speakMessage(String(localized: "marked moments forgotten", comment: "Feedback: the marked moments cleared"))
            }, hint: "Starts the count again without sending anything"))
        }
        items.append(MenuItem("Send a report with what Waypoint said", .action { Self.saveFeedback(includeSpeech: true) },
                              hint: "Best for finding a problem. It includes what Waypoint said in the last 15 minutes and around your marked moments, which may be the text of emails and pages you read"))
        items.append(MenuItem("Send a report without what Waypoint said", .action { Self.saveFeedback(includeSpeech: false) },
                              hint: "Keeps what you were reading private"))
        return items
    }

    private func toolItems() -> [MenuItem] {
        var items: [MenuItem] = []
        if config.applications.perAppReaders {
            items.append(MenuItem("Apps Waypoint reads", .submenu { self.applicationItems() }, hint: "Which apps Waypoint reads, and which VoiceOver reads (readers per app, Settings, Experimental)"))
        }
        items += [
            Self.copyVoiceOverItem,
            MenuItem("Send feedback", .submenu { self.feedbackItems() }, hint: "A report in Waypoint's reports folder, and the problem form on GitHub"),
            MenuItem("Force quit an app", .action { ForceQuit.open() }, hint: "Lists the apps that are running; the Mac's own window is silent while Waypoint reads"),
        ]
        if let h = handOverItem { items.append(h) }
        if Edition.includesPlugins { items.append(MenuItem("Plugins", .submenu { self.pluginItems() }, hint: "Make, install and reload plugins")) }
        if Trackpad.available {
            items.append(MenuItem("Gesture control", .toggle(get: { Trackpad.controlOn }, set: { Trackpad.set($0) }), hint: "The trackpad's gestures: VoiceOver's, or NVDA's in the Windows style. Also Command Control Comma, G"))
        }
        // 2 Dec 2026: Mouse tracking moved here from Verbosity, next to Gesture control (Oliver: "a setting for trackpad and mouse").
        items.append(MenuItem("Mouse tracking", .toggle(get: { config.presentation.mouseTracking }, set: { config.presentation.mouseTracking = $0; MouseTracking.refresh() }), hint: "Reads what is under the mouse pointer as it moves"))
        items.append(MenuItem("Mouse reads the whole paragraph", .toggle(get: { config.presentation.mouseReadsParagraphs }, set: { config.presentation.mouseReadsParagraphs = $0 }), hint: "With mouse tracking, text in a web page is read as its whole paragraph, so bold, emphasized or linked words in it do not start a new announcement; a link is still said as a link"))
        // Until the Settings window has a Braille section (a contributor's, 21 Oct 2026), braille stays here.
        items.append(MenuItem("Braille", .submenu { self.brailleItems() }, hint: "Until braille has its section in Settings"))
        return items
    }

    static func saveFeedback(includeSpeech: Bool) {
        Speech.speakMessage(String(localized: "Saving a report", comment: "Feedback: a report is being made"))
        DispatchQueue.main.async {
            do {
                let zip = try Feedback.save(includeSpeech: includeSpeech)
                defer { Feedback.clearMarks() }   // in this report now (and in the email's text, written below)
                let name = zip.deletingPathExtension().lastPathComponent
                let where_ = includeSpeech ? String(localized: "Report saved in Waypoint's reports folder, open in Finder, as \(name). It includes what Waypoint said, which may be the text of emails and pages: issues are public, so attach it only if nothing private was read.", comment: "Feedback: where the report is, with speech; %@ is its name")
                    : String(localized: "Report saved on your Desktop, as \(name).", comment: "Feedback: where the report is; %@ is its name")
                if Feedback.compose(with: zip, includesSpeech: includeSpeech) {
                    Speech.speakMessage(String(localized: "\(where_) Waypoint's problem form is open in your browser: say what happened, and drag the report in if you like.", comment: "Feedback: %@ says where the report is"))
                } else {
                    Speech.speakMessage(String(localized: "\(where_) Report the problem at github.com/TurnOver-For-Mac/turnover/issues.", comment: "Feedback: %@ says where the report is"))
                }
            } catch {
                Speech.speakMessage(String(localized: "Could not save the report: \(error.localizedDescription)", comment: "Feedback: %@ is the error"))
            }
        }
    }

    /// The VoiceOver settings copy: one item in Settings opening out to the copy and its revert (18 Oct 2026:
    /// "should be in there… it should also open out to copy and then revert").
    static var copyVoiceOverItem: MenuItem {
        MenuItem("Copy VoiceOver settings", .submenu { [
            MenuItem("Copy", .action { VoiceOverSettings.startFlow() },
                     hint: "Your VoiceOver voice, rate, pitch, volume, verbosity and typing echo, into Waypoint. About ten seconds; VoiceOver Utility opens and closes by itself"),
            MenuItem("Revert", .action { Speech.speakMessage(VoiceOverSettings.undo()) },
                     hint: "Puts back Waypoint's settings from before the last copy"),
        ] }, hint: "Copy your VoiceOver settings into Waypoint, or revert the last copy")
    }

    /// Making, reloading and listing plugins (the plugin design notes).
    private func pluginItems() -> [MenuItem] {
        var items: [MenuItem] = []
        if let pid = API.focusPid, let app = NSRunningApplication(processIdentifier: pid), app.bundleIdentifier != Bundle.main.bundleIdentifier {
            let name = app.bundleIdentifier == Games.steamHelperBundle ? "Steam" : (app.localizedName ?? String(localized: "this app", comment: "An application with no name"))   // Big Picture's process, to the person: Steam
            for ai in PluginAI.allCases {
                items.append(MenuItem("Make a plugin for \(name) with \(ai.rawValue)", .action { PluginAI.start(ai, pid: pid) },
                                      hint: "Gives \(ai.rawValue) the window's labels, text and menus, and Waypoint's log with typing and speech left out"))
            }
            items.append(MenuItem("Write a plugin for \(name) yourself", .action { PluginAI.startByHand(pid: pid) }, hint: "A starter folder with the guide, a snapshot of the app and its menus"))
        }
        items.append(MenuItem("Plugin library", .action { DispatchQueue.main.async { PluginLibrary.open() } }, hint: "Plugins others have made, checked and signed; each says what it can do before it installs"))
        if Edition.includesPluginScripts {
            items.append(MenuItem("NVDA add-ons", .submenu { NVDAStoreMenu.items() }, hint: "Find an add-on in NVDA's store and convert it into a draft plugin for your own AI tool or you to finish. Asks NVDA's store only after you agree"))
        }
        items.append(MenuItem("Open the plugin guide", .action { DispatchQueue.main.async { PluginAI.openGuide() } }))
        if Trackpad.available {
            items.append(MenuItem("Gesture control", .toggle(get: { Trackpad.controlOn }, set: { Trackpad.set($0) }), hint: "The trackpad's gestures: VoiceOver's, or NVDA's in the Windows style. Also Command Control Comma, G; or hold the Waypoint key and turn two fingers, clockwise for on"))
        }
        // 2 Dec 2026: Mouse tracking moved here from Verbosity, next to Gesture control (Oliver: "a setting for trackpad and mouse").
        items.append(MenuItem("Mouse tracking", .toggle(get: { config.presentation.mouseTracking }, set: { config.presentation.mouseTracking = $0; MouseTracking.refresh() }), hint: "Reads what is under the mouse pointer as it moves"))
        items.append(MenuItem("Mouse reads the whole paragraph", .toggle(get: { config.presentation.mouseReadsParagraphs }, set: { config.presentation.mouseReadsParagraphs = $0 }), hint: "With mouse tracking, text in a web page is read as its whole paragraph, so bold, emphasized or linked words in it do not start a new announcement; a link is still said as a link"))
        if PluginTry.anyConsent {
            items.append(MenuItem("Stop AIs trying keys", .action { PluginTry.revokeAll() }, hint: "Making a plugin let an AI try keys in that app for three hours; this ends it now"))
        }
        items.append(MenuItem("Install my plugin from its folder", .action { DispatchQueue.main.async { PluginAI.installStarter() } }, hint: "The starter folder you are writing in"))
        items.append(MenuItem("Install a plugin from the clipboard", .action { DispatchQueue.main.async { PluginAI.installFromClipboard() } }))
        items.append(MenuItem("Reload plugins", .action {
            ProfileStore.shared.reload(force: true)
            let all = ProfileStore.shared.plugins
            let bad = all.filter { $0.error != nil }.count
            let good = all.count - bad
            let loaded = good == 1 ? String(localized: "1 plugin loaded", comment: "Plugins reloaded") : String(localized: "\(String(good)) plugins loaded", comment: "Plugins reloaded")
            Speech.speakMessage(bad > 0 ? String(localized: "\(loaded), \(String(bad)) with problems", comment: "Plugins reloaded: %1$@ says how many loaded, %2$@ how many have problems") : loaded)
        }))
        if Edition.includesPluginScripts { items += ScriptPlugins.menuItems() }   // each script's state, and developer mode for scripts
        for (file, reason) in Recipes.problems { items.append(MenuItem("Recipe \(file) does not load: \(reason)", .action {})) }
        for p in ProfileStore.shared.plugins {
            if let m = p.manifest {
                // The app's name when it isn't running too (the list said "for com.bambulab.bambu-studio"), and the
                // library's author for a library plugin, as the library itself said (14 Oct 2026).
                let apps = m.worksEverywhere ? String(localized: "every app", comment: "A plugin that works in every app, in the Plugins menu: after \"for\"")
                    : m.apps.map { b in NSRunningApplication.runningApplications(withBundleIdentifier: b).first?.localizedName ?? Self.appName(for: b) }.joined(separator: ", ")
                let folder = p.folder
                let author = PluginLibrary.receipt(folder)?.author ?? m.author
                var title = String(localized: "\(m.name) \(String(describing: m.version)), for \(apps)", comment: "A plugin: its name, version and apps")
                if let author { title += String(localized: ", by \(author)", comment: "A plugin's author, after its name") }
                if let view = p.profile?.view { title += String(localized: ", a \(String(describing: view.kind)) view", comment: "A plugin's kind of view (chat, media)") }
                // A fix that ships inside TurnOver (Resources/fixes) can't be moved out of the app: no Remove for it.
                let shipped = ProfileStore.shippedFixes.map { folder.path.hasPrefix($0.path) } ?? false
                if shipped { title += String(localized: ", comes with Waypoint", comment: "A plugin that ships inside Waypoint") }
                items.append(MenuItem(verbatim: title, .submenu {
                    var sub: [MenuItem] = [
                    MenuItem("About", .action {
                        let p2 = ProfileStore.shared.plugins.first { $0.manifest?.id == m.id }?.profile
                        let n = (p2?.labels?.count ?? 0, p2?.keys?.count ?? 0, p2?.watch?.count ?? 0)
                        Speech.speakMessage(String(localized: "\(m.description ?? m.name). \(String(n.0)) labels, \(String(n.1)) keys, \(String(n.2)) watched.", comment: "About a plugin: its description, then what it has"))
                    }),
                    ]
                    // With plugin scripts on (stage B, 16 Nov 2026): the plugin's options, and who to tell about a problem with it.
                    if Edition.includesPluginScripts { sub += ScriptPlugins.pluginItems(for: m) }
                    if !shipped { sub.append(MenuItem("Remove", .action { Self.removePlugin(at: folder, name: m.name) }, hint: "Moves it to the Trash; put it back from there to have it again")) }
                    return sub
                }))
            } else {
                let folder = p.folder
                items.append(MenuItem("\(p.folder.lastPathComponent): does not load. \(p.error ?? "")", .submenu {[
                    MenuItem("Remove", .action { Self.removePlugin(at: folder, name: folder.lastPathComponent) }, hint: "Moves it to the Trash"),
                ]}))
            }
        }
        return items
    }

    /// Removing a plugin, as NVDA's add-on store does (14 Oct 2026: build 19's library could install but nothing
    /// could take a plugin away). To the Trash, not deleted, so it can be put back; then the plugins are reloaded.
    static func removePlugin(at folder: URL, name: String) {
        guard folder.deletingLastPathComponent().standardizedFileURL == ProfileStore.folder.standardizedFileURL else {
            Log.warning("plugin remove refused: \(folder.lastPathComponent) is not in the plugins folder"); return
        }
        do {
            try FileManager.default.trashItem(at: folder, resultingItemURL: nil)
            Log.io("plugin removed to the Trash: \(folder.lastPathComponent)")
            ProfileStore.shared.reload(force: true, quiet: true)
            shared.close()
            Speech.speakMessage(String(localized: "\(name) removed. It is in the Trash.", comment: "A plugin removed: %@ is its name"))
        } catch {
            Log.warning("plugin remove failed: \(folder.lastPathComponent): \(error.localizedDescription)")
            Speech.speakMessage(String(localized: "\(name) could not be removed: \(error.localizedDescription)", comment: "A plugin not removed: %1$@ is its name, %2$@ the error"))
        }
    }

    /// Installed by the app: applying "open at login" and "show in the menu bar" is the Mac layer's job.
    public var onGeneralChanged: (() -> Void)?
    /// Which applications TurnOver leads in: the listed ones and every regular application running now.
    private func applicationItems() -> [MenuItem] {
        // Each app is in one list or another, so where it is says who reads it (docs/MENU-PLAN.md).
        var items: [MenuItem] = []
        if let app = AppRequest.frontApp, let bundle = app.bundleIdentifier {
            let turnOver = readsApp?(bundle) ?? config.applications.listedForTurnOver(bundle)
            let reader = turnOver ? "Waypoint" : "VoiceOver", other = turnOver ? "VoiceOver" : "Waypoint"
            let front = app.localizedName ?? String(localized: "The app in front", comment: "The application in front, when it has no name")
            items.append(MenuItem("\(front), the app in front: read by \(reader)", .action { self.switchReader?(!turnOver) },
                                  hint: "Return gives it to \(other)"))
        }
        items.append(MenuItem("Switch between Waypoint and VoiceOver as I change apps", .toggle(get: { config.applications.automaticHandOver }, set: { config.applications.automaticHandOver = $0 })))
        // Who reads, everywhere at once (wishlist 2): also Command Control Comma, then A.
        items.append(MenuItem("Who reads", .cycle(options: Config.Applications.leadModes.map(Config.Applications.leadModeName),
            get: { Config.Applications.leadModes.firstIndex(of: config.applications.leadMode) ?? 0 },
            set: { i in config.applications.leadMode = Config.Applications.leadModes[i]; config.save(); self.leadModeChanged?() }),
            hint: "Waypoint in its apps, Waypoint everywhere, or VoiceOver everywhere. Command Control Comma, then A, does this anywhere"))
        let installed = Self.installedApps()
        func name(_ b: String) -> String {
            if let n = (Edition.supportedApps + Edition.devApps).first(where: { $0.bundle == b })?.name { return Self.plainName(n) }
            return installed.first { $0.0 == b }?.1 ?? NSRunningApplication.runningApplications(withBundleIdentifier: b).first?.localizedName ?? Self.appName(for: b)
        }
        func move(_ b: String, toTurnOver: Bool) -> MenuItem.Kind {
            .action {
                // The current mode's own list (code review, 13 Oct: these menus only ever changed the apps-mode list).
                guard config.applications.leadMode != "voiceover" else {
                    Speech.speakMessage(String(localized: "VoiceOver reads everywhere. Change Who reads first.", comment: "Moving an app between readers when VoiceOver reads everything")); return
                }
                config.applications.give(b, toTurnOver: toTurnOver)
                config.save()
                let reader = toTurnOver ? "Waypoint" : "VoiceOver"
                Speech.speakMessage(String(localized: "\(name(b)): \(reader) reads it now", comment: "An app moved to a reader: %1$@ is the app, %2$@ Waypoint or VoiceOver"))
            }
        }
        let apps = config.applications
        // Every app the lists know of, and every installed one, shown by who reads it in this mode.
        let known = Set(apps.leadBundles + apps.voiceOverBundles + installed.map(\.0) + (Edition.supportedApps + Edition.devApps).map(\.bundle))
        let byTurnOver = known.filter { b in b != Bundle.main.bundleIdentifier && apps.listedForTurnOver(b)
            && (apps.leadMode == "apps" || NSWorkspace.shared.urlForApplication(withBundleIdentifier: b) != nil) }
            .sorted { name($0).lowercased() < name($1).lowercased() }
        items.append(MenuItem(byTurnOver.count == 1 ? "Read by Waypoint, 1 app" : "Read by Waypoint, \(String(byTurnOver.count)) apps", .submenu {
            byTurnOver.isEmpty ? [MenuItem("None yet", .action {})] : byTurnOver.map { b in
                MenuItem(verbatim: Edition.isVerified(b) ? name(b) : String(localized: "\(name(b)), not yet checked", comment: "An app not yet checked with Waypoint"), move(b, toTurnOver: false),
                         hint: String(localized: "Return gives it to VoiceOver", comment: "A hint in the Waypoint menu"))
            }
        }))
        let supported = (Edition.supportedApps + Edition.devApps).filter { a in
            !apps.listedForTurnOver(a.bundle) && NSWorkspace.shared.urlForApplication(withBundleIdentifier: a.bundle) != nil
        }
        items.append(MenuItem(supported.count == 1 ? "Read by VoiceOver, supported, 1 app" : "Read by VoiceOver, supported, \(String(supported.count)) apps", .submenu {
            supported.isEmpty ? [MenuItem("None: Waypoint reads them all", .action {})] : supported.map { a in
                MenuItem(verbatim: a.name.contains("preview") ? String(localized: "\(Self.plainName(a.name)), preview", comment: "An app Waypoint reads as a preview") : Self.plainName(a.name), move(a.bundle, toTurnOver: true),
                         hint: String(localized: "Return gives it to Waypoint", comment: "A hint in the Waypoint menu"))
            }
        }, hint: "Apps Waypoint works with, which VoiceOver reads for now"))
        let others = installed.filter { !Edition.isVerified($0.0) && !apps.listedForTurnOver($0.0) }
        items.append(MenuItem("Other apps on this Mac, \(String(others.count))", .submenu {
            others.sorted { $0.1.lowercased() < $1.1.lowercased() }.map { a in
                MenuItem(verbatim: a.1, move(a.0, toTurnOver: true), hint: String(localized: "Not yet checked with Waypoint; it may read badly. Return gives it to Waypoint", comment: "A hint in the Waypoint menu"))
            }
        }, hint: "Not yet checked with Waypoint. Type the start of a name to move to it"))
        items += requestItem()
        return items
    }

    /// "Finder (preview, off until you turn it on)" as a name: "Finder".
    static func plainName(_ n: String) -> String {
        n.range(of: " (").map { String(n[..<$0.lowerBound]) } ?? n
    }

    /// The beta's unverified apps (6 Oct 2026): any app that is open, and any already given to TurnOver, can be
    /// switched to TurnOver to try. VoiceOver leads in them unless chosen; TurnOver's general reading applies, with no
    /// app-specific work, so some read badly.
    /// Bundle identifier and name of apps in the supplied roots, or the standard Applications folders.
    public static func installedApps(in roots: [URL]? = nil) -> [(String, String)] {
        let fm = FileManager.default
        let roots = roots ?? ["/Applications", "/System/Applications", NSHomeDirectory() + "/Applications"].map { URL(fileURLWithPath: $0) }
        var out: [(String, String)] = []
        func entries(in directory: URL) -> [URL] {
            let keys: Set<URLResourceKey> = [.isHiddenKey, .isSymbolicLinkKey]
            return ((try? fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: Array(keys))) ?? []).filter { url in
                let values = try? url.resourceValues(forKeys: keys)
                guard values?.isHidden == true else { return true }
                // Safari's Applications entry is a hidden link to a visible app on the system volume.
                guard url.pathExtension == "app", !url.lastPathComponent.hasPrefix("."), values?.isSymbolicLink == true else { return false }
                return (try? url.resolvingSymlinksInPath().resourceValues(forKeys: [.isHiddenKey]).isHidden) == false
            }
        }
        func add(_ url: URL) {
            guard url.pathExtension == "app", let b = Bundle(url: url)?.bundleIdentifier, b != Bundle.main.bundleIdentifier,
                  !out.contains(where: { $0.0 == b }) else { return }
            out.append((b, fm.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")))
        }
        for root in roots {
            for u in entries(in: root) {
                if u.pathExtension == "app" { add(u) }
                else if (try? u.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true {
                    for v in entries(in: u) where v.pathExtension == "app" { add(v) }
                }
            }
        }
        return out
    }

    /// Last in the list: ask for the application in front to be supported (AppRequest).
    private func requestItem() -> [MenuItem] {
        guard let app = AppRequest.frontApp, !Edition.isVerified(app.bundleIdentifier ?? "") else { return [] }   // only for an app not yet supported
        return [MenuItem("Ask for \(app.localizedName ?? String(localized: "this app", comment: "An application with no name")) to be tuned", .action { AppRequest.request() }, hint: "Finds what the app is built with and writes the request for you, by email.")]
    }

    private static func appName(for bundle: String) -> String {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle) { return FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "") }
        return bundle
    }

    /// Braille: the table (macOS's own, the ones VoiceOver offers) and the word at the cursor.
    private func brailleItems() -> [MenuItem] {
        let current = BrailleOutput.tableIdentifier
        var tables = TOBrailleTranslatorTables.forUser()
        if tables.isEmpty { tables = [("", String(localized: "Computer braille", comment: "A braille table"))] }
        return [
            MenuItem("Bluetooth displays", .toggle(get: { config.braille.bluetooth }, set: {
                config.braille.bluetooth = $0
                if $0 { Speech.speakMessage(String(localized: "Looking for a paired braille display. macOS may ask whether Waypoint can use Bluetooth.", comment: "Bluetooth braille displays turned on")); BrailleDisplays.shared.lookNow() }
            })),
            MenuItem("Braille table", .submenu {
                @MainActor func item(_ t: (id: String, name: String)) -> MenuItem {
                    MenuItem(verbatim: t.id == current ? String(localized: "\(t.name), current", comment: "The braille table in use") : t.name, .select {
                        config.braille.table = t.id; config.save(); Braille.refreshSoon()
                        Speech.speakMessage(t.name)
                    })
                }
                return tables.map(item) + [MenuItem("Other languages", .submenu {
                    TOBrailleTranslatorTables.otherLanguages().map { lang in MenuItem(verbatim: lang.language, .submenu { lang.tables.map(item) }) }
                })]
            }),
            MenuItem("Typing on the braille keyboard", .cycle(options: [String(localized: "contracted, a word at a time", comment: "A choice in the Waypoint menu"), String(localized: "uncontracted, letter by letter", comment: "A choice in the Waypoint menu")],
                get: { config.braille.contractedInput ? 0 : 1 }, set: { config.braille.contractedInput = $0 == 0 })),
            MenuItem("Speak braille typing", .cycle(options: [String(localized: "words", comment: "A choice in the Waypoint menu"), String(localized: "characters", comment: "A choice in the Waypoint menu"), String(localized: "characters and words", comment: "A choice in the Waypoint menu"), String(localized: "off", comment: "A choice in the Waypoint menu")],
                get: { ["words", "characters", "both", "off"].firstIndex(of: config.braille.inputEcho) ?? 0 },
                set: { config.braille.inputEcho = ["words", "characters", "both", "off"][$0] })),
            MenuItem("Messages", .submenu { [
                MenuItem("Messages on the display", .cycle(options: [String(localized: "for a time", comment: "A choice in the Waypoint menu"), String(localized: "until a key is pressed", comment: "A choice in the Waypoint menu"), String(localized: "off", comment: "A choice in the Waypoint menu")],
                    get: { ["timeout", "indefinitely", "off"].firstIndex(of: config.braille.showMessages) ?? 0 },
                    set: { config.braille.showMessages = ["timeout", "indefinitely", "off"][$0] })),
                MenuItem("How long", .number(get: { Double(config.braille.messageSeconds) }, set: { config.braille.messageSeconds = Int($0) },
                    step: 1, min: 1, max: 30, format: { Int($0.rounded()) == 1 ? String(localized: "1 second", comment: "A time") : String(localized: "\(Int($0.rounded())) seconds", comment: "A time") }), hint: "For each display's width of message"),
            ] }),
            MenuItem("Keep words whole", .toggle(get: { config.braille.wordWrap }, set: { config.braille.wordWrap = $0; Braille.refreshSoon() }), hint: "A word is not split across the end of the display"),
            MenuItem("Cursor", .submenu { [
                MenuItem("Show the cursor", .toggle(get: { config.braille.showCursor }, set: { config.braille.showCursor = $0; Braille.refreshSoon() })),
                MenuItem("Blink", .toggle(get: { config.braille.blinkCursor }, set: { config.braille.blinkCursor = $0; Braille.refreshSoon() })),
                MenuItem("Blink rate", .number(get: { Double(config.braille.blinkRateMs) }, set: { config.braille.blinkRateMs = Int($0) },
                    step: 100, min: 200, max: 2000, format: { String(localized: "\(String(Int($0.rounded()))) milliseconds", comment: "A time") })),
                MenuItem("Shape", .cycle(options: [String(localized: "dots 7 and 8", comment: "A choice in the Waypoint menu"), String(localized: "dot 8", comment: "A choice in the Waypoint menu"), String(localized: "all dots", comment: "A choice in the Waypoint menu")],
                    get: { ["78", "8", "all"].firstIndex(of: config.braille.cursorShape) ?? 0 },
                    set: { config.braille.cursorShape = ["78", "8", "all"][$0]; Braille.refreshSoon() })),
                MenuItem("Selection with dots 7 and 8", .toggle(get: { config.braille.showSelection }, set: { config.braille.showSelection = $0; Braille.refreshSoon() })),
            ] }),
            MenuItem("Stop speech while panning", .toggle(get: { config.braille.interruptSpeechWhileScrolling }, set: { config.braille.interruptSpeechWhileScrolling = $0 })),
            MenuItem("Show the word at the cursor uncontracted", .toggle(get: { config.braille.expandAtCursor }, set: { config.braille.expandAtCursor = $0; Braille.refreshSoon() })),
        ]
    }

    /// The keyboard commands editor (NVDA's Input Gestures; VoiceOver's Keyboard and NumPad Commanders).
    private func userKeyItems() -> [MenuItem] {
        var items = [
            MenuItem("Give a key to a command", .action { [weak self] in self?.chooseCommandForKey() }),
            MenuItem("Give a key to open an app", .action { [weak self] in self?.chooseAppForKey() }, hint: "Right Option keys work, as in VoiceOver's Keyboard Commander"),
            MenuItem("Take a key away from Waypoint, so it goes to the app", .action { Self.captureKey(prompt: String(localized: "Press the key to take away", comment: "Taking a key away from Waypoint")) { g in
                let had = ScriptHandler.findScript(for: g)?.description
                UserGestures.set(g, to: .removed)
                let key = UserGestures.spoken(UserGestures.storedIdentifier(of: g))
                Speech.speakMessage(had.map { String(localized: "\(key) now goes to the application; it was: \($0)", comment: "A key taken away: %1$@ is the key, %2$@ what it did") }
                    ?? String(localized: "\(key) now goes to the application", comment: "A key taken away: %@ is the key"))
            } }),
        ]
        let mine = config.keyboard.userGestures.sorted { $0.key < $1.key }
        if mine.isEmpty { items.append(MenuItem("No keys of your own yet", .action {})) }
        for (id, stored) in mine {
            guard let t = UserGestures.Target(stored) else { continue }
            items.append(MenuItem("\(UserGestures.spoken(id)): \(UserGestures.describe(t)). Return to remove", .select {
                UserGestures.clear(id); Speech.speakMessage(String(localized: "\(UserGestures.spoken(id)) is back to Waypoint's own", comment: "A key of your own removed: %@ is the key"))
            }))
        }
        return items
    }

    private func chooseCommandForKey() {
        let commands = UserGestures.availableCommands()
        let items = commands.map { s in MenuItem(verbatim: "\(s.description) (\(s.categoryName))", .action { [weak self] in
            Self.captureKey(prompt: String(localized: "Press the key for: \(s.description)", comment: "Giving a key to a command: %@ is the command")) { [weak self] g in
                UserGestures.set(g, to: .script(s.name))
                Speech.speakMessage(String(localized: "\(UserGestures.spoken(UserGestures.storedIdentifier(of: g))) now: \(s.description)", comment: "A key given to a command: %1$@ is the key, %2$@ the command"))
                // The list again, for the next key; Escape leaves it (a tester, 20 Oct 2026: it closed after each one).
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { self?.chooseCommandForKey() }
            }
        }) }
        openChooser("Commands here", items: items)
    }

    private func chooseAppForKey() {
        let apps = Self.installedApps().sorted { $0.1.lowercased() < $1.1.lowercased() }
        let items = apps.map { a in MenuItem(verbatim: a.1, .action { [weak self] in
            Self.captureKey(prompt: String(localized: "Press the key to open \(a.1). Right Option and a letter, as VoiceOver's Keyboard Commander, is a good choice", comment: "Giving a key to an app: %@ is the app")) { [weak self] g in
                UserGestures.set(g, to: .app(a.0))
                Speech.speakMessage(String(localized: "\(UserGestures.spoken(UserGestures.storedIdentifier(of: g))) now opens \(a.1)", comment: "A key given to an app: %1$@ is the key, %2$@ the app"))
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { self?.chooseAppForKey() }
            }
        }) }
        openChooser("Applications", items: items)
    }

    /// What is said when a key is waited for: with hints off, the prompt alone; with hints on, "Escape to cancel" after it.
    public static func spokenKeyPrompt(_ prompt: String, hints: Bool) -> String {
        hints ? String(localized: "\(prompt). Escape to cancel", comment: "Waiting for a key: %@ says which") : prompt
    }

    /// Wait for the next key, after the prompt; Escape cancels.
    static func captureKey(prompt: String, _ done: @escaping (KeyboardGesture) -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
            Speech.speakMessage(spokenKeyPrompt(prompt, hints: config.presentation.speakHints))
            InputManager.captureNext = { g in
                guard let g else { Speech.speakMessage(String(localized: "cancelled", comment: "Waiting for a key, cancelled with Escape")); return }
                done(g)
            }
        }
    }

    /// VO-V, VoiceOver's Verbosity rotor: punctuation, item details and hints, in one short list.
    public func openVerbosity() {
        openList("Verbosity", items: [
            MenuItem("Punctuation level", .cycle(options: SymbolLevel.allCases.map(\.name), get: { config.speech.symbolLevel.rawValue }, set: { config.speech.symbolLevel = SymbolLevel(rawValue: $0)! })),
        ] + presentationItems())
    }

    private func presentationItems() -> [MenuItem] {
        [
            MenuItem("Help text of items", .toggle(get: { config.presentation.reportObjectDescriptions }, set: { config.presentation.reportObjectDescriptions = $0 })),
            MenuItem("Say which plugin an app has as it comes to the front", .toggle(get: { config.presentation.announcePlugins }, set: { config.presentation.announcePlugins = $0 })),
            MenuItem("Each item's keyboard shortcut", .toggle(get: { config.presentation.reportKeyboardShortcuts }, set: { config.presentation.reportKeyboardShortcuts = $0 })),
            MenuItem("Position, such as 3 of 10", .toggle(get: { config.presentation.reportObjectPositionInformation }, set: { config.presentation.reportObjectPositionInformation = $0 })),
            MenuItem("Hints after a pause", .toggle(get: { config.presentation.speakHints }, set: { config.presentation.speakHints = $0 }), hint: "What you can do with an item"),
            MenuItem("Progress bars", .cycle(options: [String(localized: "beep", comment: "A choice in the Waypoint menu"), String(localized: "speak the percentage", comment: "A choice in the Waypoint menu"), String(localized: "beep and speak", comment: "A choice in the Waypoint menu"), String(localized: "off", comment: "A choice in the Waypoint menu")],
                get: { ProgressOutput.modes.firstIndex(of: config.presentation.progressBars) ?? 0 },
                set: { config.presentation.progressBars = ProgressOutput.modes[$0] }), hint: "Beeps that rise in pitch as a progress bar moves, the percentage spoken, both, or nothing"),
            // A tester T, 7 Oct 2026: "AppleVis, heading level 1", as VoiceOver, rather than NVDA's "heading level 1, AppleVis".
            MenuItem("Heading, link and button: when to say them", .cycle(options: [String(localized: "by keyboard style", comment: "A choice in the Waypoint menu"), String(localized: "before the words, as NVDA", comment: "A choice in the Waypoint menu"), String(localized: "after the words, as VoiceOver", comment: "A choice in the Waypoint menu")],
                get: { ["auto", "before", "after"].firstIndex(of: config.documentFormatting.roleOrder) ?? 0 },
                set: { config.documentFormatting.roleOrder = ["auto", "before", "after"][$0] }), hint: "By keyboard style: after the words in the Mac style, before them in the Windows style"),
        ]
    }
}
