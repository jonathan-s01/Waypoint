// SPDX-License-Identifier: GPL-3.0-or-later
// Type and read (Waypoint, not in upstream TurnOver; 16 Dec 2026, the owner). The review layer latched with the keys
// the other way round: typing goes to the text field, the arrows and Left Option with a letter read around it
// (ReviewLayerLogic.decideTypeThrough). Any app, any text field: nothing here is app specific.
//
// It is on for a field by hand (VO-Command-Shift-Return) and the choice is remembered for that field, so coming back to
// it finds it as it was left. A recipe's "typeThrough": true makes it the default for the app's text fields until a
// choice is made. Moving the focus to a field applies that field's own state: on in one, off in the next.
// Never in a password field.
import Foundation
import AppKit
import ApplicationServices

@MainActor
enum TypeThrough {
    static let defaultsKey = "waypoint.typeThrough.fields"
    static let commandKey = "kb:turnover+command+shift+enter"

    private static var loaded: [String: TypeThroughLogic.Place]?
    private static var table: [String: TypeThroughLogic.Place] {
        get {
            if let loaded { return loaded }
            let t = UserDefaults.standard.data(forKey: defaultsKey).flatMap { try? JSONDecoder().decode([String: TypeThroughLogic.Place].self, from: $0) } ?? [:]
            loaded = t
            return t
        }
        set {
            loaded = newValue
            if let data = try? JSONEncoder().encode(newValue) { UserDefaults.standard.set(data, forKey: defaultsKey) }
        }
    }

    /// The field the mode is on for.
    private static var bound: AXUIElement?

    // MARK: Fields

    private static func isEditableField(_ o: TurnOverObject) -> Bool {
        ReadWhileTypingLogic.isTextInput(axRole: o.axRole, subrole: o.axSubrole, readOnly: o.states.contains(.readOnly)) && !Speech.typingIntoSecretField
    }

    private static func key(for o: TurnOverObject) -> String {
        let bundle = NSRunningApplication(processIdentifier: o.pid)?.bundleIdentifier ?? "unknown"
        let e = o.element
        let label = [kAXIdentifierAttribute, "AXDOMIdentifier", "AXPlaceholderValue", kAXDescriptionAttribute, kAXTitleAttribute]
            .lazy.compactMap { e.string($0) }.first { !$0.isEmpty }
        return TypeThroughLogic.key(bundle: bundle, label: label, role: o.axRole)
    }

    private static func wanted(_ o: TurnOverObject) -> Bool {
        let bundle = NSRunningApplication(processIdentifier: o.pid)?.bundleIdentifier
        return TypeThroughLogic.wanted(key(for: o), in: table, recipe: bundle.flatMap { Recipes.recipe(for: $0) }?.typeThrough)
    }

    private static func remember(_ on: Bool, _ o: TurnOverObject) {
        table = TypeThroughLogic.remembering(on, key: key(for: o), in: table, now: Date())
    }

    // MARK: On and off

    /// VO-Command-Shift-Return.
    static func toggle() {
        if ReviewLayer.typeThrough {
            if let o = API.focusObject { remember(false, o) }
            end(speaking: true)
            return
        }
        guard let o = API.focusObject, isEditableField(o) else {
            Tones.edge()
            Speech.speakMessage(String(localized: "type and read needs a text field", comment: "Spoken message: the mode that types into a field and reads around it was asked for with no text field focused"))
            return
        }
        remember(true, o)
        begin(o, speaking: true)
    }

    private static func begin(_ o: TurnOverObject, speaking: Bool) {
        bound = o.element
        ReviewLayer.beginTypeThrough()
        ReviewLayer.tone(on: true)
        Log.io("type and read: on (\(speaking ? "by hand" : "remembered"))")
        if speaking { Speech.speakMessage(String(localized: "type and read on", comment: "Spoken message: typing goes to the field; the arrows read around it")) }
    }

    /// Off. By hand it says so; when the focus leaves it is a sound only.
    static func end(speaking: Bool) {
        guard ReviewLayer.typeThrough else { return }
        bound = nil
        ReviewLayer.endTypeThrough()
        ReviewLayer.tone(on: false)
        Log.io("type and read: off")
        if speaking { Speech.speakMessage(String(localized: "type and read off", comment: "Spoken message")) }
    }

    // MARK: Events

    static func handle(_ event: Event) {
        switch event.kind {
        case .foreground, .menuStart, .appModuleLoseFocus:
            end(speaking: false)
        case .gainFocus:
            focusMoved(to: event.obj)
        default:
            break
        }
    }

    private static func focusMoved(to o: TurnOverObject) {
        if ReviewLayer.typeThrough {
            if let b = bound, CFEqual(b, o.element) { return }
            // Another field takes its own state: on carries over, off or no choice ends it.
            if isEditableField(o), wanted(o) { bound = o.element } else { end(speaking: false) }
            return
        }
        guard ReviewLayer.enabled, !AXHandler.anyMenuOpen.value, isEditableField(o), wanted(o) else { return }
        begin(o, speaking: false)
    }
}
