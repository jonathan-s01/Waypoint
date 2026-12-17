# Waypoint's interaction model

How Waypoint is meant to be used, and how much of it exists. Checked against the code on 13 Nov 2026; the hub rows were added on 4 Dec 2026. The original
plan (v0.3, then v0.6 of 9 to 10 Nov 2026) is kept as [WAYPOINT-PROJECT-PLAN.md](WAYPOINT-PROJECT-PLAN.md) (v0.3); this file replaces it
as the record of what is built. Where the two disagree, the code and this file win.

Related: [AREAS.md](AREAS.md) (areas and the second reader in detail), [the guides](../Guides/index.md) (what a user
reads), [WAYPOINT.md](../WAYPOINT.md) (how the fork is run).

## The idea

A screen is two-dimensional; speech is one line. Waypoint presents each app as a few named regions, remembers where you
were in each, and gives the same few keys in every app.

1. **Where**: jump straight to a region, landing where you were.
2. **Here**: the kind of region decides what the plain keys do (a list: Up and Down; a document: arrows read it; a text
   field: keys go to the app). No mode is chosen by hand, and a mode changes only when you move to another region, never
   because of a focus event you did not cause.
3. **Do**: one key lists everything that can be done to the item you are on.
4. **Anywhere**: one list finds an app, a menu command, an action or a Waypoint command and runs it.

Principles that still stand: never lose the user's place; instant responses (anything slow must never block speech);
the same keys in every app; every key can be remapped and every feature turned off; local and private by default;
predictable behaviour from saved rules rather than AI guesses.

## Status

