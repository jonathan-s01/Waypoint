// SPDX-License-Identifier: GPL-3.0-or-later
// The keys of the app in front, as a list (the hub's K): its commands with the keys they have, each one to run, give
// another key, or take a key from, and the user's own keys for it (a menu item, a keystroke sent to the app).
// A plain letter in the list runs the command it starts, by the hub's rule: shared letters do not jump.
//
// A command's keys are kept here, by app, in app-keys.json, and put on the app's module when it is made. The module
// answers a key only when the command is available (Outlook's T is Today in the calendar and nothing in a mail), so a
// plain letter is safe for those; a command with no such check needs a modifier or a function key.
import Foundation
import AppKit
import TurnOverAX

nonisolated public enum AppKeysLogic {
    /// Keys given to a command (by app, then command name) and a command's own keys taken away (by app).
    public struct Saved: Codable, Equatable {
        public var added: [String: [String: [String]]] = [:]
        public var removed: [String: [String: [String]]] = [:]
        public init() {}
        /// A file with one of the two missing (edited by hand) is read for the other.
        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            added = try c.decodeIfPresent([String: [String: [String]]].self, forKey: .added) ?? [:]
            removed = try c.decodeIfPresent([String: [String: [String]]].self, forKey: .removed) ?? [:]
        }

        /// A key given to a command.
        public mutating func give(_ key: String, to command: String, in app: String) {
            added[app, default: [:]][command, default: []].removeAll { $0 == key }
            added[app, default: [:]][command, default: []].append(key)
            removed[app]?[command]?.removeAll { $0 == key }
            tidy(command, app)
        }

        /// A key taken from a command. It is written down as taken away even when it had been given: it can be one of the
        /// command's own as well, and forgetting only the gift brought it back at the app's next start.
        public mutating func take(_ key: String, from command: String, in app: String) {
            added[app]?[command]?.removeAll { $0 == key }
            if removed[app]?[command]?.contains(key) != true { removed[app, default: [:]][command, default: []].append(key) }
            tidy(command, app)
        }

        /// Back to the command's own keys.
        public mutating func forget(_ command: String, in app: String) {
            added[app]?[command] = nil; removed[app]?[command] = nil
            tidy(command, app)
        }

        private mutating func tidy(_ command: String, _ app: String) {
            if added[app]?[command]?.isEmpty == true { added[app]?[command] = nil }
            if removed[app]?[command]?.isEmpty == true { removed[app]?[command] = nil }
            if added[app]?.isEmpty == true { added[app] = nil }
            if removed[app]?.isEmpty == true { removed[app] = nil }
        }
    }

    /// The keys a command has now: its own ones minus those taken away, then the ones given.
    public static func keys(own: [String], removed: [String], added: [String]) -> [String] {
        var out: [String] = []
        for id in own + added where !removed.contains(id) && !out.contains(id) { out.append(id) }
        return out
    }

    /// Whether a key may be a plain letter, digit or the like: only when the command answers just where it applies.
    public static func mayBePlain(gated: Bool, hasModifier: Bool, isFunctionKey: Bool) -> Bool {
        gated || hasModifier || isFunctionKey
    }

    /// "File > Export > Export G-code…" as the menus' path.
    public static func menuPath(_ text: String) -> [String] {
        text.split(whereSeparator: { ">›".contains($0) }).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }
}

enum AppKeys {
    private static var file: URL { AppPaths.file("app-keys.json") }
    private static var saved: AppKeysLogic.Saved = KeptFile.load(file, as: AppKeysLogic.Saved.self) ?? .init()

    /// Writes the changes, then says `done`, or that they could not be written.
    private static func store(saying done: String) {
        Speech.speakMessage(KeptFile.save(saved, to: file) ? done
            : String(localized: "the keys could not be saved. The change lasts until Waypoint restarts", comment: "Spoken message"))
    }

    private static func id(_ raw: String) -> String { normalizeGestureIdentifier(raw) }

    /// Put the user's changes on a module as it is made: the keys taken away from their commands, the keys given.
    static func apply(to module: AppModule) {
        let bundle = module.bundleIdentifier
        for (name, ids) in saved.removed[bundle] ?? [:] { for k in ids { module.unbindGesture(id(k), from: name) } }
        for (name, ids) in saved.added[bundle] ?? [:] where module.script(named: name) != nil { for k in ids { module.bindGesture(id(k), to: name) } }
    }

    private static func ownKeys(_ s: Script, of module: AppModule) -> [String] {
        module.everyBinding.filter { $0.1.contains { $0.name == s.name } }.map { id($0.0) }.sorted()
    }

