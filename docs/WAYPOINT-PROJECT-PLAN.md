# Efficient Non-Visual and Low-Vision Computer Interaction: Project Plan (v0.3)

> **Historical.** This is the original project plan, version 0.3 of 3 November 2026, kept so the ideas in it are not
> lost. It was written before Waypoint existed as code. What is built, and the keys actually in use, is in
> [WAYPOINT-INTERACTION-MODEL.md](WAYPOINT-INTERACTION-MODEL.md), and where the two disagree that file wins. The
> "TurnOver today" notes below describe TurnOver as it was on 3 November 2026. Ideas not yet built (the reading rail,
> reading lens, snapping pointer, trackpad as a map, watch regions, task views across apps, spatial audio, tables as
> data, profile learning, summaries on request) are collected in sections 13 and 14.

Working name: Waypoint (placeholder, change freely). Version 0.3 draft, 3 November 2026. Owner: Jonathan Sieswerda. Status: thought experiment. Intended audience: the public.

Changes in 0.2: findings from reading the TurnOver source code are added throughout. Each interaction feature now has a short TurnOver today note saying what already exists. New sections cover a draft key layout (4.15), what TurnOver provides (7.1). The TurnOver review was a code and documentation reading only; TurnOver was not built or run.

Changes in 0.3: new sections on skim mode (4.16) and customizing any app (4.17), three new keys in the draft key layout, and a new section 14 with more interaction ideas: what changed, spatial audio, mouse and pointer improvements, task views across apps, and apps that describe themselves. The roadmap, open questions and spec outline are updated.

## 1. Vision

Build an interface layer for macOS (later Windows and possibly phones) that lets blind and low-vision people use a computer at full speed. Instead of reading a visual layout out loud piece by piece, it gives the user a clear model of each app: its named parts, where they were in each part, what they can do there, and a fast way to just ask for something to be done.

The long-term goal is a computer or phone whose interface does not limit what a person can do or how fast they can do it, regardless of vision. The short-term goal is a working macOS prototype that proves the hardest and most valuable ideas in one or two apps.

## 2. Problems being solved

- Finding your place is slow. Screen readers move through apps element by element, so getting to the right area takes many keystrokes.

- Your place gets lost. Switching windows, apps or panes often drops focus at the top or somewhere random, and you have to find your spot again.

- Reading and typing fight each other. In chat apps and AI assistants you have to leave the text field to read messages, then navigate back.

- Useful commands are buried. Moving between messages, panes or results is often hidden behind layered or inconsistent shortcuts, or not available at all.

- Every app is different. Each app has its own layout and shortcuts, so skills do not transfer.

- Layout is a mystery. There is often no quick way to learn what is in a window and how to get there.

- Toolbars are a trip. Doing a simple action means navigating to a toolbar, finding a button, then navigating back.

- Mouse and hover reading are second-class. Many low-vision users read by pointing, but jumps, focus and magnification do not stay in sync with the pointer.

- AI assistants describe rather than do. Current assistants, including cloud ones, are often weak at reliably acting in apps, and they are not local or private.

- Complex creative apps (audio and video editing) are very slow or impossible without vision.

## 3. Design principles

1.  Model, not mirror. Present the app as named regions and items with meaning, not as a spoken copy of the screen.

2.  Never lose the user's place. Every region remembers exactly where the user was.

3.  Instant. Jumps and speech respond with no noticeable delay. Anything slow (like the AI layer) must never block basic navigation.

4.  Consistent everywhere. The same keys mean the same kind of thing in every app.

5.  Discoverable. The user can always ask what is here, where they can go and what they can do.

6.  Multiple ways in. Keyboard, mouse or hover, typed commands and voice are all first-class and stay in sync.

7.  Predictable over clever. AI suggests and helps build things, but day-to-day behaviour comes from saved, fixed rules the user can inspect and change.

8.  Local and private by default. No screen content leaves the computer unless the user chooses.

9.  User in control. Every binding, rule and profile can be edited, shared or turned off.

10. Open and extensible. App profiles, actions and plugins are shareable by the community.

## 4. Interaction model

This section describes how the system feels to use. Specific keys are proposals and should be tested.

### 4.1 Regions

Each app window is divided into regions: named areas with a clear purpose. In Teams, examples are the app bar, the chat or channel list, the message history, the compose field, and the top toolbar. In VS Code with GitHub Copilot, examples are the file explorer or side bar, the editor, the Copilot chat history, the chat input, the terminal and the status bar.