| Part | State | Where |
| --- | --- | --- |
| Waypoint off and on without VoiceOver, kept across restarts | Built | `Core/Support/WaypointPause.swift` |
| Focus memory (app and region, kept a week, survives restarts) | Built | `FocusMemory*.swift` |
| Areas: jump to any window area without a recipe, and the Tools list | Built | `AreaMap`, `AreaMenu`, `AreaPanel` |
| Second reader (review layer): read around a text field without leaving it; its own arrow Quick Nav, on or off with Left and Right together, with its own rotor kind | Built | `ReviewLayer*.swift`, `ReadWhileTyping.swift` |
| Skim: a list by key words, fast | Built (one item per key press; no auto-advance) | `SkimMode`, `SkimText` |
| Important words first, outside skim | Not built (only inside skim) | |
| What changed in a region since you left it | Built | `WhatChanged.swift` |
| Describe this app | Built | `DescribeApp.swift` |
| Item actions menu: an item with only a menu leaves the native menu open and moved in with the menu keys; a page's own menu, or an item with its own actions, is read into a list | Built; not yet tried by ear. VO-F in an open native menu searches its items and submenus (built; not yet tried by ear; whether Finder fills closed submenus in the tree is unknown) | `ItemActions.swift`, `OpenMenuSearch.swift`. On the desktop the selected icon is the item, not the Desktop group (whose AXShowMenu is the desktop's own menu); built 15 Dec 2026, not yet tried by ear |
| Open native menus: "item x of y" leaves out the hidden Option-key alternates (they were counted, so numbers ran ahead); the alternates are a group after the last item (Down at the end enters it, Up leaves it, Return or Space chooses: AXPress first, then a click on the twin with Option held), and VO-F search lists them as "alternate of X" | Built 10 Dec 2026; not yet tried by ear; whether AXPress runs a hidden alternate is unverified. Closed menus (the menu bar list) cannot tell alternates apart, so they stay in place | `MenuAlternates.swift`, `MenuNavigation.swift`, `TurnOverObject.positionInfo` |
| First-letter jump in any list; the typed letters start over after any key that is not a letter, digit or space (so opening a folder and typing again starts fresh) | Built; not yet tried by ear | `LetterJump.swift` |
| Type and read (VO-Command-Shift-Return): the review layer the other way round, in any text field. Typing, Return and Escape go to the field; bare arrows, Home, End and the page keys read; Right Option with an arrow reads by word; Right Command with an arrow moves the caret; Shift, Left Option and Left Command arrows act in the field as usual; Left Option with a letter is the document's quick key. Remembered per field; a recipe's `typeThrough` is the app default | Built; not yet tried by ear | `TypeThrough.swift`, `TypeThroughLogic.swift` |
| Arrow Quick Nav reads a paragraph or element at a time on a page (Left and Right, and Up and Down with no rotor kind); the review layer's Quick Nav does the same. A paragraph with links in it is several stops (text, each link, text), a block of links one stop a link (`ElementsStep.swift`; setting `virtualBuffers.elementsStopInParagraph`, 15 Dec 2026) | Built; not yet tried by ear | `VoiceOverParity.swift`, `ReviewLayer.swift` |
| Arrow Quick Nav moves 40 ms after the key goes down if no second arrow has joined, not on release (11 Dec 2026; the release made each move late by the key's hold time, 40 to 155 ms). A chord needs its second arrow inside those 40 ms (`KeyboardHandler.arrowWait`) | Built 11 Dec 2026; not yet tried by ear | `KeyboardHandler.swift` |
| Arrow keys as three states (Elements, Text, App), remembered per page, part and app; see "Arrow keys: three states" below. Replaces the earlier VO-Q-then-arrows two-step | Built 10 Dec 2026; Copilot tried by ear, the rest not yet | `QuickNavPlaces.swift`, `VoiceOverParity.swift`, `FocusModePolicy.swift` |
| Terminal and iTerm2: Waypoint is quiet in the shell to begin with (for TDSR), menus and review keys still speak; VO-S in a terminal turns the shell's speech on or off for that app | Built; not yet tried by ear | `Apps/Terminal/TerminalAppModule.swift` |
| Letter jump on or off for the exact page, part of a window or app, remembered (VO-Shift-L; describe image moved to VO-Shift-I). A recipe default is not built | Built; not yet tried by ear | `LetterJumpPlaces.swift` |
| The hub (VO-H): one letter for each of your own places, from any app; O is Outlook's calendar, with its own keys on the grid | Built; not yet tried by ear | `Core/Objects/Hub.swift`, `Apps/Outlook/` |
| Hub bookmarks, and any window as a list (VO-H W): the window's controls found on the fly, editable ones typed into, date and time typed as day, month, year; the hub reuses an open window before opening a new one | Built; not yet tried by ear | `Core/Objects/Hub.swift`, `Views/` |
| Keys for this app (VO-H K): the front app's keys listed, run, given another key, taken away, or added (a menu item, or a keystroke sent); kept in `app-keys.json`, applied when the app's module starts | Built; not yet tried by ear | `Core/Objects/AppKeys.swift` |
| Recipe editor (VO-H R): the front app's window listed with the likeliest places first (landmarks, outlines, lists, text areas), parts first in order. Return marks or unmarks a part, Shift-Up and Shift-Down reorder, R renames, D says how it would be found; Escape saves it as your own plugin for the app (a panes recipe only; replaces the built-in recipe, alternates kept). Question mark in any list that has key help (this one, the hub) lists its keys | Built 17 Dec 2026; not yet tried by ear | `Core/Objects/RecipeEditor.swift`, `Core/Settings/TurnOverMenu.swift` (`setKeyHelp`) |
| Menu bar and status menus lists (VO-M, VO-M-M): the menus sit side by side; Left and Right move between them (wrapping), Down or Enter opens one, Left goes back up from inside | Built; not yet tried by ear | `System/MenuBarList.swift`, `System/StatusMenus.swift`, `Core/Settings/TurnOverMenu.swift` |
| Notification Centre as a list (VO-O): a flat list of notifications, stacks included. Enter or Right opens a notification's own menu: Open, Reply (typed, then sent), its actions and buttons, and Options as a submenu (mute, dismiss, settings). Escape closes the panel and returns focus. The panel is opened with the Mac's own fn+N, not a press on the clock: a pressed panel lost its Accessibility window in 300 ms | Built; not yet tried by ear | `System/NotificationCentrePanel.swift`, `System/NotificationActions.swift` |
| Control Centre as a list (VO-Shift-O): toggles, sliders (Up/Down adjust) and buttons; Right goes into a tile's details (Wi-Fi networks), Left comes back, Escape closes. Opened with fn+C | Built; not yet tried by ear | `System/ControlCentrePanel.swift` |
| Places: bookmarks and recent places | Built | `Places*.swift` |
| Anywhere: apps, menus, item actions, window parts, Waypoint commands | Built, no language model | `System/Anywhere*.swift`, `System/MenuBarList.swift` |
| Launcher: Right Command + key opens apps, runs commands | Built | `Launcher*.swift` |
| Mouse and pointer reading | Built; off by default | `MouseTracking`, `PointerReader`, `PointerPlace` |
| Put back lost text: a private, memory-only copy of the long text in each text field (never saved, never logged, never from a password), and a key that puts it back when an app wipes the field | Built; Copilot not yet trialled by ear | `Core/Text/TextRescue.swift` |
| Teams and GitHub Copilot recipes (panes, messages read as documents) | Built; the generic areas are not yet trialled in Teams | `Resources/recipes/` |
| Landing in a part or area that cannot take the keyboard: the keyboard goes onto the current item (the app you are in), else your remembered place, else the first control or row, so the app's own arrows and Return work; a list the app will not focus (Finder's sidebar) is still held | Built; Teams not yet trialled by ear | `Core/Objects/PartLanding.swift`, `Views/PanesView.swift` |
| Click as the last resort: when an item has nothing to press and will not take the focus (Return in a list, Return on an item, a held list, the tools list), Waypoint clicks its centre, the pointer put back, and says "clicked" instead of the press tone. On for every app; a recipe turns it off with `"clickFallback": false` | Built; Copilot's chats trialled by ear pending | `Core/Objects/ClickFallback.swift`, `Core/Plugins/Recipes.swift` |
| The region type picks the plain keys, for any app | Partly: only where a recipe marks a part as a document | |
| Command bar with a local language model (plan 4.11): VO-H C, the Anywhere list plus an Ask the model row; Apple FoundationModels, else Ollama; risky steps need a second Return | Built, not tried by ear, local model only. Not built: task controls, plain-language shortcuts, customize (plan 4.12) | `System/CommandBar*.swift` |
| Customize any app in place: rename, hide, pin, make a region (plan 4.17) | Not built | |
| Read the latest message or response in the app, from anywhere (plan: SR+L) | Not built | |
| A sound for each mode | Built (see Sounds) | `Tones.swift`, `TurnOverMenu.swift` |
| Spatial audio, magnification sync, task views | Not built | |