    private static func keys(of s: Script, in module: AppModule) -> [String] {
        AppKeysLogic.keys(own: ownKeys(s, of: module), removed: saved.removed[module.bundleIdentifier]?[s.name] ?? [],
                          added: saved.added[module.bundleIdentifier]?[s.name] ?? [])
    }

    // MARK: The list

    private static var current: (module: AppModule, commands: [Script])?

    static func open() {
        guard let front = NSWorkspace.shared.frontmostApplication, front.processIdentifier != getpid() else {
            Speech.speakMessage(String(localized: "no app in front", comment: "Spoken message")); return
        }
        show(AppModuleHandler.shared.appModule(for: front.processIdentifier))
    }

    private static func show(_ module: AppModule) {
        let commands = module.allScripts.filter { !$0.description.isEmpty && !$0.name.hasPrefix("test_") }
            .sorted { ($0.category, $0.description) < ($1.category, $1.description) }
        current = (module, commands)
        let rules = PluginMaker.load(bundle: module.bundleIdentifier, appName: module.appName).1.keys ?? []
        var items = commands.map { s -> MenuItem in
            let ks = keys(of: s, in: module).map(UserGestures.spoken)
            let title = ks.isEmpty ? String(localized: "\(s.description), no key", comment: "An app command with no key: %@ is what it does")
                : "\(s.description), \(ks.joined(separator: String(localized: " or ", comment: "Between a command's keys")))"
            return MenuItem(verbatim: title, .submenu { commandItems(s, module) })
        }
        for rule in rules {
            items.append(MenuItem(verbatim: "\(rule.description), \(UserGestures.spoken(rule.key)). \(String(localized: "Your key", comment: "Marks a key the user made"))",
                                  .submenu { [MenuItem(verbatim: String(localized: "Remove this key", comment: "Removes a key the user made"), .action {
                                      remove(rule, module); show(module) })] }))
        }
        items.append(MenuItem(verbatim: String(localized: "Add a key for a menu item", comment: "An item in the app keys list"), .action { addMenuKey(module) }))
        items.append(MenuItem(verbatim: String(localized: "Add a key that sends a keystroke", comment: "An item in the app keys list"), .action { addKeystrokeKey(module) }))
        TurnOverMenu.shared.openList(verbatim: String(localized: "Keys for \(module.appName)", comment: "A list's title: %@ is the app"), items: items)
        TurnOverMenu.shared.keyHook = { g in key(g) }
    }

    private static func commandItems(_ s: Script, _ module: AppModule) -> [MenuItem] {
        var items = [MenuItem(verbatim: String(localized: "Run it now", comment: "An item in the app keys list"), .action { run(s) })]
        items.append(MenuItem(verbatim: String(localized: "Give it a key", comment: "An item in the app keys list"), .action { give(s, module) }))
        for k in keys(of: s, in: module) {
            items.append(MenuItem(verbatim: String(localized: "Take \(UserGestures.spoken(k)) away", comment: "An item in the app keys list: %@ is a key"), .action {
                takeAway(k, from: s, module); show(module) }))
        }
        if saved.added[module.bundleIdentifier]?[s.name] != nil || saved.removed[module.bundleIdentifier]?[s.name] != nil {
            items.append(MenuItem(verbatim: String(localized: "Back to its own keys", comment: "An item in the app keys list"), .action {
                saved.forget(s.name, in: module.bundleIdentifier)
                store(saying: String(localized: "its own keys again. Applies the next time \(module.appName) starts", comment: "Spoken message: %@ is the app"))
                show(module)
            }))
        }
        return items
    }

    private static func run(_ s: Script) {
        guard s.isAvailableNow else {
            Speech.speakMessage(String(localized: "not available here now", comment: "Spoken message: a command that does not apply where the user is"))
            return
        }
        s.handler(KeyboardGesture(keyCode: 0, modifiers: [], characters: "", timestamp: 0, isRepeat: false, flags: []))
    }

    /// A plain letter runs the command it starts; shared letters do not jump, as in the hub.
    nonisolated private static func key(_ g: KeyboardGesture) -> Bool {
        guard g.modifiers.isEmpty, g.keyName.count == 1, g.keyName.first?.isLetter == true else { return false }
        let k = g.keyName.lowercased()
        onMain { runLetter(k) }
        return true
    }

    private static func runLetter(_ k: String) {
        guard let (_, commands) = current else { return }
        switch HubLogic.jump(k, keys: commands.map { HubLogic.letter(of: $0.description) }) {
        case .none:
            Tones.edge()
        case .several(let count):
            Tones.edge()
            Speech.speakMessage(String(localized: "\(count) commands start with \(k.uppercased()). Use Up and Down", comment: "Spoken message: an app keys letter that more than one command has"))
        case .one(let i):
            TurnOverMenu.shared.close()
            run(commands[i])
        }
    }

