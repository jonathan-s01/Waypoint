// SPDX-License-Identifier: GPL-3.0-or-later
// The command bar's model-free parts: what the model is shown, how its answer is read, and the checks that keep any
// plan to the commands Waypoint has. The model itself and the running of a plan are tried by ear (System/CommandBar*.swift).
import Foundation
import TurnOverCore

private func entry(_ name: String, _ kind: AnywhereKind, id: String? = nil, enabled: Bool = true) -> AnywhereEntry {
    AnywhereEntry(id: id ?? "\(kind.rawValue):\(name)", name: name, kind: kind, enabled: enabled)
}

private let known = [
    entry("Safari", .app), entry("Visual Studio Code", .app), entry("System Settings", .app, id: "app:/System/Applications/System Settings.app"),
    entry("New Window", .menuCommand, id: "menu:com.apple.Safari:File>New Window"),
    entry("Delete Mail", .menuCommand), entry("Send Message", .menuCommand), entry("Show Sidebar", .menuCommand),
    entry("Appearance", .menuCommand, id: "menu:com.apple.systempreferences:View>Appearance"),
    entry("Dimmed Item", .menuCommand, enabled: false),
    entry("Inbox", .region, id: "region:Inbox"), entry("Reply", .action), entry("Read window", .command),
]

private func step(_ tool: String, _ name: String) -> RawCommandStep { RawCommandStep(tool: tool, name: name) }

