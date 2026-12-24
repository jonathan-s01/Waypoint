// SPDX-License-Identifier: GPL-3.0-or-later
// Answers from applications that no arithmetic was ready for, and looks that must not repeat at every tick (the
// whole-project review, 24 Dec 2026).
import Foundation
import ApplicationServices
import TurnOverAX
import TurnOverCore

func oddAnswersTests() {
    test("text ranges: one whose end is past any number is no answer") {
        let sound = cfRange(axRangeValue(3, 4))
        expect(sound?.location, 3)
        expect(sound?.length, 4)
        check(cfRange(axRangeValue(5, Int.max)) == nil, "it would overflow as its end is worked out")
        check(cfRange(axRangeValue(Int.max, 0)) != nil, "no selection (NSNotFound) is still told as before")
    }
    test("progress bars: a number far past a percentage is not said and does not end the reader") {
        expect(TurnOverObject.progressSpeech(NSNumber(value: 0.55)), "55 percent")
        expect(TurnOverObject.progressSpeech(NSNumber(value: 100)), "100 percent")
        for odd in [1e300, 5000, -1, Double.nan, .infinity] { check(TurnOverObject.progressSpeech(NSNumber(value: odd)) == nil, "\(odd)") }
    }
    test("flat view: names are asked for around the cursor, and not past a page that became shorter") {
        expect(FlatView.namesWindow(cursor: 5, count: 20), [3, 4, 5, 6, 7, 8, 9])
        expect(FlatView.namesWindow(cursor: 0, count: 3), [0, 1, 2])
        expect(FlatView.namesWindow(cursor: 50, count: 10), [])
        expect(FlatView.namesWindow(cursor: 0, count: 0), [])
    }
    test("Google Docs: a region that is not there is looked for less and less often") {
        var looking = GoogleDocs.Backoff()
        let start = Date()
        var looks: [Double] = []
        for tick in 0..<300 {   // half a minute of ticks, ten a second
            let t = Double(tick) / 10
            if looking.isDue(at: start.addingTimeInterval(t)) { looks.append(t) }
        }
        check(looks.first == 0, "at once the first time")
        check(looks.count <= 8, "\(looks.count) looks in half a minute, not 300")
        check(zip(looks, looks.dropFirst()).allSatisfy { $1 - $0 <= 8.2 }, "and never given up")
    }
    test("word and character: what is more than one character is said as it is") {
        expect(VoiceOverKeysPlugin.characterName("a"), Symbols.name(of: "a"))
        expect(VoiceOverKeysPlugin.characterName(""), Symbols.name(of: " "))
        expect(VoiceOverKeysPlugin.characterName("image, sunset"), "image, sunset")
    }
}
