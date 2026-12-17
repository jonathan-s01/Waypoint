// SPDX-License-Identifier: GPL-3.0-or-later
// Waypoint's recipe editor (17 Dec 2026): VO-H R lists what is in the window of the app in front, the most likely
// places first (landmarks, lists, outlines, tables, text areas, then the rest), and a recipe is made by hand from it.
// Return makes an element a part of the app's recipe, or takes it out; Shift Up and Down move a part earlier or later
// (Tab goes round the parts in that order); R names a part; D says what an element is and how it would be found.
// Parts come first in the list, in order; the rest follow, ranked. Question mark says the keys. Escape saves.
//
// It writes the "view" of the user's own plugin for the app (PluginMaker's "My changes for <app>", folder my-<bundle>),
// which replaces the built-in recipe for that app. An app that has a recipe opens with its parts already marked, and
// anything the recipe has besides its parts (alternates) is kept. Panes recipes only: a chat or media recipe is
// refused, since this list cannot describe those.
import Foundation
import AppKit
import ApplicationServices
import TurnOverAX

/// Which elements are likely places and what a part is called, pure.
nonisolated public enum RecipeEditorLogic {
    public struct Candidate: Sendable {
        public var role: String
        public var subrole: String
        public var name: String
        public var identifier: String
        /// The element's share of the window, 0 to 1.
        public var areaFraction: Double
        public init(role: String, subrole: String = "", name: String = "", identifier: String = "", areaFraction: Double = 0) {
            self.role = role; self.subrole = subrole; self.name = name; self.identifier = identifier; self.areaFraction = areaFraction
        }
    }

    static func roleScore(role: String, subrole: String) -> Int {
        if subrole.hasPrefix("AXLandmark") { return 100 }
        switch role {
        case "AXOutline", "AXTable", "AXBrowser": return 90
        case "AXList", "AXTextArea", "AXWebArea": return 85
        case "AXTabGroup", "AXToolbar": return 70
        case "AXSplitGroup", "AXSheet", "AXDrawer": return 60
        case "AXScrollArea", "AXTextField", "AXSearchField", "AXComboBox": return 55
        case "AXGroup", "AXRadioGroup": return 40
        case "AXHeading": return 30
        case "AXButton", "AXPopUpButton", "AXMenuButton", "AXCheckBox", "AXRadioButton", "AXSlider", "AXIncrementor", "AXDisclosureTriangle": return 20
        case "AXStaticText", "AXLink": return 12
        case "AXImage": return 5
        default: return 10
        }
    }

    /// An identifier the app set itself (not one AppKit made up, which changes).
    static func steady(_ id: String) -> Bool { !id.isEmpty && !id.hasPrefix("_NS:") && !id.hasPrefix("NS") }

    /// Higher is more likely to be a part: what it is, then whether it can be found again (an identifier, a name),
    /// then how much of the window it fills.
    public static func score(_ c: Candidate) -> Int {
        roleScore(role: c.role, subrole: c.subrole)
            + (steady(c.identifier) ? 15 : 0)
            + (c.name.isEmpty ? 0 : 10)
            + min(20, Int(c.areaFraction * 40))
    }

    /// An element that is nothing to jump to: no name, no identifier, a small control or line of text.
    public static func isNoise(_ c: Candidate) -> Bool {
        c.name.isEmpty && c.identifier.isEmpty && roleScore(role: c.role, subrole: c.subrole) < 40 && c.areaFraction < 0.02
    }

    /// The indices of `scores` from the highest score down; equal scores keep their order (layout order).
    public static func ranked(_ scores: [Int]) -> [Int] {
        scores.indices.sorted { scores[$0] != scores[$1] ? scores[$0] > scores[$1] : $0 < $1 }
    }

    /// The item at `i` swapped `step` places on; the new place, or nil at either end.
    public static func move<T>(_ items: inout [T], from i: Int, by step: Int) -> Int? {
        let j = i + step
        guard items.indices.contains(i), items.indices.contains(j) else { return nil }
        items.swapAt(i, j)
        return j
    }

    /// A part's first name: the element's own, else what it is.
    public static func partName(name: String, role: String) -> String {
        let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return n.isEmpty ? role : n
    }

    /// The recipe view for these parts, with what else the app's recipe had kept.
    public static func view(parts: [RecipeView.Panes.Part], alternates: [RecipeView.Panes.Alternate]?) -> RecipeView {
        RecipeView(kind: "panes", panes: .init(parts: parts, alternates: alternates))
    }

    /// A match said in words, for a part whose element is not on screen.
    public static func words(_ m: ElementMatch) -> String {
        var out: [String] = []
        if let r = m.role { out.append("role \(r)") }
        if let v = m.identifier { out.append("identifier \(v)") }
        if let v = m.title { out.append("title \(v)") }
        if let v = m.description { out.append("description \(v)") }
        if let v = m.help { out.append("tooltip \(v)") }
        if m.unnamed == true { out.append("no name") }
        if let a = m.any, !a.isEmpty { out.append("any of \(a.count) matches") }
        if m.inside != nil { out.append("inside another part") }
        if let n = m.nth { out.append("number \(n)") }
        return out.isEmpty ? "no conditions" : out.joined(separator: ", ")
    }
}

