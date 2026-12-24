// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
import TurnOverCore

func typingRecorderTests() {
    test("typing recorder: the excerpt marks the caret and shows the length") {
        expect(TypingRecorder.excerpt("hello world", caret: 5, length: 0), "(11 chars, caret 5) hello▮ world")
        expect(TypingRecorder.excerpt("a\nb", caret: 2, length: 0), "(3 chars, caret 2) a⏎▮b")
        expect(TypingRecorder.excerpt("abcdef", caret: 1, length: 2), "(6 chars, caret 1+2) a▮bc▮def")
    }
    test("typing recorder: a long field shows the text around the caret only") {
        let text = String(repeating: "x", count: 100) + "|" + String(repeating: "y", count: 100)
        let shown = TypingRecorder.excerpt(text, caret: 100, length: 0, around: 3)
        expect(shown, "(201 chars, caret 100) …xxx▮|yy…")
    }
    test("typing recorder: an unreadable caret still shows the start of the text") {
        expect(TypingRecorder.excerpt("abc", caret: nil, length: 0), "(3 chars) abc")
        expect(TypingRecorder.excerpt("abc", caret: 9, length: 0), "(3 chars) abc")
    }
    test("typing recorder: a caret or length no text could have is taken as unreadable, not read") {
        for (caret, length) in [(-1, 0), (0, -1), (2, -2), (Int.max, 1), (1, Int.max), (Int.min, Int.min), (4, 0)] {
            expect(TypingRecorder.excerpt("abc", caret: caret, length: length), "(3 chars) abc", "caret \(caret), length \(length)")
        }
        expect(TypingRecorder.excerpt("abc", caret: 3, length: 0), "(3 chars, caret 3) abc▮", "the very end is a place")
        expect(TypingRecorder.excerpt("abc", caret: 1, length: 1, around: Int.max / 4), "(3 chars, caret 1+1) a▮b▮c")
    }
    test("typing recorder: a long text is asked for around the caret only") {
        expect(TypingRecorder.window(caret: 5000, length: 0, total: 10_000), NSRange(location: 4940, length: 120))
        expect(TypingRecorder.window(caret: 10, length: 5, total: 10_000), NSRange(location: 0, length: 75))
        expect(TypingRecorder.window(caret: 10_000, length: 0, total: 10_000), NSRange(location: 9940, length: 60))
        for (caret, length) in [(-1, 0), (0, -1), (10_001, 0), (Int.max, Int.max), (9_999, 2), (0, 9_000)] {
            check(TypingRecorder.window(caret: caret, length: length, total: 10_000) == nil, "caret \(caret), length \(length)")
        }
    }
    test("typing recorder: marks older than two days are removed, newer ones stay") {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("typing-marks-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let old = dir.appendingPathComponent("old.txt"), new = dir.appendingPathComponent("new.txt")
        for f in [old, new] { try Data("x".utf8).write(to: f) }
        try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(-3 * 24 * 3600)], ofItemAtPath: old.path)
        TypingRecorder.removeOld(in: dir)
        expect(try FileManager.default.contentsOfDirectory(atPath: dir.path), ["new.txt"])
    }
    test("typing recorder: a mark keeps 30 seconds each side, in time order") {
        let mark = Date(timeIntervalSince1970: 1000)
        func entry(_ s: TimeInterval, _ t: String) -> TypingRecorder.Entry { .init(at: mark.addingTimeInterval(s), kind: "KEY", text: t) }
        let kept = TypingRecorder.window([entry(5, "d"), entry(-31, "a"), entry(-30, "b"), entry(30, "e"), entry(31, "f"), entry(-1, "c")], markedAt: mark)
        expect(kept.map(\.text), ["b", "c", "d", "e"])
    }
    test("typing recorder: the summary counts keys, speech and cuts") {
        let at = Date(timeIntervalSince1970: 1000)
        let all = ["KEY", "KEY", "SAID", "CANCEL"].map { TypingRecorder.Entry(at: at, kind: $0, text: "x") }
        let lines = TypingRecorder.summary(all).split(separator: "\n").map(String.init)
        expect(lines.contains("keys 2"), true)
        expect(lines.contains("said 1"), true)
        expect(lines.contains("speech cuts 1"), true)
    }
    test("stale focus: a group the application no longer has focused gives way to the field the keys go to") {
        expect(StaleFocus.shouldTake(heldIsEditable: false, heldHasText: false, namedIsEditable: true, same: false), true)
        expect(StaleFocus.shouldTake(heldIsEditable: false, heldHasText: false, namedIsEditable: true, same: true), false)
        expect(StaleFocus.shouldTake(heldIsEditable: true, heldHasText: true, namedIsEditable: true, same: false), false)
        expect(StaleFocus.shouldTake(heldIsEditable: false, heldHasText: true, namedIsEditable: true, same: false), false)
        expect(StaleFocus.shouldTake(heldIsEditable: false, heldHasText: false, namedIsEditable: false, same: false), false)
    }
    test("stale focus: an editable field that is gone gives way to the one the keys go to") {
        expect(StaleFocus.shouldTake(heldIsEditable: true, heldHasText: true, heldIsGone: true, namedIsEditable: true, same: false), true)
        expect(StaleFocus.shouldTake(heldIsEditable: true, heldHasText: true, heldIsGone: false, namedIsEditable: true, same: false), false)
    }
    test("stale focus: typed characters, Backspace and the arrows act on a field") {
        expect(StaleFocus.actsOnField(typedCharacter: "a", keyName: "a"), true)
        expect(StaleFocus.actsOnField(typedCharacter: nil, keyName: "leftArrow"), true)
        expect(StaleFocus.actsOnField(typedCharacter: nil, keyName: "backspace"), true)
        expect(StaleFocus.actsOnField(typedCharacter: nil, keyName: "escape"), false)
    }
    test("stale focus: a focus held in a background app gives way to the front app's field that has the keys") {
        expect(StaleFocus.heldIsInBackground(heldInFront: false, fieldInFront: true), true)
        expect(StaleFocus.heldIsInBackground(heldInFront: true, fieldInFront: true), false)
        expect(StaleFocus.heldIsInBackground(heldInFront: false, fieldInFront: false), false)
    }
    test("typed word: after a miss the field is waited for briefly, until the miss is old") {
        expect(TurnOverObject.fieldWaitAttempts(sinceMiss: 1), 3)
        expect(TurnOverObject.fieldWaitAttempts(sinceMiss: 60), 10)
    }
    test("typed word: a caret trailing the text does not put the word's start on the word before") {
        expect(TurnOverObject.wordStart(caret: 426, expected: 427), 427)
        expect(TurnOverObject.wordStart(caret: 427, expected: 427), 427)
        expect(TurnOverObject.wordStart(caret: 428, expected: 427), 428)
        expect(TurnOverObject.wordStart(caret: 100, expected: 427), 100)
        expect(TurnOverObject.wordStart(caret: 426, expected: nil), 426)
        // "chat and": the caret trails by one, the key lies past it, and the word is "and", not "chat".
        let r = Speech.fieldWord(endedBy: " ", before: "chat an▮d ".replacingOccurrences(of: "▮", with: ""), notBefore: 5)
        expect(r.word, "and")
    }
    test("typed word: after a Backspace the ending key is found just past a trailing caret, not the space before") {
        // "…effectivly want ": caret 17 (before the key), the word retyped after Backspace, so no start is known:
        // looked for from one before the caret on, the first space is the key and the word is "want".
        let text = "effectivly want "
        let caret = 14
        let r = Speech.fieldWord(endedBy: " ", before: text, notBefore: caret - 1)
        expect(r.taken, true)
        expect(r.word, "want")
        // A space before the word's start is not mistaken for the key.
        let early = Speech.fieldWord(endedBy: " ", before: "want ", notBefore: 4)
        expect(early.word, "want")
        expect(Speech.fieldWord(endedBy: " ", before: "want", notBefore: 3).taken, false)
    }
    test("typed word: a space the field holds as a no-break space ends the word") {
        let r = Speech.fieldWord(endedBy: " ", before: "i am on\u{a0}", notBefore: 5)
        expect(r.taken, true)
        expect(r.word, "on")
        let t0 = Date()
        TextNews.apply(type: 7, text: "", pid: 7007, at: t0)
        TextNews.reset()
        TextNews.startFresh()
        for c in "on" { TextNews.apply(type: 3, text: String(c), pid: 7007, at: t0) }
        TextNews.apply(type: 3, text: "\u{a0}", pid: 7007, at: t0)
        expect(TextNews.takeBoundary(for: " ", typed: "on", edited: false, now: t0), "on")
    }
    test("typed word: Backspaces that only take back the word's own letters leave the word known by the keys") {
        let oldSink = Speech.sink; defer { Speech.sink = oldSink; Speech.clearTypedWordBuffer() }
        Speech.sink = { _ in }
        Speech.clearTypedWordBuffer()
        for c in "abc" { Speech.speakTypedCharacter(c, inEditable: true) }
        for _ in 0..<3 { Speech.speakTypedCharacter("\u{8}", inEditable: true) }
        let kept = Speech.typedWordState()
        Speech.clearTypedWordBuffer()   // (the Backspace's caret read forgets the word)
        Speech.noteBackspace(keeping: kept)
        for c in "def" { Speech.speakTypedCharacter(c, inEditable: true) }
        expect(Speech.typedWordSoFar, "def")
        expect(Speech.typedWordIsWhole, true)
        // One Backspace more than the word had goes into the text before: only the field knows the word then.
        Speech.clearTypedWordBuffer()
        Speech.speakTypedCharacter("x", inEditable: true)
        for _ in 0..<2 { Speech.speakTypedCharacter("\u{8}", inEditable: true) }
        expect(Speech.typedWordIsWhole, false)
        Speech.noteBackspace(keeping: Speech.typedWordState())
        Speech.speakTypedCharacter("y", inEditable: true)
        expect(Speech.typedWordSoFar, "y")
        expect(Speech.typedWordIsWhole, false)
    }
    test("typed word: a start that fell on the space before the word skips that space, and the next start is past the word") {
        // "2,  there ": the caret trailed by one, so the start (192) lay on the old space at 191.
        let text = "2,  there "
        let old = Speech.fieldWord(endedBy: " ", before: text, notBefore: 2)
        expect(old.word, nil)
        let r = Speech.fieldWord(endedBy: " ", before: text, notBefore: 2, skippingEmpty: true)
        expect(r.taken, true)
        expect(r.word, "there")
        expect(r.next, text.utf16.count)
    }
    test("typing recorder: notification detail is written out, with its text and nesting") {
        expect(TypingRecorder.describeNews("AXValueChanged", info: nil), "ValueChanged (no detail)")
        let line = TypingRecorder.describeNews("AXValueChanged", info: ["AXTextChangeValue": "a", "AXTextStateChangeType": 1, "AXTextChangeValues": [["AXTextChangeValue": "b"]]])
        expect(line, "ValueChanged {TextChangeValue: \"a\", TextChangeValues: [{TextChangeValue: \"b\"}], TextStateChangeType: 1}")
    }
    test("text news: a typed word is told from the inserts, when its letters agree with those typed") {
        TextNews.reset()
        let t0 = Date()
        TextNews.apply(type: 3, text: " ", pid: 7001, at: t0)   // a word before it ends: the word after starts clean
        for c in "hello" { TextNews.apply(type: 3, text: String(c), pid: 7001, at: t0) }
        TextNews.apply(type: 3, text: " ", pid: 7001, at: t0)
        expect(TextNews.takeBoundary(for: " ", typed: "help", edited: false, now: t0), nil)   // letters that disagree
        TextNews.reset()
        TextNews.apply(type: 3, text: " ", pid: 7001, at: t0)
        for c in "hello" { TextNews.apply(type: 3, text: String(c), pid: 7001, at: t0) }
        TextNews.apply(type: 3, text: " ", pid: 7001, at: t0)
        expect(TextNews.takeBoundary(for: " ", typed: "hello", edited: false, now: t0), "hello")
        expect(TextNews.takeBoundary(for: " ", typed: "hello", edited: false, now: t0), nil)   // taken once
    }
    test("text news: a Backspace inside a word, a paste and a placeholder are followed or refused") {
        let t0 = Date()
        TextNews.reset()
        TextNews.apply(type: 3, text: " ", pid: 7002, at: t0)
        for c in "thinks" { TextNews.apply(type: 3, text: String(c), pid: 7002, at: t0) }
        TextNews.apply(type: 1, text: "s", pid: 7002, at: t0)
        TextNews.apply(type: 3, text: ",", pid: 7002, at: t0)
        // The letters typed since the Backspace are its end; all that was typed matches the whole word too.
        expect(TextNews.takeBoundary(for: ",", typed: "k", edited: true, now: t0), "think")
        // A placeholder ("Type a message") and a paste make the word unfollowable until the next ending.
        TextNews.apply(type: 2, text: "Type a message\n", pid: 7002, at: t0)
        TextNews.apply(type: 3, text: "t", pid: 7002, at: t0)
        TextNews.apply(type: 3, text: " ", pid: 7002, at: t0)
        expect(TextNews.takeBoundary(for: " ", typed: "t", edited: false, now: t0), nil)
        TextNews.apply(type: 3, text: "o", pid: 7002, at: t0)
        TextNews.apply(type: 3, text: " ", pid: 7002, at: t0)
        expect(TextNews.takeBoundary(for: " ", typed: "o", edited: false, now: t0), "o")
        // A Backspace with nothing of the word to take it from, and a deleted character told on its own.
        TextNews.apply(type: 1, text: "e", pid: 7002, at: t0)
        expect(TextNews.takeDeletion(since: t0), "s")   // oldest first
        expect(TextNews.takeDeletion(since: t0), "e")
        expect(TextNews.takeDeletion(since: t0), nil)
    }
    test("text news: a boundary no one asked for is skipped, and old news is not used") {
        let t0 = Date()
        TextNews.reset()
        TextNews.apply(type: 3, text: " ", pid: 7003, at: t0)
        for c in "one" { TextNews.apply(type: 3, text: String(c), pid: 7003, at: t0) }
        TextNews.apply(type: 3, text: " ", pid: 7003, at: t0)
        TextNews.apply(type: 3, text: " ", pid: 7003, at: t0)   // a second space: empty word, never taken as a word
        expect(TextNews.takeBoundary(for: " ", typed: "one", edited: false, now: t0.addingTimeInterval(10)), nil)
        expect(TextNews.isLive(pid: 7003, now: t0.addingTimeInterval(1)), true)
        expect(TextNews.isLive(pid: 7003, now: t0.addingTimeInterval(10)), false)
        expect(TextNews.isLive(pid: 7004, now: t0), false)
    }
    test("typing: a hint after the caret is told from the rest of the line") {
        func ghost(_ was: String, _ wasAt: Int, _ now: String, _ at: Int) -> String? { AXHandler.ghostText(was: was, caretWas: wasAt, value: now, caret: at) }
        expect(ghost("/comp", 5, "/compact optional focus", 8), "optional focus", "a hint that came with the command")
        expect(ghost("hello world", 11, "hello xworld", 7), nil, "back into the line with the arrows, then a letter")
        expect(ghost("hello world ", 12, "hello xworld ", 7), nil, "white space at the end changes nothing")
        expect(ghost("", 0, "a", 1), nil, "typing")
        expect(ghost("say", 3, "say()", 4), nil, "one closing bracket is not a hint")
        expect(ghost("ab", 99, "ab hint", -4), "ab hint", "a caret out of range is held to the text")
    }

    test("text news: the character a Backspace removed is the one the text lost, whatever the caret said") {
        expect(EditableText.lostCharacter(before: "hey ther eh", after: "hey ther e"), "h")
        expect(EditableText.lostCharacter(before: "doing", after: "doin"), "g")
        expect(EditableText.lostCharacter(before: "a\n\nb", after: "a\nb"), "\n")
        expect(EditableText.lostCharacter(before: "abc", after: "abc"), nil)   // not yet changed
        expect(EditableText.lostCharacter(before: "abc", after: "xb"), nil)   // changed some other way
    }
    test("text news: the first word after a new line is told from the news though the line itself sent none") {
        let t0 = Date()
        TextNews.apply(type: 7, text: "", pid: 7005, at: t0)   // (the process the news comes from)
        TextNews.reset()
        TextNews.startFresh()
        TextNews.apply(type: 3, text: "i", pid: 7005, at: t0)
        TextNews.apply(type: 3, text: " ", pid: 7005, at: t0)
        expect(TextNews.takeBoundary(for: " ", typed: "i", edited: false, now: t0), "i")
    }
    test("text news: a Backspace the field sent no detail for is taken from the word once, though its news comes late") {
        let t0 = Date()
        TextNews.apply(type: 7, text: "", pid: 7006, at: t0)
        TextNews.reset()
        TextNews.startFresh()
        for c in "hti" { TextNews.apply(type: 3, text: String(c), pid: 7006, at: t0) }
        TextNews.noteLostCharacter("i", pid: 7006, at: t0)
        TextNews.noteLostCharacter("t", pid: 7006, at: t0)
        TextNews.apply(type: 1, text: "i", pid: 7006, at: t0)   // the news of the first, late: not taken twice
        for c in "it" { TextNews.apply(type: 3, text: String(c), pid: 7006, at: t0) }
        TextNews.apply(type: 3, text: " ", pid: 7006, at: t0)
        expect(TextNews.takeBoundary(for: " ", typed: "hit", edited: false, now: t0), "hit")
    }
}
