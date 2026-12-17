// SPDX-License-Identifier: GPL-3.0-or-later
// Arrow-key Quick Nav, browse or focus mode by hand, and the Quick Nav rotor kind, remembered per place (Waypoint, not
// in upstream TurnOver). 7 Dec 2026, the owner: Quick Nav on in Safari, off in Copilot, browse mode on in Chrome, each
// as it was left, "so I will always know what state I'm in".
//
// A place is the page (a web document, without its #fragment) or the app, as LetterJumpPlaces has it. Each of the three
// settings is remembered on its own: a place with no choice for one follows the next wider place, and an app with none
// has the default (arrows off, browse mode, items). A choice is written for the most specific place, and for the app
// too when the app has none yet, so one Safari page turned on makes Safari on, and a page turned off after that is
// the exception. The review layer keeps its own state (ReviewLayer.contextChanged), apart from this.
import Foundation
import AppKit

@MainActor
public enum QuickNavPlaces {
    nonisolated public struct Place: Codable, Equatable {
        public var arrows: Bool?
        /// Focus mode chosen by hand (VO-Space, VO-Q). Nil and false are both browse mode.
        public var focusMode: Bool?
        /// The Quick Nav rotor kind; -1 is item by item.
        public var kind: Int?
        public var at: Date
        public init(arrows: Bool? = nil, focusMode: Bool? = nil, kind: Int? = nil, at: Date) {
            self.arrows = arrows; self.focusMode = focusMode; self.kind = kind; self.at = at
        }
    }

    nonisolated public struct Resolved: Equatable {
        public var arrows = false
        public var focusMode = false
        public var kind: Int?
        public init(arrows: Bool = false, focusMode: Bool = false, kind: Int? = nil) { self.arrows = arrows; self.focusMode = focusMode; self.kind = kind }
    }

    nonisolated public enum Setting { case arrows(Bool), focusMode(Bool), kind(Int?) }

    static let defaultsKey = "waypoint.quickNav.places"
    nonisolated public static let limit = 300

    // MARK: Pure parts (tested)

    /// Each setting from the most specific place that has a choice for it.
    nonisolated public static func resolve(_ places: [String], in table: [String: Place], defaultFocus: Bool = false) -> Resolved {
        var r = Resolved(focusMode: defaultFocus)
        if let v = places.lazy.compactMap({ table[$0]?.arrows }).first { r.arrows = v }
        if let v = places.lazy.compactMap({ table[$0]?.focusMode }).first { r.focusMode = v }
        if let v = places.lazy.compactMap({ table[$0]?.kind }).first { r.kind = v >= 0 ? v : nil }
        return r
    }

    /// The table with one choice made for the most specific place (places is most specific first, the app last), and for
    /// the app when it has no choice for that setting yet.
    nonisolated public static func setting(_ s: Setting, at places: [String], in table: [String: Place], now: Date) -> [String: Place] {
        guard let first = places.first, let app = places.last else { return table }
        var t = table
        func write(_ key: String, overwrite: Bool) {
            var p = t[key] ?? Place(at: now)
            p.at = now
            switch s {
            case .arrows(let v): if overwrite || p.arrows == nil { p.arrows = v }
            case .focusMode(let v): if overwrite || p.focusMode == nil { p.focusMode = v }
            case .kind(let v): if overwrite || p.kind == nil { p.kind = v ?? -1 }
            }
            t[key] = p
        }
        write(first, overwrite: true)
        if app != first { write(app, overwrite: false) }
        if t.count > limit {
            for k in t.sorted(by: { $0.value.at < $1.value.at }).prefix(t.count - limit).map(\.key) { t[k] = nil }
        }
        return t
    }

    /// What the sound says when a place is entered: nothing when it is off as it was; the mode's sound when it is on
    /// (always, when the app changed); the off sound only when it was on and is not now.
    nonisolated public enum Cue: Equatable { case none, on(browse: Bool), off(browse: Bool) }
    nonisolated public static func cue(before: (on: Bool, browse: Bool), after: (on: Bool, browse: Bool), appChanged: Bool) -> Cue {
        if after.on { return appChanged || !before.on || before.browse != after.browse ? .on(browse: after.browse) : .none }
        return before.on ? .off(browse: before.browse) : .none
    }