enum RecipeEditor {
    nonisolated struct Row: Sendable {
        var ref: AXUIElement
        var role: String
        var subrole: String
        var name: String
        var identifier: String
        var depth: Int
        var score: Int
    }

    nonisolated struct Snapshot: Sendable {
        var rows: [Row]
        /// The rows, best first.
        var order: [Int]
        /// For each part of the app's recipe, the row it is, nil when it is not in the window now.
        var partRows: [Int?]
        var truncated: Bool
    }

    private struct Part {
        var part: RecipeView.Panes.Part
        var row: Int?
    }

    private enum Entry: Equatable {
        case part(Int)
        case row(Int)
    }

    private struct Session {
        var bundle: String
        var appName: String
        var pid: pid_t
        var rows: [Row]
        var order: [Int]
        var parts: [Part]
        var alternates: [RecipeView.Panes.Alternate]?
        var generation: Int
        var changed = false
    }

    private static var session: Session?
    private static var walkCounter = 0
    private static let walkQueue = DispatchQueue(label: "turnover.recipeeditor", qos: .userInitiated)
    nonisolated private static let walkDeadline: TimeInterval = 2.5
    nonisolated private static let walkCap = 6000
    /// How many unmarked elements are listed: the rest is noise a person would not scroll to.
    nonisolated private static let listCap = 400

    // MARK: The walk

    nonisolated private static func frame(of value: AnyObject?) -> CGRect {
        guard let value, CFGetTypeID(value) == AXValueGetTypeID() else { return .zero }
        var r = CGRect.zero
        return AXValueGetValue(value as! AXValue, .cgRect, &r) ? r : .zero
    }

    /// The window level by level (a deep app would use the cap before its bars otherwise), with a deadline and a cap;
    /// the rows of a list are not entered. Off the main thread. Existing parts are found again here too.
    nonisolated static func walk(root: AXUIElement, pid: pid_t, parts: [RecipeView.Panes.Part]) -> Snapshot {
        let names = [kAXRoleAttribute, kAXSubroleAttribute, kAXTitleAttribute, kAXDescriptionAttribute, kAXHelpAttribute, kAXPlaceholderValueAttribute,
                     kAXIdentifierAttribute, "AXFrame", kAXChildrenAttribute]
        let noRows: Set<String> = ["AXTable", "AXOutline", "AXList", "AXBrowser"]
        let started = Date()
        var rows: [Row] = [], fractions: [Double] = []
        var queue: [(AXUIElement, Int)] = [(root, 0)]
        var head = 0, window = CGRect.zero, truncated = false
        while head < queue.count {
            if rows.count >= walkCap || Date().timeIntervalSince(started) > walkDeadline { truncated = true; break }
            let (e, depth) = queue[head]
            head += 1
            let a = e.attrs(names)
            let role = a[kAXRoleAttribute] as? String ?? "?"
            let f = frame(of: a["AXFrame"])
            if depth == 0 { window = f }
            else {
                var name = [kAXTitleAttribute, kAXDescriptionAttribute, kAXHelpAttribute, kAXPlaceholderValueAttribute].lazy
                    .compactMap { (a[$0] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) }.first { !$0.isEmpty } ?? ""
                if name.count > 80 { name = String(name.prefix(80)) }
                let windowArea = max(1, window.width * window.height)
                rows.append(Row(ref: e, role: role, subrole: a[kAXSubroleAttribute] as? String ?? "", name: name,
                                identifier: a[kAXIdentifierAttribute] as? String ?? "", depth: depth, score: 0))
                fractions.append(Double(f.width * f.height / windowArea))
            }
            if AreaMap.leafRoles.contains(role) || noRows.contains(role) { continue }
            for k in (a[kAXChildrenAttribute] as? [AXUIElement]) ?? [] { queue.append((k, depth + 1)) }
        }
        for i in rows.indices {
            rows[i].score = RecipeEditorLogic.score(.init(role: rows[i].role, subrole: rows[i].subrole, name: rows[i].name,
                                                          identifier: rows[i].identifier, areaFraction: fractions[i]))
        }
        let partRows: [Int?] = parts.map { p in
            guard let hit = ElementMatcher.find(p.match, pid: pid, limit: 1, budget: 0.8).first else { return nil }
            return rows.firstIndex { $0.ref.isSame(hit) }
        }
        let keep = Set(partRows.compactMap { $0 })
        let candidates = rows.indices.filter { i in
            keep.contains(i) || !RecipeEditorLogic.isNoise(.init(role: rows[i].role, subrole: rows[i].subrole, name: rows[i].name,
                                                                 identifier: rows[i].identifier, areaFraction: fractions[i]))
        }
        let ranked = RecipeEditorLogic.ranked(candidates.map { rows[$0].score }).map { candidates[$0] }
        return Snapshot(rows: rows, order: Array(ranked.prefix(listCap)), partRows: partRows, truncated: truncated)
    }