Regions come from three sources, in priority order: an app profile written for that app; automatic detection from the accessibility tree (landmarks, roles, groups, scroll areas, text fields); and optionally a local vision model for apps that expose little information.

**TurnOver today:** its panes feature already models a window as named parts, defined in a per-app recipe file (JSON) that matches each part by role, identifier or description. Finding a part is a time-limited search of the window that stops at rows and leaf controls, and the result is cached for ten seconds. Recipes exist for apps such as Notes, Music and Discord; none exist yet for Teams or VS Code. There is no automatic region detection; every app needs a recipe.

New in this plan: automatic detection for apps with no recipe, and an app explorer that drafts a recipe for the user to check. TurnOver's own plans describe an explorer like this, but it is not built.

### 4.2 Instant region jumping

- A modifier plus a number (1 to 9) jumps directly to a region. Region numbers are stable per app so they become muscle memory, and apps of the same type share numbering where possible (for example, in every chat app 1 is the conversation list, 2 is history, 3 is compose).

- Keys to cycle to the next and previous region.

- Jump by name: press a key, type a few letters of a region name, press Return.

- Key choice: Command plus number conflicts with many apps, including Teams. Better options are the screen reader modifier plus a number, or a dedicated hyper key (for example Caps Lock remapped with Karabiner-Elements). This needs testing.

- Jumping speaks only the region name and the current item, then stops. Detail is on request.

- A region that is not on screen (a hidden side bar) says so with an edge sound, instead of failing silently.

**TurnOver today:** in a panes app, Tab and Shift Tab cycle parts and Command Control 1 to 9 jump straight to one. Jumping moves keyboard focus when the part can take it; otherwise TurnOver holds the list with its own cursor, row by row. The part's name is spoken first. Jumping does not yet return to where you were inside the part (see 4.4).

Conflict to resolve: in the chat view, Command Control 1 to 9 read the latest messages instead of jumping to parts. One key family should mean one thing everywhere, so this plan proposes region jumps on the number keys in every app and moves read-latest-message to another layer (see 4.15).

### 4.3 Describe this app

One key gives a short spoken overview: app name, window, then a list of regions with their numbers and a one-line status, for example "2, Messages, 3 unread". A second press, or a follow-up key, gives more detail or opens the overview as a navigable list you can arrow through and press Return to jump. A related command, "what can I do here", lists available actions and their shortcuts in the current region.

**TurnOver today:** a where-am-I command says the current part and its position, for example part 2 of 4. There is no whole-app overview. TurnOver also says when a window has nothing to read and offers its screen recognition key.

### 4.4 Focus memory

Every region in every window remembers the user's exact position: the item, and where possible the character offset inside it. Returning to a region, switching windows, or coming back to the app restores that position. This is the single most important feature.

Because modern apps rebuild their lists as you scroll, positions are stored as fingerprints (item text, author, timestamp, role, and neighbours) rather than direct element references, and restored by finding the best match. If no confident match exists, the system says so and falls back to the landing rule.

What a remembered place holds:

- The app, window (by title pattern) and region.

- The item key: a record identifier if the app exposes one, otherwise a stable name, otherwise the position in the list.

- The item's label at the time, and its neighbours' labels, used only to confirm a match.

- The character offset inside the item, if reading by line, word or character.

- A scroll hint (where the item was in the scroll range), so an off-screen item can be scrolled back before it is searched for.

- The pointer anchor and zoom position (see 4.10).

Restoring a place: scroll using the hint, search for the key, confirm with the label, then move the review cursor there. If anything is uncertain, say where the system landed instead, for example: could not find your message, now at the newest message.

**TurnOver today:** its flat view plan (27 October 2026) solves most of the hard parts. It never keeps live screen elements, because apps reuse rows as they scroll. Items are keyed by record identifier, then stable name, then position. Reads happen in waves off the main thread with deadlines, and places are kept across rebuilds. It also found that an app's accessibility answers can be blank while the app is busy, so a blank must never overwrite a known name. The first version exists behind a developer switch. Per-region memory across app and window switches would build on this engine.

### 4.5 Smart landing rules

When entering a region for the first time, or when memory is stale, the system lands somewhere sensible based on rules per region type:

- Chat history: first unread message, or the most recent message if nothing is unread.

- AI assistant chat: the top of the most recent response, so it can be read from the start.

- Lists: the selected item, or the first item.

