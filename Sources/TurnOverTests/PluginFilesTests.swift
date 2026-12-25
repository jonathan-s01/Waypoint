// SPDX-License-Identifier: GPL-3.0-or-later
// The plugin files TurnOver writes for the person: the names they get, and not writing over ones it cannot read
// (the whole-project review, 24 Dec 2026).
import Foundation
import TurnOverCore

func pluginFilesTests() {
    test("plugin matching: a match is looked for only as far as it is needed") {
        expect(ElementMatcher.matchesNeeded(nth: 1), 1)
        expect(ElementMatcher.matchesNeeded(nth: 3), 3)
        check(ElementMatcher.matchesNeeded(nth: -1) > 1000, "the last one needs them all")
    }
    test("your changes: the plugin made for an app always has a name that loads") {
        expect(PluginMaker.changesID(for: "com.apple.Safari"), "my-com-apple-Safari", "as it always was")
        let long = "com.example." + String(repeating: "verylongname.", count: 8)
        for bundle in [long + "one", long + "two", "com.exämple.app"] {
            check(PluginManifest.isValidID(PluginMaker.changesID(for: bundle)), "\(bundle) gives a plain name")
        }
        check(PluginMaker.changesID(for: long + "one") != PluginMaker.changesID(for: long + "two"), "two long ones stay apart")
    }
    test("your changes: a file that cannot be read is known, so it is not written over") {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("plugin-files-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        check(PluginMaker.unreadable(in: dir) == nil, "none yet")
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let manifest = PluginManifest(id: dir.lastPathComponent, name: "Sample", version: "1", apps: ["com.example.app"])
            try JSONEncoder().encode(manifest).write(to: dir.appendingPathComponent("manifest.json"))
            try Data(#"{"labels": []}"#.utf8).write(to: dir.appendingPathComponent("profile.json"))
            expect(PluginMaker.unreadable(in: dir), nil, "a good one")
            try Data(#"{"labels": ["#.utf8).write(to: dir.appendingPathComponent("profile.json"))
            check(PluginMaker.unreadable(in: dir) != nil, "a damaged one")
        } catch { check(false, "\(error)") }
    }
}
