# Dial — design (v0.1)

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
- **Settle / click active face** → black **bubble** opens to the left with `detail` rows and an
  optional primary action button. Closes when the pointer leaves dial + bubble.
- **Click** on the action (or ⏎ while bubble is open) runs `open`: an URL, `shortcut://<name>`
  (Apple Shortcuts via `shortcuts run`), or `cmd:<command>`.
- **Alerts**: a face with `alert: true` shows a dot on its icon; a group shows a dot if any child alerts.
- **Right-click**: Refresh, Edit config…, Reload, Vertical position, Quit.
- `dial://refresh` URL scheme.

## Groups (sub-faces)
- A group is one face at the parent level: its icon, a segmented ring (one segment per child,
  colored by child state: normal/alert), value = child count or "N alerts", caption "NAME ›".
- Click (or ⏎) on an active group **enters** it: the arc animates to the children with a back
  chevron at the top of the arc; breadcrumb pill "Group › Child".
- Leave with: click the chevron, `esc`, scrolling past the first/last child, or pointer leaving.
- One nesting level in v0.1 (groups cannot contain groups). Root should stay ≤ 6 faces.

## Configuration — `~/.config/dial/dial.json` (watched, hot reload)
```json
{ "faces": [
  "focus", "meeting", "music",
  { "group": "System", "icon": "square.grid.2x2", "faces": ["battery", "cpu", "memory", "disk"] },
  { "group": "Work", "icon": "folder", "faces": ["plugin:github-prs", "plugin:ci"] }
] }
```
Missing file → sensible default (the config above minus plugins) is written on first launch.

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
  in the bubble header. If the file is missing or not an image, `icon` is used instead.
- Adjust: Dial re-runs the plugin with env `DIAL_ADJUST=<new value>` on commit, then refreshes.
- Env passed: `DIAL_FACE_ID`, `DIAL_APPEARANCE`. Timeout 20 s; stderr is logged; bad JSON →
  face shows "—" and the bubble shows the error.
- Example plugins live in `examples/faces/` (github-prs, ci-status, weather via wttr.in).

## Built-in faces (v0.1)
| id | shows | adjust | open |
|---|---|---|---|
| `focus` | remaining time of a focus timer | minutes (5…90, step 5); commit starts | stop timer |
| `meeting` | next calendar event countdown (EventKit, asks permission on first use) | — | join URL found in event (Meet/Zoom/Teams) or Calendar |
| `music` | now playing (Music / Spotify via AppleScript) | system volume | play/pause |
| `battery` | % + time left (IOKit) | — | Battery settings |
| `cpu` / `memory` | load % / pressure | — | Activity Monitor |
| `disk` | free space of `/` | — | Storage settings |

Colors: color only on data; each built-in has one accent. Typography SF Pro / SF Symbols.

## Non-goals v0.1
Nested groups, a plugin gallery, xbar compatibility (v0.2), settings UI beyond "Edit config…".

## Quality bar
Swift 6, SwiftUI + AppKit panel, macOS 14+, xcodegen. Pure logic (config parsing, plugin output
parsing, interval parsing, group summary, adjust stepping, navigation state machine) in a Core
module with unit tests. Offscreen `-snapshot <dir>` renders every scene for README + GIF.
No personal data, IDs, emails, paths or revenue numbers anywhere in the repo.