- Editors: the cursor position.

- Settings forms: the first changed or invalid field, otherwise the first field.

Users can choose per region whether memory or the landing rule wins. A sensible default: memory wins if the user left the region less than a set time ago (for example 30 minutes) and nothing new arrived; otherwise the landing rule wins. New unread messages in a chat should usually win over memory, with a key to go back to the remembered place.

**TurnOver today:** the chat view lands on the newest message, and on the selected conversation in the list. Other landing rules are per app.

### 4.6 Item navigation

Inside a region, content is treated as items: messages, files, search results, list rows, cells. First-layer keys move between items without extra modifiers or barriers. Within an item, users can read by line, word and character, and jump to its parts (author, time, text, attachments, reactions, buttons). Item-level actions (reply, copy, react, open) are available from the action menu.

Proposed item keys inside a region: Up and Down for the previous and next item, Home and End for the first and last, Page Up and Page Down by ten, Left and Right to step through an item's parts. Reading by line, word and character uses the screen reader's usual review keys. When the end of a loaded list is reached, the system asks the app to load more and says loading if it takes more than a moment.

**TurnOver today:** held lists already use Up, Down, Home and End, with Return to open, the item's own actions in the shortcut menu, and loading more at both ends of a chat history. Items with repeated names are spoken with their position, for example Episode, 4 of 9.

### 4.7 Read while typing (dual cursor)

There are two cursors: the typing cursor (system keyboard focus, which stays in a text field) and the review cursor (where the screen reader is reading). In the compose field, a held modifier or a toggle lets arrow keys move the review cursor through the message history, reading by message, line, word or letter, and copying text, while typed characters still go into the compose field. Releasing the modifier returns arrows to the text field. A key speaks where each cursor currently is. A key can quote or insert the reviewed text into the compose field.

Two styles to test: a held modifier (arrows review only while it is held, so typing is never disturbed), and a toggle (arrows review until toggled back, which is easier for long reading). A distinct sound for each mode avoids confusion about where arrow keys will go.

**TurnOver today:** the chat view keeps keyboard focus in the message box while TurnOver moves through the history with its own cursor, so typing is never disturbed. You switch by moving between parts, though, not by holding a modifier while staying in the box. Reading by word and character inside a message, quoting into the box, and the same pattern in VS Code and AI chat apps are new work. TurnOver has modules for the Claude app and a transcript reader that could be a starting point for AI chat.

### 4.8 Action menu

One key opens a menu of actions for the current context: toolbar buttons, item actions, menu bar commands and saved custom actions, all in one list. It supports type-to-filter and first-letter navigation, shows each action's shortcut, and returns focus to exactly where the user was after the action runs. This replaces trips to the toolbar.

Order in the menu: actions on the current item first, then the current region's toolbar, then app menu commands, then the user's saved actions. Disabled actions are listed but marked unavailable, so the user learns they exist.

**TurnOver today:** there is a menu-anywhere feature, items' own actions in the shortcut menu, and a plugin layer (Command Control Comma, then P) listing a plugin's commands. There is no single combined menu of toolbar, item and menu bar actions.

### 4.9 First-letter navigation and quick search

In every list-like region, typing letters jumps to matching items. A quick search key finds text anywhere in the region or window and jumps to it, with next and previous match keys. These are always available, not depending on app support.

**TurnOver today:** Find works in web pages and messages read in browse mode and in text being edited. First-letter navigation depends on the list. In browse mode, letters are always commands (headings, links and so on), so first-letter jumping in held lists needs to be designed to avoid clashing with that.

### 4.10 Mouse, hover and magnification

- Speak under pointer, with adjustable delay, works in every region and uses the same item model, so hovering over a message reads the whole message cleanly.

- Pointer and focus stay in sync on request: jumping to a region can move the pointer and the magnified view there, and clicking or hovering can set the review cursor.

- Each region remembers a pointer anchor, so returning brings the pointer and zoom back to the same spot.

- A key to bring the pointer to the current focus, and another to set focus to what is under the pointer.

- Hovering reads at the item level, not the element level: hovering anywhere on a message reads the message once, not each word or nested group.

- A small pause and a quiet tick when the pointer crosses into a new region, and the region name if the user wants it.

- Clicking an item sets the review cursor and the region's memory, so mouse and keyboard users share one idea of where they are.

- Works with macOS Zoom and with third-party magnifiers, and never fights the magnifier for control of the view.

