# Reading tools

These Waypoint features help you move through busy apps quickly. Each can be switched off, and command shortcuts can be
changed in the key list. "VO" below means the Waypoint key (Caps Lock or whichever you chose).

## Skim: hear a list quickly

Use it in a list of messages, files or results.

1. Press **VO-Option-N**. Waypoint says "skim on" and how many items there are.
2. **Up** and **Down** now say each item's key words only, fast, with a tick between items. The speech rate returns to
   normal a moment after the last item.
3. **Return** says the item in full and leaves the cursor on it, and skimming ends.
4. **Escape** or **VO-Option-N** again ends it without choosing.

Skim ends by itself when the focus moves to something else, you switch apps, a menu opens or you leave it alone for five
minutes. Nothing plays by itself. If it says "skim is off", run the **skimEnable** command.

## Review layer: read around while you type

In a text field, such as a chat box, you can read the page or window without leaving the field and without typing
anything. The layer is on by default.

1. Hold **Left Option + Right Shift** and press a key. Each press is one step and the field keeps the keyboard.
   To switch without holding anything, press and release **Left Option + Left Control** together twice quickly.
   Waypoint says "review layer on." Repeat the double tap, or press **Escape**, to return to the first layer.
   **VO-Option-R** also toggles the layer. The layer turns off when you switch apps, open a menu, or leave it idle
   for five minutes.
2. Keys: letters are browse-mode quick keys (**H** next heading, with **Left Shift** added, previous); **Up** and **Down**
   read by line, **Left** and **Right** by character, **Right Option** with them by word; **Home**, **End** and the
   **Page** keys jump; **Tab** goes to the next link or control (**Left Shift** for the previous), in the review only,
   and never moves the real focus; **Return** presses what is under the cursor. Quick keys do not wrap round the page.
   From a chat's message box the review starts at the latest message. It keeps its place while you type; it moves to a
   message only when a new one arrives, and says "new message".
3. **Left Shift** with the chord and an arrow selects text in the field (with **Right Option**, by word).
   The layer has its own arrow Quick Nav, apart from the main one. With the chord held (or the layer kept on), press
   **Left and Right Arrow together** to turn it off or on; each layer keeps its own state, rotor kind and place. The
   layer's on or off and rotor kind are remembered for each app and window. The arrow chords work as in the main layer:
   **Up and Down** presses what is under the cursor; **Up** with **Left** or **Right** changes the rotor kind; **Right
   and Down** interacts (into the list or table ahead), **Left and Down** stops interacting. It starts on. Off, the
   arrows go to the field as typed.
4. Afterwards, for five minutes: **VO-Option-S** says where the review cursor is, **VO-Option-Q** puts the reviewed text
   into the field as a quote, **VO-Option-I** inserts it as it is, and **VO-Option-Y** copies it.

Passwords and read-only fields are refused. **VO-Shift-F5** and a click with the Waypoint key held (no click reaches the
app) put the review position where the mouse pointer is.

### Type and read: typing and reading together

Press **VO-Command-Shift-Return** in a text field to type and read at once, with nothing to switch. Typing, **Return**
(it sends the message) and **Escape** go to the field. The arrows, **Home**, **End** and the **Page** keys read around it. **Right Option** with an arrow reads by word; **Right Command** with
an arrow moves the caret in the field. **Shift** with an arrow selects, and **Left Option** or **Left Command** with an
arrow move in the field as usual. **Left Option** with a letter or number is the page's quick key (**Left Shift** added
goes back), **Left Option + Return** presses what you are on, and **Left Option + Tab** moves to the next control. For
special characters made with Option, press the toggle to go back to plain typing. The choice is remembered for each field
and the mode ends when you move to another app, a menu or a different field. A recipe may set `"typeThrough": true` to
have it on by default in an app's text fields. It never works in a password field.

## Put back lost text

Some apps wipe a text field: GitHub Copilot's message box came back with only its first sentence after a menu was opened
and closed. Waypoint keeps a private copy of the long text in each field you type in, in the computer's memory only: it is
never saved to a file, never written to the log, never taken from a password field, and gone when Waypoint quits. It keeps
the last eight fields.

When a field suddenly loses most of its text, Waypoint holds on to the longer text. Go back to the field and press
**VO-Control-Z** (Waypoint key with **Control** and **Z**). It says "text put back" and how many characters, or "no lost text for
this field". If the field holds other text, that stays and the lost text goes after it. Press it again and it says the text is
already back; nothing is used up. Sending a message with Return empties the field too, so the same key brings the sent message
back for as long as the field stays in the last eight.

## Places: bookmarks and recent places

- **VO-Option-B** bookmarks the current item, named from its text.
- **VO-Option-G** opens your bookmarks: type part of a name and press Return to go there.
- **VO-Option-P** lists recent places, newest first.

Bookmarks are saved in `places.json` in Waypoint's support folder. The command **placesDelete** removes one.

## Focus memory: return to where you were

- Switching away from an app and back puts the focus where you left it, if the app has not already done so itself.
- In apps with named regions (Teams, GitHub Copilot, Notes), moving to another region and back lands on the item you were
  on and says so. In a message region it lands on the newest message if one has arrived, and says "newest".
- It is kept across restarts for a week, as short fingerprints (roles and up to 80 characters of text), in
  `focus-memory.json`. **focusMemoryPersist** turns that off and **focusMemoryForget** empties it.

## Areas: jump to a part of any window

- **Right Option 1** to **9** go to the window's panes and bands, in layout order; the side panel is last.
- **Right Option 0** lists the app's bars and every toolbar button. On a tool area (a ribbon, a formatter) the digit opens
  its controls as a list; on a list, table or page it puts the focus there.
- **VO-Option-O** lists the controls of the area you are in (twice, the global ones). **VO-Option-M** goes to the main
  content, **VO-Option-A** to the first list, **VO-Option-F** to the search field.
- With the second reader (above), hold its chord as well to jump the second reader instead of the keyboard.

The details are in `docs/AREAS.md`.

## Anywhere, actions, what changed, describe

- **VO-Command-A** opens Anywhere: type to narrow a list of apps, the front app's menu commands, what can be done to the
  item you are on, the app's parts and Waypoint's own commands. Return runs one, Escape closes it.
- **VO-Command-Space** lists everything that can be done to the item you are on, including its right-click menu.
- **Control-Command-W** says what is new in this part of the window since you left it; twice, in every part of the app.
- **Control-Command-0** describes the app in front and its parts; twice, as a list where Return goes to a part.
- In a list, a letter jumps to the next item that starts with it, whatever the sort order; letters typed together make a
  prefix.

## Sounds

Only skim plays a sound when it starts and ends, and a tick between items. The other tools do not mark themselves with a sound.

## Changing the keys

Every key above is a command in the key list, category Waypoint. Choose a command and press a new key, or remove its key.
The Right Command launcher is described in [the launcher](launcher.html).