    // MARK: Opening

    static func open() {
        guard Edition.includesPlugins else { Speech.speakMessage(String(localized: "Plugins are not on in this version", comment: "Spoken message")); return }
        guard let pid = API.focusPid, let app = PluginMaker.app(pid) else {
            Speech.speakMessage(String(localized: "no app in front", comment: "Spoken message")); return
        }
        guard app.bundle != Bundle.main.bundleIdentifier else {
            Speech.speakMessage(String(localized: "Waypoint's own windows cannot be changed", comment: "Spoken message")); return
        }
        let existing = Recipes.recipe(for: app.bundle)
        if let kind = existing?.view.kind, kind != "panes" {
            Speech.speakMessage(String(localized: "\(app.name) has a \(kind) recipe. The recipe editor changes panes recipes only", comment: "Spoken message: %1$@ is the app, %2$@ the kind of recipe"))
            return
        }
        let ax = AXUIElementCreateApplication(pid)
        guard let root = API.focusObject?.element.element(kAXWindowAttribute) ?? ax.element(kAXFocusedWindowAttribute) ?? ax.element(kAXMainWindowAttribute) else {
            Speech.speakMessage(String(localized: "no window", comment: "Spoken message: the app in front has no window")); return
        }
        let panes = existing?.view.panes
        let oldParts = panes?.parts ?? []
        walkCounter += 1
        let mine = walkCounter
        Speech.speakMessage(String(localized: "reading \(app.name)", comment: "Spoken message: the recipe editor is reading the window of the app %@"))
        // Copies of the recipe's own values, read by the walk and by the main thread afterwards, never written.
        let kept = Handed((parts: oldParts, alternates: panes?.alternates))
        walkQueue.async {
            let snap = walk(root: root, pid: pid, parts: kept.value.parts)
            Log.io("recipe editor: \(snap.rows.count) elements\(snap.truncated ? ", cut short" : ""), \(snap.order.count) listed, \(kept.value.parts.count) parts already")
            onMain {
                guard mine == walkCounter else { return }
                show(Session(bundle: app.bundle, appName: app.name, pid: pid, rows: snap.rows, order: snap.order,
                             parts: kept.value.parts.enumerated().map { Part(part: $1, row: snap.partRows[$0]) },
                             alternates: kept.value.alternates, generation: 0))
            }
        }
    }