**TurnOver today:** there is no speak-under-pointer; NVDA-style mouse tracking is on its later list. Screen recognition can move the mouse to a word and click it. This whole section is new work, and for low-vision users who read by pointing it may be as important as focus memory.

### 4.11 Command layer (local AI)

A command bar opens with one key. The user types (or later speaks) what they want, for example "open my chat with Cory", "reply to the last message saying sounds good", "turn on dark mode in VS Code", or "make Control-R go to the reply field in Teams". A local language model turns the request into one or more actions from a fixed, known list of tools, shows or speaks what it will do, and runs it. Risky actions (sending, deleting, purchases, system settings) require confirmation.

How it should feel: the command bar opens instantly with the cursor in it. As the user types, it can suggest matching known actions without the model (a fast fuzzy search), and the model is only used when nothing matches. The plan is spoken in one short sentence, for example: open chat with Cory Payne, then focus the message box. Return runs it, Escape cancels. After running, focus goes to wherever the action leads, or back to where the user was.

**TurnOver today:** no command layer. TurnOver uses the Mac's on-device model to describe images, and can hand a brief to Claude Code or Codex to write an app's plugin, so AI is already part of how app support gets made.

### 4.12 Task controls

When a task involves adjusting something, the command layer shows a small temporary control instead of making the user describe values. Examples: a slider for volume or a fader level, a list for choosing a file, a checkbox set for options. The control is fully accessible, starts focused, and closes when done, returning focus to where the user was.

### 4.13 Custom shortcuts and automations

Users can describe a shortcut in plain language: what key, what action, in which app or context. The system creates it using the right mechanism (its own key handler, an AppleScript or Shortcuts action, a Karabiner-Elements rule, or a terminal command), saves it to the user's profile, and can list, explain, edit or remove it later. Generated automations are stored as readable files so they can be shared and run without the AI.

**TurnOver today:** plugins can add keys that press, focus or read an element, choose a menu item, send keys or speak. They are data only and cannot run scripts, by design. A key mapping manager is on TurnOver's roadmap. Shortcuts, AppleScript, Karabiner and terminal actions would live in a separate companion app with its own safety rules.

### 4.14 Feedback and verbosity

- Short by default: name and value first, details on request.

- Optional sounds (earcons) for region changes, boundaries, unread items and errors, so less needs to be spoken.

- Speech is always interruptible.

- Per-app and per-region verbosity settings.

**TurnOver today:** speech is interruptible on every key, there is a set of sounds (landmarks, edges, lists, headings and more), and a verbosity manager (just added) sets what is said about an item, in which order, everywhere or per app.

### 4.15 Draft key layout

A first proposal to test, not a decision. SR means the screen reader key (Caps Lock, or Control Option). The aim is that the most used actions are one chord, and the same in every app.

| **Keys** | **Action** |
|----|----|
| SR plus 1 to 9 | Jump to region 1 to 9, landing at the remembered place. |
| SR plus grave (the key left of 1) | Next region; with Shift, previous region. |
| SR plus 0 | Describe this app; press twice for the navigable overview. |
| SR plus slash | What can I do here: actions and keys in this region. |
| SR plus J | Jump to a region by name. |
| SR plus Space | Action menu for the current item and region. |
| SR plus Return | Command bar (local AI and quick actions). |
| SR plus F | Quick search in this region; with Shift, the whole window. |
| Held review modifier plus arrows | Read the history while typing (dual cursor). |
| SR plus B, then a letter | Set a bookmark; SR plus Shift B to go to one. |
| SR plus M | Pointer to focus; with Shift, focus to pointer. |
| SR plus L | Read the latest message or response in this app; press repeatedly for older ones. |
| SR plus K | Skim mode in this region; Return reads the current item in full. |
| SR plus W | What changed in this region since I was last here; press twice for the whole app. |
| SR plus E | Customize the current item or region. |

To check during testing: conflicts with VoiceOver, NVDA and JAWS key styles in TurnOver; conflicts with app shortcuts; whether one hand can reach every chord; and whether users of a magnifier and mouse can use the same layer without the keyboard.

### 4.16 Skim mode

Skim mode is for scanning a long list quickly and stopping on what matters, the way sighted people glance down a page.

- One key turns skim on in the current region. Each item is cut down to its key words, for example the sender and the first few words of a message, a file name and type, or a search result title.

- Items are read at a faster speech rate, with a short sound between items instead of pauses or extra words.