func commandBarTests() {
    typealias L = CommandBarLogic

    test("command bar: the model's answer is found in plain JSON, in a code fence, or after chat") {
        let plain = #"{"steps":[{"tool":"open_app","name":"Safari"}],"cannot":""}"#
        let want = RawCommandReply(steps: [step("open_app", "Safari")], cannot: "")
        expect(L.parseReply(plain), want, "plain")
        expect(L.parseReply("```json\n" + plain + "\n```"), want, "fenced")
        expect(L.parseReply("Sure! Here you go: " + plain + " Hope that helps {not json}"), want, "chat around it")
        expect(L.parseReply(#"{"steps":[{"tool":"region","name":"a } brace"}]}"#)?.steps.first?.name ?? "", "a } brace", "a brace inside a string")
    }

    test("command bar: an answer that is not shaped as asked is not a plan") {
        check(L.parseReply("I cannot do that") == nil, "no JSON")
        check(L.parseReply(#"{"steps":"open Safari"}"#) == nil, "steps that are not a list")
        check(L.parseReply(#"{"steps":[{"tool":"open_app"}]}"#) == nil, "a step with no name")
        check(L.parseReply(#"{"steps":[1]}"#) == nil, "a step that is not an object")
        expect(L.parseReply(#"{"cannot":"no tool for that"}"#)?.cannot ?? "", "no tool for that", "a reason alone")
    }

    test("command bar: a plan is made only of known tools and names, and says what it does in one sentence") {
        let r = RawCommandReply(steps: [step("open_app", "safari"), step("menu_command", "New window")], cannot: "")
        // The second step belongs to the app being opened, so it is looked up once Safari is in front.
        guard case .plan(let plan) = L.validate(r, entries: known) else { check(false, "expected a plan"); return }
        expect(plan.steps.map(\.name), ["Safari", "New window"], "the first is the list's name")
        expect(plan.steps.map(\.late), [false, true], "after switching apps a step waits for the app")
        expect(plan.sentence, "open Safari, then choose New window", "one sentence")
        check(!plan.isRisky, "nothing risky")
        let here = RawCommandReply(steps: [step("menu_command", "new window"), step("region", "Inbox")], cannot: "")
        guard case .plan(let two) = L.validate(here, entries: known) else { check(false, "expected a plan"); return }
        expect(two.steps.map(\.entryID), ["menu:com.apple.Safari:File>New Window", "region:Inbox"], "in the same app both are found now")
    }

    test("command bar: anything that is not in the list rejects the whole plan") {
        @MainActor func rejected(_ steps: [RawCommandStep], _ why: String) {
            guard case .rejected = L.validate(RawCommandReply(steps: steps, cannot: ""), entries: known) else { check(false, why); return }
        }
        rejected([step("run_shell", "ls")], "an unknown tool")
        rejected([step("open_app", "Netscape")], "an app that is not there")
        rejected([step("menu_command", "Safari")], "a name from another tool's list")
        rejected([step("menu_command", "Dimmed Item")], "a command that cannot be chosen now")
        rejected([step("open_app", "Safari"), step("open_app", "Nope")], "one bad step in a good plan")
        rejected([step("open_app", "")], "an empty name")
        rejected([step("open_app", "Safari"), step("open_app", "Safari"), step("open_app", "Safari"), step("open_app", "Safari"), step("open_app", "Safari")], "more steps than allowed")
        expect(L.validate(RawCommandReply(steps: [], cannot: "nothing fits"), entries: known), .cannot("nothing fits"), "no steps with a reason")
        guard case .rejected = L.validate(RawCommandReply(steps: [], cannot: ""), entries: known) else { check(false, "no steps and no reason"); return }
    }

    test("command bar: a name means one result: by its whole name, or every word of it, never a guess") {
        let two = [entry("Visual Studio Code", .app), entry("Visual Studio", .app), entry("Studio Display Calibrator", .app)]
        expect(L.resolve("visual studio code", kind: .app, in: two)?.name ?? "", "Visual Studio Code", "whole name")
        expect(L.resolve("Visual Studio", kind: .app, in: two)?.name ?? "", "Visual Studio", "a whole name wins over longer ones")
        expect(L.resolve("calibrator", kind: .app, in: two)?.name ?? "", "Studio Display Calibrator", "one result starts the word")
        check(L.resolve("studio", kind: .app, in: two) == nil, "several results: no guess")
        check(L.resolve("Safari", kind: .menuCommand, in: known) == nil, "only the tool's own kind")
    }

    test("command bar: risky steps are marked, in the list and in an app not yet in front") {
        @MainActor func risky(_ steps: [RawCommandStep]) -> Bool? {
            guard case .plan(let p) = L.validate(RawCommandReply(steps: steps, cannot: ""), entries: known) else { return nil }
            return p.isRisky
        }
        expect(risky([step("menu_command", "Delete Mail")]), true, "delete")
        expect(risky([step("menu_command", "Send Message")]), true, "send")
        expect(risky([step("menu_command", "Appearance")]), true, "a command in System Settings")
        expect(risky([step("menu_command", "Show Sidebar")]), false, "an ordinary command")
        expect(risky([step("open_app", "System Settings"), step("menu_command", "Appearance")]), true, "a step in System Settings, found when it is in front")
        expect(risky([step("open_app", "System Settings")]), false, "opening it only takes you there")
        expect(risky([step("open_app", "Safari"), step("menu_command", "Quit Safari")]), true, "quit, in an app not yet in front")
        guard case .plan(let p) = L.validate(RawCommandReply(steps: [step("menu_command", "Show Sidebar"), step("menu_command", "Delete Mail")], cannot: ""), entries: known) else { check(false, "plan"); return }
        expect(p.riskySentence, "choose Delete Mail", "only the risky step is read for the extra Return")
        check(L.isRisky(name: "Buy Now", kind: .action, entryID: nil, afterOpening: nil), "buy")
        check(!L.isRisky(name: "Rebuy", kind: .action, entryID: nil, afterOpening: nil), "whole words only")
    }

    test("command bar: the model is shown the names that look like the request first, in a bounded list, and never a dimmed one") {
        var many = (0..<200).map { entry("Command \($0)", .menuCommand) }
        many.append(entry("Toggle Dark Mode", .menuCommand))
        many.append(entry("Hidden Dark Mode", .menuCommand, enabled: false))
        let list = L.toolList(request: "turn on dark mode", entries: many)
        let menus = list.first { $0.tool == .menuCommand }?.names ?? []
        expect(menus.first ?? "", "Toggle Dark Mode", "the one that fits comes first")
        expect(menus.count, CommandTool.menuCommand.listLimit, "bounded")
        check(!menus.contains("Hidden Dark Mode"), "a dimmed one is not offered")
        let p = L.prompt(request: "turn on dark mode", entries: many, frontApp: "Safari")
        check(p.user.contains("Request: turn on dark mode") && p.user.contains("App in front: Safari"), "the request and the front app")
        check(p.system.contains("open_app") && p.system.contains("JSON"), "the answer is asked for as JSON with the tools named")
        check(p.user.count < 4_000, "short enough for a small model")
        let long = L.prompt(request: String(repeating: "x", count: 5_000), entries: [], frontApp: nil)
        check(long.user.count < 400, "a very long request is cut")
    }

    test("command bar: the schema held to the model allows only the known tools") {
        let schema = L.replySchema
        let steps = (schema["properties"] as? [String: Any])?["steps"] as? [String: Any]
        let tool = (((steps?["items"] as? [String: Any])?["properties"] as? [String: Any])?["tool"]) as? [String: Any]
        expect(tool?["enum"] as? [String] ?? [], ["open_app", "menu_command", "item_action", "region", "waypoint_command"], "the tool names")
        check((try? JSONSerialization.data(withJSONObject: schema)) != nil, "it is valid JSON")
    }

    test("command bar: which Ollama model is asked: the named one, else a quick one that answers straight away") {
        let installed: [(name: String, size: Int64)] = [("deepseek-r1:32b", 19), ("qwen2.5-coder:32b", 19), ("llama3.2:3b", 2), ("nomic-embed-text:latest", 1)]
        expect(L.chooseOllamaModel(installed: installed, preferred: "qwen2.5-coder:32b") ?? "", "qwen2.5-coder:32b", "the named one")
        expect(L.chooseOllamaModel(installed: installed, preferred: "gone:1b") ?? "", "llama3.2:3b", "a named one that is not installed")
        expect(L.chooseOllamaModel(installed: Array(installed.prefix(2)), preferred: nil) ?? "", "qwen2.5-coder:32b", "a reasoning model is not chosen")
        check(L.chooseOllamaModel(installed: [installed[0], installed[3]], preferred: nil) == nil, "only a reasoning or embedding model: none")
        check(L.chooseOllamaModel(installed: [], preferred: nil) == nil, "none installed")
    }
}