    private static func show(_ s: Session) {
        session = s
        let items = makeItems()
        guard !items.isEmpty else { session = nil; Speech.speakMessage(String(localized: "nothing to list in \(s.appName)", comment: "Spoken message: the recipe editor found nothing")); return }
        TurnOverMenu.shared.openList(verbatim: String(localized: "Recipe for \(s.appName)", comment: "The recipe editor's title: %@ is the app"), items: items)
        session?.generation = TurnOverMenu.shared.currentGeneration
        TurnOverMenu.shared.keyHook = { g in key(g) }
        TurnOverMenu.shared.onClose = { save() }
        TurnOverMenu.shared.setKeyHelp([
            String(localized: "Return or Space: make this a part of the recipe, or take it out", comment: "A key's use, in the recipe editor's key help"),
            String(localized: "Shift Up and Shift Down: move a part earlier or later; Tab goes round the parts in this order", comment: "A key's use, in the recipe editor's key help"),
            String(localized: "R: rename a part. On an element that is not a part, names it and makes it one", comment: "A key's use, in the recipe editor's key help"),
            String(localized: "D: say what this is, and how Waypoint would find it again", comment: "A key's use, in the recipe editor's key help"),
            String(localized: "Up, Down, Home and End: move through the list. Parts come first, in order, then the rest, most likely first", comment: "A key's use, in the recipe editor's key help"),
            String(localized: "Escape: save and close", comment: "A key's use, in the recipe editor's key help"),
            String(localized: "Question mark: this list", comment: "A key's use, in the recipe editor's key help"),
        ])
        Speech.speakMessage(String(localized: "Question mark says the keys", comment: "Spoken message: the recipe editor's key help"))
    }

    // MARK: The list

    private static func entries() -> [Entry] {
        guard let s = session else { return [] }
        let marked = Set(s.parts.compactMap(\.row))
        return s.parts.indices.map { .part($0) } + s.order.filter { !marked.contains($0) }.map { .row($0) }
    }

    private static func level(_ r: Row) -> String {
        String(localized: "level \(String(r.depth))", comment: "How deep an element is in the window, in the recipe editor")
    }

    private static func role(_ r: Row) -> String { Role.from(axRole: r.role, subrole: r.subrole.isEmpty ? nil : r.subrole).displayString }

    private static func title(_ e: Entry) -> String {
        guard let s = session else { return "" }
        switch e {
        case .part(let i):
            let p = s.parts[i]
            let head = String(localized: "Part \(String(i + 1)) of \(String(s.parts.count)): \(p.part.name)", comment: "A part of the recipe, in the recipe editor: its place, then its name")
            guard let r = p.row else { return head + ", " + String(localized: "not in the window now", comment: "A recipe part whose element is not on screen") }
            return "\(head), \(role(s.rows[r])), \(level(s.rows[r]))"
        case .row(let r):
            let row = s.rows[r]
            return "\(row.name.isEmpty ? String(localized: "unnamed", comment: "An element with no name") : row.name), \(role(row)), \(level(row))"
        }
    }

    private static func makeItems() -> [MenuItem] {
        entries().map { e in MenuItem(verbatim: title(e), .select { toggle(e) }) }
    }

    /// The list made again, the cursor on `entry` (or where it was when that is gone).
    private static func refresh(selecting entry: Entry?) {
        guard let s = session else { return }
        let list = entries()
        let items = makeItems()
        TurnOverMenu.shared.refreshList(generation: s.generation, items: items) { old in
            entry.flatMap { list.firstIndex(of: $0) } ?? min(old, list.count - 1)
        }
    }

    private static func current() -> Entry? {
        let list = entries(), i = TurnOverMenu.shared.selectedIndex
        return list.indices.contains(i) ? list[i] : nil
    }

    // MARK: Changing the parts

    private static func toggle(_ e: Entry) {
        guard var s = session else { return }
        switch e {
        case .part(let i):
            let name = s.parts[i].part.name
            s.parts.remove(at: i)
            s.changed = true
            session = s
            refresh(selecting: s.parts.isEmpty ? nil : .part(min(i, s.parts.count - 1)))
            Speech.speakMessage(String(localized: "\(name) is not a part now", comment: "Spoken message: an element taken out of the recipe's parts"))
        case .row(let r):
            mark(r, name: nil)
        }
    }

    private static func mark(_ r: Int, name: String?) {
        guard var s = session else { return }
        let row = s.rows[r]
        let (m, how) = PluginMaker.match(for: row.ref, pid: s.pid)
        let part = RecipeView.Panes.Part(name: name ?? RecipeEditorLogic.partName(name: row.name, role: role(row)), match: m)
        s.parts.append(Part(part: part, row: r))
        s.changed = true
        session = s
        Log.io("recipe editor: \(row.role) marked, \(how)")
        refresh(selecting: .part(s.parts.count - 1))
        if how.contains("could not find it again") {
            Speech.speakMessage(String(localized: "Waypoint may not find this again after the app moves things", comment: "Spoken message: a part's match is weak"))
        }
    }