- Skim moves from item to item on its own until the user presses a key. Down skips ahead, Up goes back one item.

- Return reads the current item in full at normal speed and leaves the review cursor there, so focus memory records it. A key goes back to skimming from that point.

- What counts as key words is set per item type in the profile, with sensible defaults for messages, files, emails, search results and code.

- It works with the mouse too: with skim on, moving the pointer down a list reads only the key words of each item it crosses.

Important words first, everywhere. Outside skim mode, every item is spoken with its most important words first, for example "Erin, draft ready, 9:42" rather than "message, Erin Forestal, 9:42 AM, draft ready". Role names such as message or button are dropped when the region already makes them obvious.

**TurnOver today:** the verbosity manager already controls what is said about an item and in which order, everywhere or per app, which is the base for important words first. There is no skim mode.

### 4.17 Customize any app

Users can change how any app works for them, as a built-in feature, without writing code or waiting for the app’s developer. Changes affect how the app is presented; the app itself is not modified.

What can be changed:

- Rename: give an unlabelled or badly labelled button, field or region a clear name.

- Hide: skip clutter and regions never used, so they leave navigation, the overview and the action menu. Hidden things can always be listed and shown again.

- Regions: make any area a region, split or merge regions, reorder and renumber them, and set each region’s landing rule.

- Pin: put favourite actions at the top of the action menu or on a key.

- Speech: choose what is spoken for an item type, in what order, and what skim mode reads.

- Custom views: build a view that combines parts of several regions, for example a Teams view with only unread messages and the compose field.

- Low vision: per-app reading lens settings, focus highlight, and pointer size and colour, drawn as overlays on top of the app.

How it works:

- A customize key on the current item or region opens a short menu: rename, hide, make a region, pin, change what is spoken, and so on.

- The same changes can be asked for in plain words through the command bar, for example: call this button Reply all, or hide the apps bar in Teams. The change is spoken back before it is saved.

- Every change is saved in the app’s profile as a readable file. It can be undone, listed (what have I changed in this app), switched off, or reset.

- Changes are layered: the shipped profile, then a community profile, then the user’s own changes on top. When a shared profile updates, personal changes are kept.

- Personal changes can be shared to the profile library, so one person fixing an app helps everyone.

- If an app update breaks a change (for example the renamed button is gone), the system says so once and offers to fix or remove it.

**TurnOver today:** recipes and plugins can already name parts of an app and add keys, and the verbosity manager works per app, but changes are made by editing files or by asking an AI coding tool to write them. No in-place customize mode was found in the review.

## 5. Example walkthroughs

### 5.1 Teams

1.  User presses the region key for messages. Hears: "Messages, 3 unread. Erin: can you look at the draft?" Focus is on the first unread message.

2.  User presses next item twice to read the remaining unread messages.

3.  User presses the compose region key, types a reply, holds the review modifier and arrows up to recheck a word in Erin's message by character, releases, and keeps typing.

4.  User switches to Outlook, then comes back. Pressing the messages key returns to the exact message they were on.

5.  User opens the action menu on a message, types "rea", and adds a reaction without visiting a toolbar.

### 5.2 VS Code with GitHub Copilot

1.  User asks Copilot a question in the chat input. When the response arrives, a sound plays.

2.  User presses the chat history key and lands at the top of the newest response.

3.  User moves between responses and code blocks with first-layer keys, copies a code block from the action menu, jumps to the editor key and lands at their previous cursor position, and pastes.

4.  User returns to the chat input; their half-typed follow-up is still there with the cursor where they left it.

### 5.3 Command layer

1.  User opens the command bar and types "set system volume".

2.  A slider appears and is focused. The user adjusts it with arrow keys and presses Escape.

3.  Focus returns to where they were before.

## 6. Architecture

High-level components. Exact boundaries will be decided in the spec.