## The keys as built

"VO" is the TurnOver key (Caps Lock or whichever you chose). All are remappable; category Waypoint in the key list.

| Keys | What it does |
| --- | --- |
| Right Option + Right Shift + / | Waypoint off or on. Off is silent, VoiceOver is not started, and it stays off after a restart; Command Control Period still quits and hands to VoiceOver |
| Right Option + / | VoiceOver on or off. With Waypoint on, Waypoint steps back for VoiceOver and returns when it goes off; with Waypoint off, only VoiceOver changes |
| Right Option + Right Command + Right Shift + / | Quit and open Waypoint again, on |
| Right Option 1 to 9 | Jump to a pane or band of the window, in layout order; the side panel is last |
| Right Option 0 | The Global area: the app's bars and every toolbar button, as a list |
| VO-Option-O, M, A, F | Tools of this area; main content; first list (navigation); the window's search field |
| Left Option + Right Shift, then a key | Second reader: read around the field. Double tap Left Option + Left Control together, or press VO-Option-R, to toggle it without holding keys. VO-Option-S, Q, I, Y then say, quote, insert or copy |
| VO-Option-N | Skim on or off in a list; Return reads the item in full |
| VO-Option-B, G, P | Bookmark here; open bookmarks; recent places |
| VO-Command-Space | The item's actions |
| VO-Command-A | Anywhere |
| Control-Command-W | What changed here; twice, in the whole app |
| Control-Command-0 | Describe this app; twice, as a list to move to a part |
| VO-Control-Z | Put back text the field lost (a copy kept in memory only) |
| Right Command + letter | Launcher; with Right Option too, the second layer |
| Letters in a list | First-letter jump |

### Replaced: the plan's key scheme

The plan proposed the TurnOver key plus a number for regions, with Return for the command bar, K for skim, W for what
changed, B for bookmarks, E for customize, L for the latest message and J to jump to a region by name. The code went
another way: Right Option for areas, VO-Option letters for the reading tools, VO-Command for actions and Anywhere,
Control-Command for what changed and describe, Right Command for the launcher. The table above is the scheme in use,
and the plan's keys are not used. The features the plan gave keys to that are still not built (customize, latest
message) have no key yet.

## Arrow keys: three states

Seen from the arrow keys there are three states, not four (10 Dec 2026, the owner):

| State | Arrows do | Reached by |
| --- | --- | --- |
| **Elements** | Left and Right move item by item (Up and Down by the rotor kind, or by item with none); Enter activates the item | Left and Right together (sound only, nothing spoken) |
| **Text** | In a page in browse mode, read the page as if it were a text area | Elements off, with browse mode |
| **App** | The app gets them | Elements off, with focus mode |