    // MARK: Changing keys

    private static func give(_ s: Script, _ module: AppModule) {
        TurnOverMenu.captureKey(prompt: "Press the key for \(s.description)") { g in
            let fkey = g.keyName.hasPrefix("f") && Int(g.keyName.dropFirst()) != nil
            guard AppKeysLogic.mayBePlain(gated: s.isAvailable != nil, hasModifier: !g.modifiers.isEmpty, isFunctionKey: fkey) else {
                Speech.speakMessage(String(localized: "\(g.displayName) on its own would type in \(module.appName). Not given; use a modifier", comment: "A key that types can't be given: %1$@ is the key, %2$@ the app"))
                show(module); return
            }
            if UserGestures.isProtected(g) {
                Speech.speakMessage(String(localized: "\(g.displayName) is one of Waypoint's essential keys. Not given", comment: "Spoken message: %@ is the key"))
                show(module); return
            }
            let k = id(UserGestures.storedIdentifier(of: g))
            saved.give(k, to: s.name, in: module.bundleIdentifier)
            module.bindGesture(k, to: s.name)
            store(saying: String(localized: "\(g.displayName) now does \(s.description). Saved", comment: "A key given to a command: the key, the command"))
            show(module)
        }
    }

    private static func takeAway(_ k: String, from s: Script, _ module: AppModule) {
        saved.take(k, from: s.name, in: module.bundleIdentifier)
        module.unbindGesture(k, from: s.name)
        store(saying: String(localized: "\(UserGestures.spoken(k)) no longer does \(s.description). Saved", comment: "A key taken from a command: the key, the command"))
    }

    // MARK: The user's own keys

    private static func remove(_ rule: KeyRule, _ module: AppModule) {
        let ok = PluginMaker.remove(kind: "key", json: PluginMaker.encode(rule), bundle: module.bundleIdentifier, appName: module.appName)
        Speech.speakMessage(ok ? String(localized: "key removed", comment: "Spoken message") : String(localized: "could not remove it", comment: "Spoken message"))
    }

    private static func addMenuKey(_ module: AppModule) {
        LineInput.ask("The menu item, as File > Export") { text in
            guard let text, case let path = AppKeysLogic.menuPath(text), !path.isEmpty else { show(module); return }
            ruleKey(module, description: String(localized: "Chooses \(path.joined(separator: ", "))", comment: "A key the user made: %@ is the menu path"),
                    action: "menu", menu: path, keys: nil)
        }
    }

    private static func addKeystrokeKey(_ module: AppModule) {
        TurnOverMenu.captureKey(prompt: "Press the keystroke to send to \(module.appName)") { sent in
            let keystroke = sent.identifier.hasPrefix("kb:") ? String(sent.identifier.dropFirst(3)) : sent.identifier
            ruleKey(module, description: String(localized: "Sends \(sent.displayName)", comment: "A key the user made: %@ is the keystroke"),
                    action: "keys", menu: nil, keys: keystroke)
        }
    }

    private static func ruleKey(_ module: AppModule, description: String, action: String, menu: [String]?, keys: String?) {
        TurnOverMenu.captureKey(prompt: "Press the key to give it. Use a modifier or a function key") { g in
            let fkey = g.keyName.hasPrefix("f") && Int(g.keyName.dropFirst()) != nil
            guard !g.modifiers.isEmpty || fkey else {
                Speech.speakMessage(String(localized: "\(g.displayName) on its own would type in \(module.appName). Not given; use a modifier", comment: "A key that types can't be given: %1$@ is the key, %2$@ the app"))
                show(module); return
            }
            if let taken = ScriptHandler.findScript(for: g), !taken.name.hasPrefix("plugin_") {
                Speech.speakMessage(String(localized: "\(g.displayName) already does: \(taken.description). Not given; choose another key", comment: "A key already taken: %1$@ is the key, %2$@ its command"))
                show(module); return
            }
            let rule = KeyRule(key: g.identifier.hasPrefix("kb:") ? String(g.identifier.dropFirst(3)) : g.identifier,
                               description: description, action: action, target: nil, menu: menu, keys: keys, say: nil)
            if PluginMaker.add("key", bundle: module.bundleIdentifier, appName: module.appName, change: { p in p.keys = (p.keys ?? []) + [rule]; return PluginMaker.encode(rule) }) {
                Speech.speakMessage(String(localized: "\(g.displayName): \(description). Saved", comment: "A key made: the key, what it does"))
            }
            show(module)
        }
    }
}