| **Component** | **Purpose** | **TurnOver today** |
|----|----|----|
| Accessibility tree reader | Reads and watches the macOS accessibility tree (AX API) for each app, with caching and change notifications for speed. | Yes: a thin wrapper with per-call timeouts and health checks, and an observer per app. |
| Region engine | Applies app profiles, automatic detection and optional vision to produce the list of regions and items. | Partly: panes recipes and the chat and media views; no automatic detection. |
| Focus memory store | Saves and restores fingerprinted positions per app, window and region. | Partly: the flat view's keys and merge; no saved places across switches. |
| Navigation and cursor manager | Handles region jumping, item navigation, review cursor, typing cursor, and pointer sync. | Partly: object navigation, held lists, browse mode; no pointer sync. |
| Input handler | Captures global hotkeys reliably, including while typing, and manages key layers and modes. | Yes: its own event tap with a time-limited decision per key, and three key styles. |
| Speech and sound output | Fast, interruptible speech and earcons, plus braille later. | Yes, including braille displays. |
| Action system | Defines a fixed list of actions (press, set value, type, open, run script, run shortcut, bind key) that everything else uses. | Partly: plugin actions (press, focus, read, menu, keys, say); no scripts. |
| Action menu and quick search UI | Accessible native panels for actions, search, overview and task controls. | Partly: its own menu, find, and the item actions menu. |
| Command layer | Local model plus tool-calling that turns text requests into actions, with confirmation and logging. | No. |
| Profiles and settings | Readable files (for example JSON or YAML) for app profiles, bindings, landing rules and verbosity, easy to share. | Yes: recipes and plugins as JSON with schemas, and a settings file. |

Key rule: everything the AI can do goes through the same action system the keyboard uses. The AI never clicks around the screen on its own, which keeps it predictable, testable and safe.

## 7. Platform foundation

TurnOver's code was reviewed on 3 November 2026 (documentation and source reading; not built or run). It is a full screen reader for macOS 14 and later, written in Swift 6 (about 47,000 lines), modelled on NVDA's design, with VoiceOver, NVDA and JAWS key styles. While it runs, VoiceOver is off. It is very active but maintained by one developer in spare time, and it is licensed GPL-3.0-or-later.

The earlier reasoning holds: owning the reading cursor is what makes focus memory and reading while typing possible, and TurnOver owns its cursor. A helper running next to VoiceOver is no longer a serious option.

### 7.1 What TurnOver already provides for this plan

- Region jumping through panes recipes (4.1, 4.2).

- Reading a chat history while the keyboard stays in the message box, for Messages, WhatsApp and Discord (4.7).

- A first engine for keeping your place in lists that rebuild, behind a developer switch (4.4).

- Data-only plugins and recipes with JSON schemas, written to be made with AI help (4.13).

- Screen recognition and on-device image descriptions for apps with poor accessibility.

- Fast interruptible speech, sounds, braille, and a verbosity manager (4.14).

- A testing setup with recorded windows (fixtures) and an AGENTS.md written for AI coding tools.

### 7.2 What would be new

- Per-region focus memory across app and window switches.

- Speak under pointer, pointer and zoom sync, and pointer anchors.

- Describe this app, and what can I do here.

- Automatic region detection and an app explorer.

- A combined action menu.

- Reading while typing as a general pattern (held modifier), including VS Code and AI chat apps.

- The local AI command layer, task controls and shortcut creation.

- Recipes for Teams and VS Code.

### 7.3 Options

- Option A, fork: full control, but carries the GPL and the cost of keeping up with a fast-moving project.

- Option C, new core: most freedom, most work; much of what TurnOver solved would be rebuilt.

- Option D, contribute and companion (new): build reading features (memory, mouse tracking, overview, recipes) as contributions to TurnOver, and build the command layer as a separate companion app that talks to it. TurnOver's control channel currently only accepts programs signed by TurnOver's own developer, so a companion would need an agreed connection point.

Current leaning: Option D, with an early conversation with TurnOver's maintainer. Not decided; see section 7.3.

### 7.4 Evaluation still to do

1.  Build TurnOver with Xcode 27 and use it for a few days.

2.  Turn on the flat view switch and try it in the App Store, to see how robust the place-keeping is.

3.  Write a panes recipe for Teams and one for VS Code, using Accessibility Inspector, and see how far recipes alone go.

4.  Measure how long a region jump takes in Teams and VS Code.

5.  Check whether the chat view could be pointed at Teams through a recipe.

## 8. Local AI plan

- Hardware: M3 Max with 36 GB unified memory. Models around 7 to 14 billion parameters run fast; quantized models up to about 30 billion fit but are slower.

- Runtimes to try: Ollama (easiest) and MLX (Apple-optimized). Pick whichever gives the fastest reliable tool calls.

- Model choice: prioritize reliable structured tool calling over size. Test a few current small instruction-tuned models against a fixed set of sample requests.

- Context given to the model: the app name, region list, current item and the list of available actions, not the whole screen. This keeps it fast and private.