    nonisolated public static let browsers: Set<String> = [
        "com.apple.Safari", "com.apple.SafariTechnologyPreview", "org.mozilla.firefox", "com.microsoft.edgemac",
        "com.brave.Browser", "company.thebrowser.Browser", "com.operasoftware.Opera", "com.vivaldi.Vivaldi", "com.kagi.kagimacOS",
    ]

    /// A page is a place of its own only in a browser, where each page is a real document. In any other app the page is
    /// a part of the app's own window (every chat in GitHub Copilot is a URL), and a place per URL had the arrows flip
    /// on and off as the person moved between chats (10 Dec 2026, the owner: arrows "work half the time" in Copilot).
    ///
    /// An app's named part (its recipe's sidebar, conversation, message box) is a place that stands alone: it has no
    /// wider place, so one part turned on does not turn the others on (10 Dec 2026, the owner: the sidebar and the
    /// message box "focus mode, elements off", the conversation "browse mode, elements off", each remembered on its own).
    nonisolated public static func places(bundle: String, url: String?, part: String? = nil) -> [String] {
        let browser = browsers.contains(bundle) || bundle.hasPrefix("com.google.Chrome") || bundle.hasPrefix("org.chromium.")
        let keys = LetterJumpPlaces.candidates(bundle: bundle, url: browser ? url : nil, part: part).map(\.key)
        guard part?.isEmpty == false, let at = keys.firstIndex(where: { $0.hasPrefix("part|") }) else { return keys }
        return Array(keys[...at])
    }

    /// What a part is before any choice: a part the recipe reads as a document (a conversation) is browse mode; any
    /// other (a sidebar's list, a message box) leaves the keys with the app. Arrows are Elements only by choice.
    nonisolated public static func defaultFocus(partReads read: String?) -> Bool { read != "document" }

    // MARK: Storage

    private static var loaded: [String: Place]?
    private static var table: [String: Place] {
        get {
            if let loaded { return loaded }
            let t = UserDefaults.standard.data(forKey: defaultsKey).flatMap { try? JSONDecoder().decode([String: Place].self, from: $0) } ?? [:]
            loaded = t
            return t
        }
        set {
            loaded = newValue
            if let data = try? JSONEncoder().encode(newValue) { UserDefaults.standard.set(data, forKey: defaultsKey) }
        }
    }

    // MARK: Where the keyboard is

    private static func here(clickedPart: Int? = nil) -> (bundle: String, places: [String], defaultFocus: Bool)? {
        guard let front = NSWorkspace.shared.frontmostApplication, let bundle = front.bundleIdentifier else { return nil }
        let doc = API.focusTreeInterceptor
        // Spotlight, the Dock or a status menu can hold the focus while another app stays in front: not a change of place.
        if doc == nil, let pid = API.focusPid, pid != front.processIdentifier { return nil }
        var part: Part?
        if let view = PanesView.current(pid: front.processIdentifier), let i = clickedPart ?? view.currentIndex(), view.parts.indices.contains(i) {
            part = Part(name: view.parts[i].name, read: view.parts[i].read)
        }
        return (bundle, places(bundle: bundle, url: doc?.url, part: part?.name), part.map { defaultFocus(partReads: $0.read) } ?? false)
    }

    private struct Part { var name: String; var read: String? }

    private static var currentKey: String?
    private static var currentBundle: String?
    private static var last: (on: Bool, browse: Bool) = (false, false)
    private static var generation = 0
    /// Off in the test run, where focus events are replayed and nothing should be remembered or restored.
    public static var enabled = true

    private static func state() -> (on: Bool, browse: Bool) {
        if let d = API.focusTreeInterceptor, !d.passThrough { return (true, true) }
        return (ArrowQuickNav.on, false)
    }

    /// The focus or the page changed: the place is looked at once things settle (an app's focus lands in two or three
    /// steps), and its remembered state taken.
    static func contextMayHaveChanged() {
        guard enabled else { return }
        watchClicks()
        generation += 1
        let mine = generation
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { MainActor.assumeIsolated { if mine == generation { enter() } } }
    }