    private static func move(_ step: Int) {
        guard var s = session, case .part(let i)? = current() else {
            Speech.speakMessage(String(localized: "Only a part can be moved. Return makes this one a part", comment: "Spoken message in the recipe editor")); Tones.edge(); return
        }
        guard let j = RecipeEditorLogic.move(&s.parts, from: i, by: step) else { Tones.edge(); return }
        s.changed = true
        session = s
        refresh(selecting: .part(j))
    }

    private static func rename() {
        guard let s = session, let e = current() else { return }
        switch e {
        case .part(let i):
            LineInput.ask(String(localized: "Name for this part", comment: "Asking for text"), initial: s.parts[i].part.name) { text in
                guard let text, !text.trimmingCharacters(in: .whitespaces).isEmpty, var s = session, s.parts.indices.contains(i) else { return }
                s.parts[i].part.name = text.trimmingCharacters(in: .whitespaces)
                s.changed = true
                session = s
                refresh(selecting: .part(i))
            }
        case .row(let r):
            let row = s.rows[r]
            LineInput.ask(String(localized: "Name for this part", comment: "Asking for text"), initial: RecipeEditorLogic.partName(name: row.name, role: role(row))) { text in
                guard let text, !text.trimmingCharacters(in: .whitespaces).isEmpty, session != nil else { return }
                mark(r, name: text.trimmingCharacters(in: .whitespaces))
            }
        }
    }

    private static func describe() {
        guard let s = session, let e = current() else { return }
        switch e {
        case .row(let r):
            Speech.speakMessage(facts(s.rows[r], pid: s.pid))
        case .part(let i):
            if let r = s.parts[i].row { Speech.speakMessage(facts(s.rows[r], pid: s.pid)) }
            else { Speech.speakMessage(String(localized: "Not in the window now. Waypoint looks for: \(RecipeEditorLogic.words(s.parts[i].part.match))", comment: "Spoken message: a recipe part that is not on screen, and its match")) }
        }
    }

    private static func facts(_ r: Row, pid: pid_t) -> String {
        var out = ["\(role(r)) (\(r.role)\(r.subrole.isEmpty ? "" : ", \(r.subrole)"))", r.name.isEmpty ? "no name" : "named \(r.name)", level(r)]
        if !r.identifier.isEmpty { out.append("identifier \(r.identifier)") }
        out.append("Waypoint would find it \(PluginMaker.match(for: r.ref, pid: pid).how)")
        return out.joined(separator: ". ")
    }

    // MARK: Keys

    /// Shift Up and Shift Down move a part; R and D are the letters. Any other key is the list's own.
    nonisolated private static func key(_ g: KeyboardGesture) -> Bool {
        if g.modifiers == [.shift], g.keyName == "upArrow" || g.keyName == "downArrow" {
            let step = g.keyName == "upArrow" ? -1 : 1
            onMain { move(step) }
            return true
        }
        guard g.modifiers.isEmpty, g.keyName.count == 1 else { return false }
        switch g.keyName.lowercased() {
        case "r": onMain { rename() }; return true
        case "d": onMain { describe() }; return true
        default: return false
        }
    }

    // MARK: Saving

    /// Escape: the parts become the view of the user's own plugin for the app, and apply at once. No parts: the view
    /// is taken away, and the app has the recipe it had before (Waypoint's own, if there is one).
    private static func save() {
        guard let s = session else { return }
        session = nil
        guard s.changed else { return }
        var (m, p) = PluginMaker.load(bundle: s.bundle, appName: s.appName)
        p.view = s.parts.isEmpty ? nil : RecipeEditorLogic.view(parts: s.parts.map(\.part), alternates: s.alternates)
        guard PluginMaker.save(m, p, bundle: s.bundle) else { return }
        Log.io("recipe editor: \(s.parts.count) parts saved for \(s.bundle)")
        // After the "closed" the menu says as it goes.
        onMain(after: 0.7) {
            if s.parts.isEmpty {
                Speech.speakMessage(Recipes.recipe(for: s.bundle) != nil ? String(localized: "Your recipe for \(s.appName) is gone. Its other recipe is used", comment: "Spoken message")
                                    : String(localized: "Your recipe for \(s.appName) is gone. It has no recipe now", comment: "Spoken message"))
            } else {
                Speech.speakMessage(String(localized: "Saved \(String(s.parts.count)) parts for \(s.appName). They apply now", comment: "Spoken message: the recipe editor saved"))
            }
        }
    }
}