- Speed target: navigation never waits on the model. Command responses ideally under about 1 to 2 seconds for simple requests.

- Learning: successful requests can be turned into saved shortcuts so repeated tasks no longer need the model.

## 9. Key technical challenges

| **Challenge** | **Approach** |
|----|----|
| Lists that rebuild as you scroll (virtualization) | Fingerprint positions; scroll and search to restore; report clearly when exact restore fails. |
| Apps with poor accessibility | Profiles, heuristics, optional local vision model, and pointer-based fallbacks. |
| Electron and web apps | Use ARIA landmarks and roles exposed through the AX tree; enable enhanced accessibility modes where apps support them. |
| Speed of the accessibility API | Caching, background observers, and only querying what is needed. |
| Global key capture | Event taps with proper permissions; careful handling of secure input fields and app conflicts. |
| Keeping profiles working after app updates | Profiles match on roles and labels rather than exact positions; automatic fallback; community updates; tests. |
| macOS permissions and signing | Accessibility and Input Monitoring permissions, code signing and notarization for distribution. |

## 10. Privacy, security and trust

- All processing local by default; no telemetry without opt-in.

- Confirmation for actions that send, delete, buy or change system settings.

- A readable log of every action the command layer takes, with undo where possible.

- Generated scripts and shortcuts are saved as readable files and shown before first run.


## 11. Phased roadmap

Each phase has an exit test. Timing is rough and assumes part-time work with heavy AI help.

| **Phase** | **Scope** | **Exit test** |
|----|----|----|
| 0\. Setup (1 to 2 weeks) | Dev environment, repository, Accessibility Inspector practice, build TurnOver. | Can build, run and read the logs of TurnOver. |
| 1\. Evaluate (1 to 2 weeks) | The remaining evaluation steps in 7.4. The code review is done. | Written foundation decision (A, C or D), and Teams and VS Code recipes drafted. |
| 2\. Core prototype | One app (VS Code or Teams): recipe, region jumping, describe this app, focus memory. | Returning to any region lands where you left it, reliably, in daily use. |
| 3\. Read while typing | Review cursor separate from typing cursor; landing rules; skim mode and important words first; what changed. | Can read and copy from history without leaving the compose field. |
| 4\. Mouse, action menu and search | Speak under pointer, pointer sync, snapping pointer, reading lens, action menu, first-letter navigation, quick search. | Common toolbar tasks done without visiting the toolbar. |
| 5\. Command layer | Local model, action list, confirmations, task controls, custom shortcut creation. | Can create a working app-specific shortcut by typing a request. |
| 6\. Expand | More app profiles, automatic region detection, customize mode, profile sharing format. | Five or more daily apps usable with consistent keys. |
| 7\. Explore | Audio and video editing model, spatial audio experiment, task views across apps, Windows (NVDA add-on), phone concepts. | Written concept and one small experiment each. |

## 12. Testing and measuring success

- Keystroke and time counts for common tasks (read latest unread message, reply, copy code from AI response) compared with VoiceOver alone.

- Focus restore success rate across app switches.

- Response time for jumps and speech.

- Daily use diary: what was faster, what broke, what was confusing.

- Later: testing with other blind and low-vision users, including people who use only keyboard and people who use mouse and magnification.

## 13. Other ideas worth considering

- Bookmarks: mark any spot in any app and jump back to it by name.

- Recent places: a history of places you have been, like a browser back button across apps.

- Watch regions: get notified when a region changes (a new message, a build finishing) without leaving where you are.

- Summaries on request: the local model summarizes a long thread or response before you read it in full.

- Tables as data: read any grid with row and column headers and jump by column value.

- Profile learning: when the user repeatedly navigates to the same element, offer to make it a region or shortcut.

- Shared profile library: an open repository of app profiles, landing rules and actions.

- Audio and video editing: model timelines as tracks and clips in lists, jump by markers and transients, use sound to convey levels and waveforms. Study REAPER with OSARA as the leading example.

- Connection to your modular control surface idea: physical controls could map to regions and task controls.

## 14. More interaction ideas

Ideas beyond the core interaction model. Some are small additions; others are longer-term experiments.

### 14.1 What changed

A command that tells the user what changed in a region since they were last there, instead of making them re-read it. For example: 3 new messages from Erin, 1 reaction on yours, build finished with 2 warnings. Focus memory already records when the user left each region, so this builds directly on it. Pressing the key again moves to the first change. A whole-app version summarizes changes across all regions.

