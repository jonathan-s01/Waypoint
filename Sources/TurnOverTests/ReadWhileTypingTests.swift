// SPDX-License-Identifier: GPL-3.0-or-later
// The review layer (plan 4.7): which keys the chord takes and what each means, and the stepping and the text put
// into a field. All pure: no application, no speech, no keyboard.
import Foundation
import TurnOverCore

func readWhileTypingTests() {
    typealias Logic = ReadWhileTypingLogic

    typealias Layer = ReviewLayerLogic
    let std = Layer.Chord.standard
    let held = Layer.Device.leftOption | Layer.Device.rightShift
    func chord(_ key: String, extra: UInt = 0, hold: UInt? = nil, turnover: Bool = false) -> Layer.Decision? {
        Layer.decide(flags: (hold ?? held) | extra, keyName: key, chord: std, armed: false, turnOverKey: turnover)
    }

    let option = Layer.Device.leftOption | Layer.Generic.option
    let control = Layer.Device.leftControl | Layer.Generic.control
    func tap(_ detector: inout ReviewLayerTapChord, at milliseconds: UInt64, optionFirst: Bool = true, releaseFirst: Bool = true,
             duration: UInt64 = 120) -> Bool {
        let first: (Int64, UInt) = optionFirst ? (58, option) : (59, control)
        let second: (Int64, UInt) = optionFirst ? (59, control) : (58, option)
        let release = releaseFirst ? first : second
        let last = releaseFirst ? second : first
        let presses: [(Int64, UInt, UInt64)] = [(first.0, first.1, 0), (second.0, option | control, 30), (release.0, last.1, 80)]
        for (code, flags, offset) in presses {
            check(!detector.modifierChanged(keyCode: code, flags: flags, timestamp: (milliseconds + offset) * 1_000_000),
                  "do not toggle until both modifiers have been released")
        }
        return detector.modifierChanged(keyCode: last.0, flags: 0, timestamp: (milliseconds + duration) * 1_000_000)
    }

    test("review layer toggle: two complete left-side taps in either order, once per pair") {
        var detector = ReviewLayerTapChord()
        check(!tap(&detector, at: 0), "the first tap only arms the detector")
        check(tap(&detector, at: 620, optionFirst: false, releaseFirst: false), "500 ms between taps")
        check(!tap(&detector, at: 800, releaseFirst: false), "a third tap is not another double tap")
        check(tap(&detector, at: 1000, optionFirst: false), "a second pair toggles back")
    }

    test("review layer toggle: slow taps or intervening input do not count") {
        var detector = ReviewLayerTapChord()
        check(!tap(&detector, at: 0), "the first tap only arms the detector")
        check(!tap(&detector, at: 621), "501 ms between taps")
        check(!tap(&detector, at: 800, duration: 601), "a held chord is not a tap")
        check(!tap(&detector, at: 1500), "the slow tap did not start a new pair")
        detector.cancel()
        check(!tap(&detector, at: 1700), "unrelated input cancels the first tap")
        _ = detector.modifierChanged(keyCode: 58, flags: option, timestamp: 1_900_000_000)
        _ = detector.modifierChanged(keyCode: 60, flags: option | Layer.Device.rightShift, timestamp: 1_920_000_000)
        check(!tap(&detector, at: 2100), "the hold shortcut cancels the double tap")
    }

    test("review layer toggle: right Control or alternating single modifiers do not form the chord") {
        var detector = ReviewLayerTapChord()
        check(!tap(&detector, at: 0), "the first tap only arms the detector")
        let events: [(Int64, UInt)] = [(58, option), (62, option | Layer.Device.rightControl | Layer.Generic.control),
                                      (62, option), (58, 0), (58, option), (58, 0), (59, control), (59, 0)]
        for (i, event) in events.enumerated() {
            check(!detector.modifierChanged(keyCode: event.0, flags: event.1, timestamp: UInt64(200 + i * 30) * 1_000_000),
                  "unrelated modifier event \(i) must not toggle")
        }
        check(!tap(&detector, at: 500), "the invalid taps did not start a new pair")
    }

    test("review layer: without the chord no key is taken") {
        for key in ["h", "a", "leftArrow", "home", "enter", "escape", "tab", "space", ","] {
            check(Layer.decide(flags: 0, keyName: key, chord: std, armed: false, turnOverKey: false) == nil, "\(key), no keys held")
            check(chord(key, hold: Layer.Device.leftOption) == nil, "\(key), Left Option alone")
            check(chord(key, hold: Layer.Device.rightShift) == nil, "\(key), Right Shift alone")
            check(chord(key, hold: Layer.Device.leftOption | Layer.Device.leftShift) == nil, "\(key), Left Option and Left Shift")
        }
    }

    test("review layer: a letter is the document's quick key, Left Shift reverses it") {
        expect(chord("h"), .review("kb:h"))
        expect(chord("h", extra: Layer.Device.leftShift), .review("kb:shift+h"))
        expect(chord("3"), .review("kb:3"))
        expect(chord(","), .review("kb:,"))
        expect(chord("h", extra: Layer.Device.rightOption), .review("kb:h"), "Right Option does not change a letter")
    }

    test("review layer: arrows read, with Right Option by word") {
        expect(chord("downArrow"), .review("kb:downArrow"))
        expect(chord("leftArrow", extra: Layer.Device.rightOption), .review("kb:option+leftArrow"))
        expect(chord("upArrow", extra: Layer.Device.rightOption), .review("kb:option+upArrow"))
    }

    test("review layer: only a bare arrow is governed by the layer's own Quick Nav") {
        expect(Layer.bareArrow(of: chord("leftArrow")), "leftArrow")
        expect(Layer.bareArrow(of: chord("leftArrow", extra: Layer.Device.rightOption)), nil, "by word is not bare")
        expect(Layer.bareArrow(of: chord("leftArrow", extra: Layer.Device.leftShift)), nil, "selecting is not bare")
        expect(Layer.bareArrow(of: chord("h")), nil, "a letter is not an arrow")
        expect(Layer.bareArrow(of: nil), nil)
    }

    test("review layer: Left Shift and an arrow select in the field, with Right Option by word") {
        expect(chord("rightArrow", extra: Layer.Device.leftShift), .select("kb:shift+rightArrow"))
        expect(chord("leftArrow", extra: Layer.Device.leftShift | Layer.Device.rightOption), .select("kb:option+shift+leftArrow"))
    }

    test("review layer: Home, End, the page keys and Return") {
        expect(chord("home"), .review("kb:home"))
        expect(chord("pageDown"), .review("kb:pageDown"))
        check(chord("end", extra: Layer.Device.leftShift) == nil, "Shift End is the field's")
        expect(chord("enter"), .activate)
        check(chord("enter", extra: Layer.Device.leftShift) == nil, "Shift Return is the field's")
        for key in ["space", "escape", "delete", "f1", "-"] { check(chord(key) == nil, "\(key) goes to the application") }
        expect(chord("tab"), .review("kb:tab"))
        expect(chord("tab", extra: Layer.Device.leftShift), .review("kb:shift+tab"))
    }

    test("review layer: another modifier or a TurnOver key is some other command") {
        check(chord("h", extra: Layer.Device.leftControl) == nil, "with Control")
        check(chord("h", extra: Layer.Device.leftCommand) == nil, "with Command")
        check(chord("h", turnover: true) == nil, "with the TurnOver key")
        check(chord("h", extra: Layer.Device.rightControl) == nil, "with Right Control")
    }

    test("pointer place: the TurnOver key, the layer's keys or chosen keys make a click place the cursor") {
        typealias P = PointerPlaceLogic
        let layer = held
        check(P.captures(flags: 0, turnOverHeld: true, layerHold: layer, extraHold: 0), "the TurnOver key")
        check(P.captures(flags: held, turnOverHeld: false, layerHold: layer, extraHold: 0), "the layer's keys")
        check(!P.captures(flags: Layer.Device.leftOption, turnOverHeld: false, layerHold: layer, extraHold: 0), "half the chord is not enough")
        check(!P.captures(flags: held, turnOverHeld: false, layerHold: 0, extraHold: 0), "layer off: its keys are nothing")
        check(P.captures(flags: Layer.Device.rightControl, turnOverHeld: false, layerHold: layer, extraHold: Layer.Device.rightControl), "chosen keys")
        check(!P.captures(flags: 0, turnOverHeld: false, layerHold: layer, extraHold: Layer.Device.rightControl), "a plain click is the app's")
    }

    test("pointer place: the layer's keys or Right Option with the TurnOver key place the second reader, other clicks the keyboard's") {
        typealias P = PointerPlaceLogic
        let layer = held
        check(P.isSecond(flags: held, turnOverHeld: false, layerHold: layer), "the layer's keys")
        check(P.isSecond(flags: held | Layer.Device.rightOption, turnOverHeld: true, layerHold: layer), "the layer's keys and the TurnOver key")
        check(P.isSecond(flags: Layer.Device.rightOption, turnOverHeld: true, layerHold: layer), "Right Option with the TurnOver key")
        check(!P.isSecond(flags: 0, turnOverHeld: true, layerHold: layer), "the TurnOver key alone is the keyboard's")
        check(!P.isSecond(flags: Layer.Device.leftOption, turnOverHeld: true, layerHold: layer), "Left Option with the TurnOver key is the keyboard's")
        check(!P.isSecond(flags: Layer.Device.rightOption, turnOverHeld: false, layerHold: layer), "Right Option alone is not")
        check(!P.isSecond(flags: held, turnOverHeld: false, layerHold: 0), "layer off: its keys are nothing")
    }

    test("review layer: the chord can be changed") {
        let mine = Layer.Chord(hold: Layer.Device.rightControl, reverse: Layer.Device.leftShift, word: Layer.Device.leftOption)
        expect(Layer.decide(flags: Layer.Device.rightControl, keyName: "h", chord: mine, armed: false, turnOverKey: false), .review("kb:h"))
        expect(Layer.decide(flags: Layer.Device.rightControl | Layer.Device.leftOption, keyName: "leftArrow", chord: mine, armed: false, turnOverKey: false), .review("kb:option+leftArrow"))
        check(Layer.decide(flags: held, keyName: "h", chord: mine, armed: false, turnOverKey: false) == nil, "the old chord is free")
        let none = Layer.Chord(hold: 0, reverse: 0, word: 0)
        check(Layer.decide(flags: 0, keyName: "h", chord: none, armed: false, turnOverKey: false) == nil, "no keys chosen: never on")
    }

    test("review layer: armed, the plain keys count and Shift and Option are the modifiers") {
        func armed(_ key: String, _ flags: UInt = 0) -> Layer.Decision? { Layer.decide(flags: flags, keyName: key, chord: std, armed: true, turnOverKey: false) }
        expect(armed("h"), .review("kb:h"))
        expect(armed("h", Layer.Generic.shift), .review("kb:shift+h"))
        expect(armed("leftArrow", Layer.Generic.option), .review("kb:option+leftArrow"))
        expect(armed("leftArrow", Layer.Generic.shift), .select("kb:shift+leftArrow"))
        expect(armed("escape"), .off)
        check(armed("h", Layer.Generic.command) == nil, "Command-H is the application's")
        check(armed("h", Layer.Generic.control) == nil, "Control-H is the application's")
        expect(armed("tab", Layer.Generic.shift), .review("kb:shift+tab"))
    }

    test("review layer: only the document's reading scripts may run") {
        for name in ["moveByLine_down", "moveByWord_left", "nextHeading", "previousLink", "vo_nextHeading", "startOfLine", "endOfLine", "topOfDocument", "bottomOfDocument", "sayAllFromHere", "pastEndOfContainer", "startOfContainer"] {
            check(Layer.isAllowed(script: name), "\(name) is allowed")
        }
        for name in ["tabFromCaret", "disablePassThrough", "activatePosition", "selectCharacter_right", "elementsList", "browseModeTrap"] {
            check(!Layer.isAllowed(script: name), "\(name) is not allowed")
        }
    }

    test("read while typing: text fields are taken, passwords and read only fields are not") {
        check(Logic.isTextInput(axRole: "AXTextField", subrole: nil, readOnly: false), "a text field")
        check(Logic.isTextInput(axRole: "AXTextArea", subrole: nil, readOnly: false), "a text area")
        check(Logic.isTextInput(axRole: "AXTextField", subrole: "AXSearchField", readOnly: false), "a search field")
        check(!Logic.isTextInput(axRole: "AXTextField", subrole: "AXSecureTextField", readOnly: false), "a password")
        check(!Logic.isTextInput(axRole: "AXTextArea", subrole: nil, readOnly: true), "read only")
        check(!Logic.isTextInput(axRole: "AXButton", subrole: nil, readOnly: false), "a button")
        check(!Logic.isTextInput(axRole: "AXWebArea", subrole: nil, readOnly: false), "a page")
        check(!Logic.isTextInput(axRole: "AXStaticText", subrole: nil, readOnly: false), "static text")
    }

    func pieces(_ text: String, forward: Bool, byWord: Bool) -> [String] {
        var out: [String] = []
        var at: NSRange?
        while let r = Logic.step(in: text, from: at, forward: forward, byWord: byWord), out.count < 100 {
            out.append((text as NSString).substring(with: r))
            at = r
        }
        return out
    }

    test("read while typing: Right steps forward through the words, Left back through them") {
        expect(pieces("Hello, brave new world", forward: true, byWord: true), ["Hello", "brave", "new", "world"])
        expect(pieces("Hello, brave new world", forward: false, byWord: true), ["world", "new", "brave", "Hello"])
    }

    test("read while typing: characters step whole, a combined character is one step") {
        expect(pieces("ab", forward: true, byWord: false), ["a", "b"])
        expect(pieces("ab", forward: false, byWord: false), ["b", "a"])
        expect(pieces("e\u{301}x", forward: true, byWord: false), ["e\u{301}", "x"])
        expect(pieces("x👍🏽", forward: false, byWord: false), ["👍🏽", "x"])
    }

    test("read while typing: stepping stops at the edges and in empty text") {
        check(Logic.step(in: "", from: nil, forward: true, byWord: true) == nil, "empty, forward")
        check(Logic.step(in: "", from: nil, forward: false, byWord: false) == nil, "empty, back")
        check(Logic.step(in: "one", from: NSRange(location: 0, length: 3), forward: true, byWord: true) == nil, "past the last word")
        check(Logic.step(in: "one", from: NSRange(location: 0, length: 3), forward: false, byWord: true) == nil, "before the first word")
        check(Logic.step(in: "   ", from: nil, forward: true, byWord: true) == nil, "no word in spaces")
    }

    test("read while typing: a stale position starts again instead of failing") {
        let r = Logic.step(in: "one two", from: NSRange(location: 40, length: 3), forward: true, byWord: true)
        expect(r, NSRange(location: 0, length: 3))
        let back = Logic.step(in: "one two", from: NSRange(location: -1, length: 3), forward: false, byWord: true)
        expect(back, NSRange(location: 4, length: 3))
    }

    test("read while typing: a quote puts \"> \" before each line and never ends in a new line") {
        expect(Logic.insertable("Hello there", quoted: true), "> Hello there")
        expect(Logic.insertable("one\ntwo\n", quoted: true), "> one\n> two")
        expect(Logic.insertable("one\n\ntwo", quoted: true), "> one\n>\n> two")
        expect(Logic.insertable("  padded \n", quoted: true), "> padded")
    }

    test("read while typing: an insert is the text as it is, trimmed, and nothing for blank text") {
        expect(Logic.insertable("  Hello there\n", quoted: false), "Hello there")
        expect(Logic.insertable("one\ntwo", quoted: false), "one\ntwo")
        expect(Logic.insertable("", quoted: false), "")
        expect(Logic.insertable(" \n\t ", quoted: true), "")
        expect(Logic.insertable(String(repeating: "a", count: Logic.insertLimit + 50), quoted: false).count, Logic.insertLimit)
    }

    test("review layer: a message heading is a level 2 \"said\" heading") {
        check(ReviewStart.isMessageHeading(title: "Copilot said: Done.", level: 2), "Copilot's reply")
        check(ReviewStart.isMessageHeading(title: "You said: go on", level: 2), "your message")
        check(!ReviewStart.isMessageHeading(title: "Ran git status and 2 other tool calls", level: 3), "a tool call")
        check(!ReviewStart.isMessageHeading(title: "Copilot said: Done.", level: 3), "a said heading at another level")
        check(!ReviewStart.isMessageHeading(title: nil, level: 2), "no title")
    }

    test("type and read: bare arrows read, Right Option reads by word, Right Command moves in the field") {
        let D = Layer.Device.self
        func d(_ k: String, _ held: UInt = 0, turnOver: Bool = false) -> Layer.Decision? {
            Layer.decideTypeThrough(flags: held, keyName: k, turnOverKey: turnOver)
        }
        expect(d("upArrow"), .review("kb:upArrow"))
        expect(d("leftArrow", D.rightOption), .review("kb:option+leftArrow"))
        expect(d("leftArrow", D.rightCommand), .select("kb:leftArrow"))
        for held in [D.leftShift, D.leftOption, D.leftCommand, D.rightShift, D.leftOption | D.leftShift, D.rightOption | D.rightCommand] {
            check(d("rightArrow", held) == nil, "arrow with \(held) is the field's own")
        }
        expect(d("home"), .review("kb:home"))
        check(d("end", D.leftCommand) == nil && d("pageUp", D.leftShift) == nil, "Cmd End and Shift Page Up are the field's")
    }

    test("type and read: typing, Return, Escape and special characters go to the field; Left Option reads") {
        let D = Layer.Device.self
        func d(_ k: String, _ held: UInt = 0) -> Layer.Decision? { Layer.decideTypeThrough(flags: held, keyName: k, turnOverKey: false) }
        for k in ["h", "a", "3", ",", "space", "enter", "escape", "tab", "delete", "-"] { check(d(k) == nil, "\(k) is typed") }
        check(d("h", D.leftShift) == nil && d("h", D.leftCommand) == nil && d("h", D.rightOption) == nil, "capitals, Cmd and Right Option letters are the field's")
        expect(d("h", D.leftOption), .review("kb:h"))
        expect(d("h", D.leftOption | D.leftShift), .review("kb:shift+h"))
        expect(d("1", D.leftOption), .review("kb:1"))
        expect(d("enter", D.leftOption), .activate)
        expect(d("tab", D.leftOption | D.rightShift), .review("kb:shift+tab"))
        check(d("h", D.leftOption | D.leftCommand) == nil, "Option-Cmd letters are the field's")
        check(d("-", D.leftOption) == nil && d("space", D.leftOption) == nil, "other Left Option keys are the field's")
        check(Layer.decideTypeThrough(flags: 0, keyName: "upArrow", turnOverKey: true) == nil, "the VoiceOver key is never taken")
        check(d("leftArrow", D.leftOption) == nil, "Left Option with an arrow moves by word in the field")
    }

    test("type and read places: a field is its app, name and role; a choice beats the recipe; old choices go") {
        typealias P = TypeThroughLogic
        let box = P.key(bundle: "b", label: " Ask Copilot ", role: "AXTextArea")
        expect(box, "field|b|Ask Copilot|AXTextArea")
        check(box != P.key(bundle: "b", label: nil, role: "AXTextArea"), "an unnamed field is another place")
        let now = Date()
        check(!P.wanted(box, in: [:], recipe: nil), "off by default")
        check(P.wanted(box, in: [:], recipe: true), "the recipe turns it on")
        let off = P.remembering(false, key: box, in: [:], now: now)
        check(!P.wanted(box, in: off, recipe: true), "a choice made beats the recipe")
        var t: [String: P.Place] = [:]
        for i in 0..<(P.limit + 5) { t = P.remembering(true, key: "k\(i)", in: t, now: now.addingTimeInterval(Double(i))) }
        expect(t.count, P.limit)
        check(t["k0"] == nil && t["k\(P.limit + 4)"] != nil, "the oldest go first")
    }
}
