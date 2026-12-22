# Dial — design

A rotary knob that lives on the right screen edge of a Mac. Every face is a piece of live
information or a control; anyone can add faces with a script. No Dock icon, no menu bar item,
never steals focus. Mockups (Spanish captions): `docs/mockups/*.html`.

## Interaction
- **Rest**: a black bulge on the right edge (same black as the bezel, concave fillets like the notch).
  Faces sit on an inner arc; the face pointing straight left is **active** and its readout
  (ring + value + caption) shows inside the bulge.
- **Hover**: springs from 85 % to 100 % size.
- **Scroll** (two-finger / wheel): rotates between faces, snaps with a spring, haptic tick per detent.
- **⌥ + scroll = knob**: adjusts the active face instead of rotating (minutes, volume…), only if
  the face declares `adjust`. Pill shows "⌥ adjusting · <step>"; releasing ⌥ commits
  (e.g. focus timer starts). Haptic tick per step. Ticks scale drawn around the arc.
- **Card**: moving onto the dial (past the 14 pt screen-edge strip, so scroll bars don't trigger it) or turning it
  opens a card to the left. It stays put while the dial turns; only its contents change. Fixed transparent window,
  clicks pass through everywhere but the card. Closes when the pointer leaves dial + card; never mid-drag.
- **Hover** another rim icon: the middle previews it. **Click the middle**: play/pause on music, card on the rest.
- **Click** on the action (or ⏎ while the card is open) runs `open`: an URL, `shortcut://<name>`
  (Apple Shortcuts via `shortcuts run`), or `cmd:<command>`.
- **Alerts**: a face with `alert: true` shows a dot on its icon; a group shows a dot if any child alerts.
- **Right-click**: Customize…, Refresh, Edit dial.json…, Open faces folder, Reload, Quit.
- `dial://refresh`, `dial://show/<face>`, `dial://music/…` URL scheme.

## Groups (sub-faces)
- A group is one face at the parent level: its icon, a segmented ring (one segment per child,
  colored by child state: normal/alert), value = child count or "N alerts", caption = name.
- The dial itself has **one level**. A group's card shows a tile per child (icon, name, value, bar); clicking one
  shows its details in the same card with a "‹ Group" way back (`esc` too). No modes to get lost in.
- One nesting level (groups cannot contain groups). Root should stay ≤ 6 faces.

## Configuration — `~/.config/dial/dial.json` (watched, hot reload)
```json
{ "faces": [
  "focus", "music", "meeting",
  { "group": "System", "icon": "square.grid.2x2", "faces": ["battery", "cpu", "memory", "disk"] },
  { "group": "Work", "icon": "folder", "faces": ["plugin:github-prs", "plugin:ci"] }
] }
```
Missing file → `focus` and the System group are written on first launch, and the welcome window opens. `music` and
`meeting` are offered there, because turning them on makes macOS ask for permission.

## Plugin protocol — `~/.config/dial/faces/<id>.<interval>.<ext>`
Any executable; interval like `10s`, `5m`, `1h`. It prints one JSON object to stdout:
```json
{ "value": "3", "caption": "PRs", "ring": 0.4, "icon": "arrow.triangle.pull",
  "color": "#a78bfa", "alert": true,
  "detail": [ { "label": "Waiting", "value": "2 days" } ],
  "open": "https://github.com/pulls",
  "adjust": { "value": 25, "min": 5, "max": 90, "step": 5, "unit": "min" } }
```
- Only `value` is required. `icon` is an SF Symbol name. `ring` 0…1.
- `iconImage` (optional): path to a PNG or PDF (absolute, `~/…`, or relative to the faces directory) drawn as a
  template image — tinted with the face colour exactly like the SF Symbol — on the rim, in the ring centre and
  in the card header. If the file is missing or not an image, `icon` is used instead.
- Adjust: Dial re-runs the plugin with env `DIAL_ADJUST=<new value>` on commit, then refreshes.
- Env passed: `DIAL_FACE_ID`, `DIAL_APPEARANCE`. Timeout 20 s; stderr is logged; bad JSON →
  face shows "—" and the card shows the error.
- Example plugins live in `examples/faces/` (github-prs, ci-status, weather via wttr.in).

## Cards made of blocks
- A plugin may print `card`: text, row, bar, stats, chart, list, image, buttons, toggle, slider. Dial draws them, so
  every face looks like part of Dial: no HTML, no custom fonts, no backgrounds. That limit is the feature.
- Touching something re-runs the script with `DIAL_ACTION` / `DIAL_VALUE`; its output is the new state. No daemon,
  no second protocol.
- Limits: 16 blocks, 12 items, 4 buttons, 120 points. Pictures only from disk. Unknown blocks are skipped and explained.

## Editor
- A normal window over the same `dial.json` (never a second source of truth). The real dial is the preview.
- Every change is saved at once and can be undone; unknown keys survive; the last face cannot be removed.
- Faces keep a plain string in the file unless they have a custom look.

## Making faces
- **Forms** (website, app, shortcut, counter, countdown) write an ordinary script. One way of doing things: nothing a
  form makes is special. What people type is quoted so it can never become code (`ScriptText`, tested by running it).
- **Create with AI** is a copy and paste bridge on purpose: no keys, no provider to choose, no network. Order: read the
  code → run it once from a temporary folder → see the face → add it. "Run It Once" is never the default button.
- The notes about the code are a reading aid and say so. Dial does not claim to detect malicious code.
- `click` lets a script own the middle of the dial (count one, open a page); without it the middle opens the card.

## First launch
- An app with no window and no Dock icon must say where it is. The steps in the welcome window tick when they really
  happen on the dial. Opening the app again while it runs brings up Customize.

## Built-in faces
| id | shows | adjust | open |
|---|---|---|---|
| `focus` | remaining time of a focus timer | minutes (5…90, step 5); commit starts | stop timer |
| `meeting` | next calendar event countdown (EventKit, asks permission on first use) | — | join URL found in event (Meet/Zoom/Teams) or Calendar |
| `music` | cover, song, scrub, transport, shuffle, repeat, player switch (AppleScript + the players' change notifications) | the player's volume | play/pause |
| `battery` | % + time left (IOKit) | — | Battery settings |
| `cpu` / `memory` | load % / pressure | — | Activity Monitor |
| `disk` | free space of `/` | — | Storage settings |

Colors: flat black surfaces, no gradients or tinted glows; color only on data. Each built-in has one accent; music takes
its accent from the album cover. Typography SF Pro / SF Symbols.

## Not yet
Nested groups, a plugin gallery, xbar compatibility (v0.2).

## Quality bar
Swift 6, SwiftUI + AppKit panel, macOS 14+, xcodegen. Pure logic (config parsing, plugin output
parsing, interval parsing, group summary, adjust stepping, carousel position, music parsing) in a Core
module with unit tests. Offscreen `-snapshot <dir>` renders every scene for README + GIF.
No personal data, IDs, emails, paths or revenue numbers anywhere in the repo.
