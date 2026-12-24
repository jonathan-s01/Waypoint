// SPDX-License-Identifier: GPL-3.0-or-later
// Waypoint's recipe editor: which elements come first, moving a part, and the view it saves. All pure; the list
// itself needs a running app and is tried by ear (Sources/Core/Objects/RecipeEditor.swift).
import Foundation
import TurnOverCore

func recipeEditorTests() {
    typealias L = RecipeEditorLogic
    test("recipe editor: landmarks and lists rank above buttons and text") {
        let landmark = L.score(.init(role: "AXGroup", subrole: "AXLandmarkNavigation", name: "Sidebar"))
        let outline = L.score(.init(role: "AXOutline"))
        let button = L.score(.init(role: "AXButton", name: "Save"))
        let text = L.score(.init(role: "AXStaticText"))
        check(landmark > outline, "a landmark is first")
        check(outline > button, "a list or outline beats a button")
        check(button > text, "a button beats a line of text")
    }
    test("recipe editor: a name, a steady identifier and size lift an element") {
        let bare = L.score(.init(role: "AXGroup"))
        check(L.score(.init(role: "AXGroup", name: "Notes")) > bare, "named")
        check(L.score(.init(role: "AXGroup", identifier: "sidebar")) > bare, "set by the app")
        check(L.score(.init(role: "AXGroup", identifier: "_NS:12")) == bare, "made up by AppKit")
        check(L.score(.init(role: "AXGroup", areaFraction: 0.5)) > bare, "large")
        for f in [Double.infinity, 1e300, 4, 1] { expect(L.score(.init(role: "AXGroup", areaFraction: f)), L.score(.init(role: "AXGroup", areaFraction: 0.5)), "\(f)") }
        for f in [Double.nan, -1, -Double.infinity] { expect(L.score(.init(role: "AXGroup", areaFraction: f)), bare, "\(f)") }
    }
    test("recipe editor: tiny unnamed controls are left out, a big group is not") {
        check(L.isNoise(.init(role: "AXButton", areaFraction: 0.001)), "a tiny unnamed button")
        check(!L.isNoise(.init(role: "AXButton", name: "Save", areaFraction: 0.001)), "a named button")
        check(!L.isNoise(.init(role: "AXGroup", areaFraction: 0.3)), "a big group")
    }
    test("recipe editor: ranking keeps layout order between equal scores") {
        expect(L.ranked([10, 50, 10, 50, 30]), [1, 3, 4, 0, 2])
        expect(L.ranked([]), [])
    }
    test("recipe editor: a part moves one place and stops at the ends") {
        var parts = ["a", "b", "c"]
        expect(L.move(&parts, from: 1, by: -1), 0)
        expect(parts, ["b", "a", "c"])
        expect(L.move(&parts, from: 0, by: -1), nil)
        expect(L.move(&parts, from: 2, by: 1), nil)
        expect(parts, ["b", "a", "c"])
        expect(L.move(&parts, from: 1, by: 1), 2)
        expect(parts, ["b", "c", "a"])
    }
    test("recipe editor: a part is named by the element, else by what it is") {
        expect(L.partName(name: "  Folders ", role: "outline"), "Folders")
        expect(L.partName(name: "", role: "outline"), "outline")
    }
    test("recipe editor: the saved view is a panes recipe that loads, with its alternates kept") {
        var m = ElementMatch(); m.role = "AXOutline"; m.identifier = "folders"
        let part = RecipeView.Panes.Part(name: "Folders", match: m)
        let alt = try! JSONDecoder().decode(RecipeView.Panes.Alternate.self, from: Data(#"{"name":"Small window","when":{"role":"AXGroup"},"parts":[{"name":"Folders","match":{"role":"AXOutline"}}]}"#.utf8))
        let view = L.view(parts: [part], alternates: [alt])
        check((try? view.validate()) != nil, "it validates")
        let data = try! JSONEncoder().encode(Recipe(bundle: "com.example.App", name: "Example", view: view))
        let back = try! Recipes.parse(data: data)
        expect(back.view.panes?.parts.map(\.name), ["Folders"])
        expect(back.view.panes?.alternates?.count, 1)
        expect(back.view.panes?.parts.first?.match.identifier, "folders")
    }
    test("recipe editor: a match is said in words") {
        var m = ElementMatch(); m.role = "AXList"; m.title = "Inbox"; m.nth = 2
        expect(L.words(m), "role AXList, title Inbox, number 2")
        expect(L.words(ElementMatch()), "no conditions")
    }
    test("key help: the question mark is Shift with the slash key") {
        check(TurnOverMenu.isKeyHelp(KeyboardGesture(identifier: "kb:shift+/")!), "shift slash")
        check(!TurnOverMenu.isKeyHelp(KeyboardGesture(identifier: "kb:/")!), "slash alone")
        check(!TurnOverMenu.isKeyHelp(KeyboardGesture(identifier: "kb:a")!), "a letter")
    }
    test("recipe editor: a plugin that is only a recipe is not announced as an app comes forward") {
        func plugin(_ profile: String) -> LoadedPlugin {
            LoadedPlugin(folder: URL(fileURLWithPath: "/tmp/p"), manifest: PluginManifest(id: "t", name: "T", version: "1", apps: ["com.example.a"]),
                         profile: try! JSONDecoder().decode(Profile.self, from: Data(profile.utf8)), error: nil, modified: Date())
        }
        let view = #""view":{"kind":"panes","panes":{"parts":[]}}"#
        check(plugin("{\(view)}").isRecipeOnly, "a recipe alone")
        check(!plugin(#"{"keys":[{"key":"turnover+a","description":"x","action":"say","say":"hi"}],"#+view+"}").isRecipeOnly, "a recipe with a key")
        check(!plugin(#"{"silence":[{"role":"button"}]}"#).isRecipeOnly, "no recipe")
    }
}
