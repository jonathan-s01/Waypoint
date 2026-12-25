// SPDX-License-Identifier: GPL-3.0-or-later
// The files that hold what the user made: an unreadable one is never written over, and a change to an app's keys holds.
import Foundation
import TurnOverCore

func keptFileTests() {
    func folder() -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("kept-file-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }
    test("kept file: what is saved comes back, and no file is no value") {
        let dir = folder(); defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("a.json")
        check(KeptFile.load(url, as: [String].self) == nil, "none yet")
        check(KeptFile.save(["x", "y"], to: url), "saved")
        expect(KeptFile.load(url, as: [String].self), ["x", "y"])
    }
    test("kept file: one that cannot be read is moved aside, and an earlier one set aside stays") {
        let dir = folder(); defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("a.json")
        for broken in ["first", "second"] {
            try broken.write(to: url, atomically: true, encoding: .utf8)
            check(KeptFile.load(url, as: [String].self) == nil, "not read")
            check(KeptFile.save([String](), to: url), "the next save has a clear place")
        }
        expect(try String(contentsOf: dir.appendingPathComponent("a.unreadable.json"), encoding: .utf8), "first")
        expect(try String(contentsOf: dir.appendingPathComponent("a.unreadable-2.json"), encoding: .utf8), "second")
    }
    test("kept file: a save that fails says so") {
        let dir = folder(); defer { try? FileManager.default.removeItem(at: dir) }
        check(!KeptFile.save(["x"], to: dir.appendingPathComponent("missing/a.json")), "no such folder")
    }
    test("app keys: a key given to a command that also has it as its own stays away once taken") {
        var s = AppKeysLogic.Saved()
        s.give("kb:t", to: "today", in: "app")
        expect(AppKeysLogic.keys(own: ["kb:t"], removed: s.removed["app"]?["today"] ?? [], added: s.added["app"]?["today"] ?? []), ["kb:t"])
        s.take("kb:t", from: "today", in: "app")
        expect(AppKeysLogic.keys(own: ["kb:t"], removed: s.removed["app"]?["today"] ?? [], added: s.added["app"]?["today"] ?? []), [])
        s.give("kb:t", to: "today", in: "app")
        expect(AppKeysLogic.keys(own: ["kb:t"], removed: s.removed["app"]?["today"] ?? [], added: s.added["app"]?["today"] ?? []), ["kb:t"], "given again")
        s.forget("today", in: "app")
        expect(s, AppKeysLogic.Saved(), "its own keys again leaves nothing behind")
    }
    test("remembered choices: the oldest go when there are too many") {
        let table = Dictionary(uniqueKeysWithValues: (0..<10).map { ("k\($0)", $0) })
        expect(RememberedTableLogic.trimmed(table, limit: 3) { $0 }, ["k7": 7, "k8": 8, "k9": 9])
        expect(RememberedTableLogic.trimmed(table, limit: 10) { $0 }, table)
    }
    test("app keys: a file with only one of its two parts is read") {
        let s = try JSONDecoder().decode(AppKeysLogic.Saved.self, from: Data(#"{"added":{"app":{"today":["kb:t"]}}}"#.utf8))
        expect(s.added["app"]?["today"], ["kb:t"])
        expect(s.removed, [:])
    }
}