Elements is the same in browse and focus mode. Left and Right together turn it off and speak the mode it leaves you in ("Browse mode" or "Focus mode"); turning it on only plays the sound. VO-Space (in a document) switches browse and
focus mode, as in NVDA, and always puts Elements off; VO-Q does the same. VO-Space only activates outside a document,
where there is no mode; Enter activates in Elements (`vo_quickNav_enter`, only after Elements moved the cursor to an
item the focus did not follow).
In every keyboard style, Enter also presses a focused button, link or pop-up button that has a press action (`pressFocusedWithEnter`), unless
the window has a different default button and no key has moved the focus. VO-Space on a native group that takes the focus but has no
press action clicks it, as VoiceOver does.

Defaults and memory:

- Elements is off by default everywhere and is remembered per place (page, part, app); a hand choice beats a default.
- A part of an app's recipe is a place of its own. A part is focus mode unless the recipe reads it as a document
  (`"read": "document"`), which is browse mode. For GitHub Copilot: Quick links, Projects, Sessions and the message
  box are focus mode, the conversation is browse mode.
- A page's own menu (Copilot's right-click menu) turns Elements on while the focus is in it and puts it back 0.4 s after
  the focus leaves. Native menus have their own handling.
- A mouse click is looked at: a click into a text field is focus mode (and Elements off); a click into another part of
  the window takes that part's mode; a right click re-checks for a page's menu.
- Elements on a text field in a page waits 0.7 s before focus mode takes the field, so a form can be skimmed; any
  further Elements move cancels the wait. Where focus mode does take a field, Elements goes off, quietly and not remembered.
- Mode changes by themselves are announced; there is no key that reports the state.

The browse and focus mode tones (the "ding" heard as focus moves) are NVDA's: they play whenever the mode switches by
itself, for instance on arriving in a field. In focus mode, Escape goes back to browse mode, as in NVDA.

Known limits: typing during the 0.7 s wait goes to letter jump, not the field; Tab arrivals are not delayed; native
text fields have no skim wait; the Copilot conversation being a web document is assumed.

## Sounds

Every mode says when you enter and leave it with a short sound, so the pitch pattern tells you where you are. The
launcher has none on purpose: you know when you are in it. The setting for navigation sounds turns off the focus, browse
and list sounds; the review, skim and off/on tones have no setting yet.

| Mode | Entering | Leaving | Made by |
| --- | --- | --- | --- |
| Focus mode | Two notes rising | Browse mode's: two notes falling | Sound files `focus_mode`, `browse_mode` |
| Review layer | Two notes rising, high | The same falling | Plain tones, `ReviewLayer` |
| Skim | Two notes rising, lower | The same falling; a tick between items | Plain tones, `SkimMode` |
| Waypoint off and on | Rising for on | Falling for off | Plain tones, `WaypointPause` |
| Any menu or list: the Waypoint menu, Anywhere, an item's actions, bookmarks, recent places, an area's tools, the application chooser | Three notes rising (D, F sharp, A) | The same falling | Plain tones, `Tones.listOpened` and `listClosed`, called from `TurnOverMenu` |

Quick Nav has no sound of its own: it is the single letters inside browse mode, and it is on whenever browse mode is on
unless turned off for the page. Its on and off sounds are for that switch (`quicknav_on`, `quicknav_off`).

The sound plays together with the spoken word, as decided on 16 Nov 2026.

To hear any of them, open the Waypoint menu and choose Sounds. Each sound is in a group (Modes, Menus and lists,
Waypoint, Reading, Moving and pressing, Braille); Return plays it, and the hint says when it happens. It plays through
the same code as in use, so with VoiceOver's sound set chosen it is VoiceOver's own file for the events VoiceOver marks.

## Open questions

- Held modifier or toggle for the second reader: both exist (chord, and VO-Option-R).
- Skim: auto-advance (the plan) or one item per key (built). Which, and at what rate?
- How personal changes layer over shared profiles, when customize mode exists.
- Whether spatial audio is worth an experiment.
- The project's name, and whether it gets its own bundle identifier (today it keeps TurnOver Developer's, so granted
  permissions carry over).
- Still to do by ear: the generic areas in Teams, then slimming the Teams and GitHub Copilot recipes (AREAS.md).
