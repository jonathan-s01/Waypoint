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
    nonisolated public static func resolve(_ places: [String], in table: [String: Place]) -> Resolved {
        var r = Resolved()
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

    nonisolated public static func places(bundle: String, url: String?) -> [String] {
        LetterJumpPlaces.candidates(bundle: bundle, url: url, part: nil).map(\.key)
    }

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

    private static func here() -> (bundle: String, places: [String])? {
        guard let front = NSWorkspace.shared.frontmostApplication, let bundle = front.bundleIdentifier else { return nil }
        let doc = API.focusTreeInterceptor
        // Spotlight, the Dock or a status menu can hold the focus while another app stays in front: not a change of place.
        if doc == nil, let pid = API.focusPid, pid != front.processIdentifier { return nil }
        return (bundle, places(bundle: bundle, url: doc?.url))
    }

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
        generation += 1
        let mine = generation
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { MainActor.assumeIsolated { if mine == generation { enter() } } }
    }

    private static func enter() {
        guard let h = here(), let key = h.places.first, key != currentKey else { return }
        let appChanged = h.bundle != currentBundle
        currentKey = key; currentBundle = h.bundle
        let r = resolve(h.places, in: table)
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