### 14.2 Spatial audio layout

Each region gets a place in the sound around the user: for example the conversation list to the left, the message history in the centre, the compose field below, and notifications to the right. With head-tracking headphones such as AirPods, the layout stays fixed in the room. The user learns an app’s shape by ear, the way a sighted person learns it at a glance.

- Region jumps and boundary sounds come from the region’s position.

- Two streams: the main reading voice in front, and a quieter voice or tick from the side when something changes in another region.

- Off by default and easy to switch off, since not everyone wants or can use spatial sound (for example people with hearing in one ear).

This is the most original idea here and the riskiest. Try it as a small experiment first.

### 14.3 Mouse and pointer improvements

These build on 4.10 and speed up how many low-vision users already work.

- Snapping pointer: the pointer gently snaps to items such as messages, rows and buttons, so small hand movements step cleanly from one item to the next instead of drifting across empty space or nested elements.

- Reading rail: hold a key, and moving the mouse up or down steps through the items in the current region in order, wherever they are on screen, like a scroll wheel for reading.

- Reading lens: a panel that shows what is under the pointer as large, reflowed text in the user’s preferred font and contrast, so small text is easy to read without zooming the whole screen.

- Trackpad as a map: the trackpad represents the window, so touching the top left goes to whatever is there, and the hand builds a physical memory of each app’s layout. VoiceOver’s Trackpad Commander does a version of this, but it is not tied to named regions.

### 14.4 Task views across apps

Some views gather the same kind of thing from several apps: one unread list across Teams, Outlook and others; one list of everything waiting on the user; one search across apps. People, messages, files and tasks become shared objects with the same keys and actions wherever they came from. The command layer fits naturally here.

### 14.5 Apps that describe themselves (long term)

The furthest step is apps exposing what they can do and what data they hold, rather than only a visual screen. The interface can then be generated for each person, as speech, spatial audio, braille, large text or a simple list, from the same app. Apple’s App Intents and AI tool protocols such as the Model Context Protocol (MCP) already let apps describe their actions this way, for other reasons. A future computer or phone built on this idea would use screen reading only as a fallback for apps that do not take part.

### 14.6 Suggested order

- First: what changed and skim mode, since they build on focus memory and the item model and would be used constantly.

- Next: the snapping pointer, the reading lens and customize mode.

- Then: task views across apps.

- Experiment: spatial audio, as a small test.

- Long term: apps that describe themselves.

## 15. Open questions

1. Which first app: VS Code with Copilot, or Teams? (VS Code may be easier to test and has an extension API.)

2. Which key scheme: screen reader modifier, hyper key, or both?

3. Fork, new core, or contribute plus companion (section 7.3).

4. Whether the TurnOver maintainer is open to these features and a companion connection point.

5. How to resolve the Command Control number key conflict between region jumping and reading the latest messages.

6. Held modifier or toggle for reading while typing.

7. Whether and when to involve other testers or contributors.

8. Skim mode: automatic advance or one item per key press, and what speech rate.

9. How personal customizations layer over shared profiles, and how they are shared.

10. Whether spatial audio is worth an early experiment.

11. Project name.

## 16. Getting started checklist

1.  Install Xcode and command line tools.

2.  Learn Accessibility Inspector (in Xcode developer tools) to explore the AX tree of Teams and VS Code.

3.  Create a GitHub repository with a README, this plan, and a licence placeholder.

4.  Install Xcode 27, then build and run TurnOver; read README, ARCHITECTURE, docs/DECISIONS and docs/FLAT-VIEW-PLAN first.

5.  Install Ollama and/or MLX and try one small model with a tool-calling test.

6.  Optional: install Hammerspoon to quickly prototype region hotkeys before deeper work.

7.  Start a decisions log file to record each choice and why.

8.  Keep a progress file in the repository so work can resume after breaks.

## 17. Next step: specification

After the foundation decision, write a spec. Suggested outline:

- Glossary (region, item, review cursor, typing cursor, landing rule, profile, action).

- Interaction spec: every command, its default key, behaviour and spoken output.

- Region and item data model, and the app profile file format.

- Focus memory fingerprint format and restore algorithm.

- Action system: list of actions, parameters, and confirmation rules.

- Command layer: prompt structure, tool schema, model requirements, logging.

- Performance targets and test plan.

- Skim mode key word rules per item type, and the customization file format and layering.

- Phase 2 prototype acceptance criteria.