    private static func enter(clickedPart: Int? = nil, keepMode: Bool = false) {
        // Inside a page's own menu the place is the menu's, which has no memory: Elements stays on until it closes.
        guard ArrowQuickNav.elementsReturn == nil else { return }
        // Not while VoiceOver leads or Waypoint is off: the delayed look after a hand-over or an app switch played the
        // Quick Nav sound over VoiceOver (the owner, 12 Dec 2026). The place is taken when Waypoint reads again.
        guard Core.turnOverReads else { return }
        guard let h = here(clickedPart: clickedPart), let key = h.places.first, key != currentKey else { return }
        // A click into a text field is going in to type: the place changes, and the mode is the field's.
        if keepMode { currentKey = key; currentBundle = h.bundle; last = state(); return }
        let appChanged = h.bundle != currentBundle
        currentKey = key; currentBundle = h.bundle
        let r = resolve(h.places, in: table, defaultFocus: h.defaultFocus)
        ArrowQuickNav.restore(on: r.arrows, kind: r.kind)
        if let d = API.focusTreeInterceptor {
            if r.focusMode, !d.passThrough {
                d.setPassThrough(true, announce: false, playSound: false, manual: true)
                d.disableAutoPassThrough = true
            } else if !r.focusMode, d.passThrough, d.disableAutoPassThrough {
                d.setPassThrough(false, announce: false, playSound: false, manual: true)
            }
        }
        let after = state()
        Log.io("quick nav places: \(key): arrows \(r.arrows ? "on" : "off"), \(r.focusMode ? "focus" : "browse") mode, kind \(r.kind.map { ArrowQuickNav.kinds[$0] } ?? "items")")
        play(cue(before: last, after: after, appChanged: appChanged))
        last = after
    }

    // MARK: Clicks

    private static var clickMonitor: Any?

    /// The mouse goes to a place without the keyboard focus always following (a click on text in a page leaves the focus
    /// where it was), so a click is looked at itself: a field is focus mode, another part of the window is that part's
    /// mode, and a right click may open a menu (10 Dec 2026, the owner). Passive; the click is not touched.
    private static func watchClicks() {
        guard clickMonitor == nil else { return }
        clickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { event in
            let right = event.type == .rightMouseDown
            let location = NSEvent.mouseLocation
            onMain(after: right ? 0.5 : 0.3) { clicked(at: location, right: right) }
        }
    }

    private static func clicked(at location: NSPoint, right: Bool) {
        guard enabled else { return }
        if right { ArrowQuickNav.focusMoved(to: API.focusObject); return }   // a page's menu has the focus by now
        guard let screen = NSScreen.screens.first, let front = NSWorkspace.shared.frontmostApplication,
              !AXHandler.anyMenuOpen.value, ArrowQuickNav.elementsReturn == nil else { return }
        let point = CGPoint(x: location.x, y: screen.frame.height - location.y)
        var found: AXUIElement?
        guard AXUIElementCopyElementAtPosition(AXUIElementCreateSystemWide(), Float(point.x), Float(point.y), &found) == .success, let hit = found,
              TurnOverObject(element: hit).pid == front.processIdentifier else { return }
        var field: TurnOverObject?
        var up: AXUIElement? = hit
        for _ in 0..<4 {
            guard let e = up else { break }
            let o = TurnOverObject(element: e)
            if BrowseModeDocument.isTextEntry(o) { field = o; break }
            up = e.element(kAXParentAttribute)
        }
        let part = PanesView.current(pid: front.processIdentifier)?.index(containing: hit)
        if field != nil {
            if let d = API.focusTreeInterceptor, d.webArea.pid == front.processIdentifier, !d.passThrough {
                Log.io("quick nav places: clicked in a text field; focus mode")
                d.disableAutoPassThrough = false
                d.setPassThrough(true, announce: true)
            }
            ArrowQuickNav.fieldTookFocusMode()
            enter(clickedPart: part, keepMode: true)
        } else {
            enter(clickedPart: part)
        }
    }

    private static func play(_ cue: Cue) {
        switch cue {
        case .none: return
        case .on(let browse):
            // The place cue for a page in browse mode (ContextCues) already said so: not twice.
            if browse, ContextCues.playedRecently(.quickNav) { break }
            VoiceOverSounds.play(browse ? "QuickNavOn.wav" : "QuickNavArrowKeyOn.wav")
        case .off(let browse):
            VoiceOverSounds.play(browse ? "QuickNavOff.wav" : "QuickNavArrowKeyOff.wav")
        }
        ContextCues.hold(for: 0.6)
    }

    // MARK: Choices made by hand

    /// A choice made here, kept for this place.
    static func remember(_ settings: Setting...) {
        guard enabled, let h = here() else { return }
        currentKey = h.places.first; currentBundle = h.bundle
        for s in settings { table = setting(s, at: h.places, in: table, now: Date()) }
        last = state()
    }
}
