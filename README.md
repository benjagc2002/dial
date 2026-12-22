# Dial

A rotary knob that lives on the right edge of your Mac's screen. Every face is a piece of live information or a control — battery, what is playing on Spotify or Apple Music, your next meeting, a focus timer, anything a script can print — and you turn between them with a two-finger scroll. No Dock icon, no menu bar item, and it never steals focus.

Built with Swift 6 and SwiftUI. macOS 14+. No Electron, no third-party dependencies, no analytics.

<p align="center"><img src="docs/dial.gif" width="420" alt="Dial: hold ⌥ to set a focus timer, rotate, open a group and one of its faces, control the music"></p>

```sh
brew tap benjagc2002/tap && brew trust benjagc2002/tap
brew install --cask dial
```

Or download [`Dial.dmg`](https://github.com/benjagc2002/dial/releases/latest). Signed and notarized by Apple.

## How it works

The dial rests as a hairline nub on the bezel. Point at the edge and it springs open into a black bulge joined to the screen with concave fillets, like the notch. Faces sit on an inner arc; the one pointing straight left is **active** and shows its ring, value and caption.

| You do | It does |
| --- | --- |
| Point at the edge | Springs open from the nub. Moving away closes it. |
| Two-finger scroll / wheel | Rotates between faces, snaps with a spring, one haptic tick per detent. The card follows. |
| **⌥ + scroll** | The *knob*: adjusts the active face (minutes, volume…) instead of rotating — only for faces that declare `adjust`. A pill reads "⌥ adjusting · 5 min per step"; releasing ⌥ commits (the focus timer starts). |
| Move onto the dial, or turn it | A **card** opens beside it with everything about the active face, and its controls. |
| Rest on another icon | The middle previews it; click to bring it to the pointer. |
| Click the middle | Play / pause on the music face; adds one to a counter, opens a website…; the card on the others. |
| Click the card's button (or ⏎) | Runs the face's `open`: a URL, an Apple Shortcut or a shell command. |
| Click a tile in a *group* | Shows that face's details in the same card; `‹ Group` (or esc) goes back. |
| Right-click | **Customize…**, How Dial Works…, Refresh, Edit dial.json…, Open faces folder, Reload, Quit. |

A face with `alert: true` shows a breathing dot on its icon; a group shows a dot if any child alerts. Reduce Motion is respected everywhere.

| Music | A group | One of its faces |
| :---: | :---: | :---: |
| <img src="docs/music.png" width="260" alt="Cover, scrub bar, transport, volume and a Spotify / Apple Music switch"> | <img src="docs/group.png" width="260" alt="System group: a tile per face with its value and a bar"> | <img src="docs/group-detail.png" width="260" alt="Battery details, with a way back to System"> |

### Music

Cover, title, a bar you can scrub, previous / play / next, shuffle, repeat and volume, for **Spotify** and **Apple Music**. With both installed a switch chooses which one you are driving; otherwise the dial follows whoever is playing. The volume is the player's own, not the Mac's. Dial listens to the players' own announcements, so a new song shows up at once.

### Groups

A group is one face at the root that holds up to a handful of child faces, so the root can stay small (aim for six or fewer). Its icon sits on the arc; its ring has **one segment per child**, coloured by that child's state (normal / alert / unavailable); its value is the child count, or "N alerts". Its card has a tile per child — icon, value, bar — so you see all of them without opening anything; click one for its details.

There is one level: groups cannot contain groups.

## Install

With Homebrew, or from the [latest release](https://github.com/benjagc2002/dial/releases/latest): open `Dial.dmg` and drag Dial to Applications. The first time it opens it shows you where the dial is and asks which faces you want; macOS asks for permission only for the ones that need it. (`brew trust` is needed on Homebrew 7+, which refuses third-party taps until you trust them.)

To build from source (macOS 14+, Xcode 16+, [XcodeGen](https://github.com/yonaskolb/XcodeGen)):

```sh
brew install xcodegen
git clone https://github.com/benjagc2002/dial && cd dial
xcodegen generate
xcodebuild -project Dial.xcodeproj -scheme Dial -configuration Release -derivedDataPath build/dd build
open build/dd/Build/Products/Release/Dial.app      # or move it to /Applications
```

Run the tests:

```sh
xcodebuild -project Dial.xcodeproj -scheme Dial -destination 'platform=macOS' test
```

If ad-hoc signing fails on your machine, set `DEVELOPMENT_TEAM` in `project.yml` and pass `-allowProvisioningUpdates`.

Dial is intentionally **not sandboxed**: it runs your plugin scripts and reads `~/.config/dial/`. macOS asks for permission only when a face needs it (Calendar for `meeting`, Automation for `music`).

## Customize

Right-click the dial › **Customize…** (or `open dial://customize`). The dial stays out while the window is open: it is the preview, and every change shows on it at once.

<p align="center"><img src="docs/editor.png" width="560" alt="Customize Dial: the list of faces, and name, group, color and icon of the selected one"></p>

- Drag to reorder, in and out of groups. `+` adds built-in faces, your scripts, or a group; `−` or ⌫ removes. ⌘Z undoes.
- Give any face another name, color and icon (any SF Symbol, or your own picture).
- Put the dial on the left or the right edge, at the height you like, and open it at login.

### Make your own, without code

The `+` menu has forms for the usual ones: **open a website**, **open an app**, **run an Apple Shortcut**, a **counter** (coffees, push-ups; optionally with a goal and starting over every day) and a **countdown** to a date. Each one becomes a small script in `~/.config/dial/faces/` that you can read and change.

### Create with AI

For everything else, `+` › **Create with AI…**

1. Say what you want: "the price of bitcoin, with a chart of the last month".
2. Dial copies a question that explains how faces work. Send it to the assistant you already use: Claude, ChatGPT, Gemini…
3. Copy the answer and paste it in Dial.

<p align="center"><img src="docs/ai-review.png" width="430" alt="Read it before it runs: the code, and what stands out in it"> <img src="docs/ai-works.png" width="430" alt="It works: what the new face shows, before adding it"></p>

Dial shows you the code and points out what deserves a second look (it goes online, it deletes files…). It runs once, only when you say so, and shows you the result before adding it. If it fails, it copies the problem so your assistant can fix it. Dial itself never talks to any AI service: no account, no key, nothing sent.

A script can do anything you can do on your Mac. Those notes help you read it; they do not prove it is safe.

### The file

The editor writes the same `dial.json` described below, keeps anything in it that it does not know, and leaves the previous version in `dial.backup.json`.

## Configuration

`~/.config/dial/dial.json`, created on first launch and **hot-reloaded** when you save it (a broken edit is ignored and flagged in the right-click menu; the previous layout stays):

```json
{
  "faces": [
    "focus", "music", "meeting",
    { "group": "System", "icon": "square.grid.2x2", "faces": ["battery", "cpu", "memory", "disk"] },
    { "group": "Work", "icon": "folder", "color": "#a78bfa", "faces": ["plugin:github-prs", "plugin:ci-status"] }
  ]
}
```

- A string is a face: a built-in id, or `plugin:<id>` for a script in `~/.config/dial/faces/`.
- An object with `group` is a group: `icon` is an SF Symbol name, `color` (optional) a hex colour, `faces` its children.
- `{ "face": "battery", "name": "Juice", "icon": "bolt", "color": "#4ade80" }` is a face with your own look. All but `face` are optional; `iconImage` takes a `.png` or `.pdf` (absolute, or relative to `~/.config/dial/`).
- `"side": "left"`, next to `faces`, moves the dial to the left edge.
- Set `DIAL_CONFIG_DIR` to use another folder (handy for trying things out).

### Built-in faces

| id | Shows | ⌥ + scroll | Action |
| --- | --- | --- | --- |
| `focus` | Focus timer countdown | minutes, 5…90 in steps of 5; releasing ⌥ starts it | 15 / 25 / 45 / 60 / 90 min presets, Stop timer |
| `meeting` | Countdown to your next calendar event (EventKit) | — | Join the Meet / Zoom / Teams link found in the event, or open Calendar |
| `music` | Song and artist, with the cover and full controls | the player's volume | Play / pause (click the middle) |
| `battery` | Percentage and time left (IOKit) | — | Battery settings |
| `cpu` | CPU load | — | Activity Monitor |
| `memory` | Memory in use | — | Activity Monitor |
| `disk` | Free space on `/` | — | Storage settings |

Colour appears only on data: each built-in has one accent, and a low battery or disk turns it yellow.

## Plugins

A plugin is **any executable** in `~/.config/dial/faces/` named `<id>.<interval>.<ext>`, for example `github-prs.5m.sh`. The interval is a number and `s`, `m`, `h` or `d` (`10s`, `5m`, `1h`; at least 1 s; without one the script runs every minute). Dial runs it and reads **one JSON object from stdout**:

```sh
#!/bin/sh
# ~/.config/dial/faces/hello.10s.sh   (chmod +x it, then add "plugin:hello" to dial.json)
cat <<JSON
{
  "value": "$(date +%H:%M)",
  "caption": "Clock",
  "icon": "clock",
  "color": "#5ac8fa",
  "detail": [ { "label": "Date", "value": "$(date '+%a %d %b')" } ],
  "open": "cmd:open -a Calendar"
}
JSON
```

| Key | Type | Meaning |
| --- | --- | --- |
| `value` | string or number | **Required.** The big text next to the active face. |
| `caption` | string | Small label under it. |
| `ring` | 0…1 | Progress ring around the icon. |
| `icon` | string | An [SF Symbol](https://developer.apple.com/sf-symbols/) name (unknown names fall back to a dashed circle). |
| `iconImage` | string | Your own icon: a `.png` or `.pdf` (absolute, `~/…`, or relative to the faces folder). Drawn as a template, tinted with the face colour like an SF Symbol, on the rim, in the ring and in the card. Use black on transparent; if it cannot be loaded, `icon` is used. |
| `color` | `"#rrggbb"` | Accent colour of the face. |
| `alert` | bool | Shows the attention dot (and marks its group). |
| `detail` | `[{label, value}]` | Rows in the card. A value that starts with a percentage (`"82% left · resets in 1h"`) gets a bar, and what follows the `·` becomes a quiet note. |
| `open` | string | What the card's button does: an `https://…` URL (a bare `github.com/pulls` gets `https://`), `shortcut://<name>` (runs an Apple Shortcut), `cmd:<shell command>`, or `dial://<action>`. |
| `adjust` | `{value, min, max, step, unit}` | Makes the face adjustable: ⌥ + scroll, and a slider in the card. |
| `click` | string | What clicking the middle of the dial does: `open`, or the name of an [action](#cards). Without it, the card opens. |
| `title`, `subtitle`, `openLabel` | string | Optional: the card's headline and muted line, and the button text. |

### Cards

With `card`, a script describes everything under the title: an array of blocks, drawn top to bottom in Dial's look. You choose what goes in; Dial takes care of how it looks.

<p align="center"><img src="docs/card.png" width="330" alt="A water tracker: buttons, last seven days, daily goal"> <img src="docs/card-store.png" width="330" alt="A store: stats, line chart, list, bar and switch"></p>

| `type` | Fields |
| --- | --- |
| `text` | `text`, `style`: `title`, `body` (default) or `note` |
| `row` | `label`, `value` |
| `bar` | `label`, `value` 0…1, optional `text` (instead of the percentage) and `note` |
| `stats` | `items`: `[{label, value}]`, side by side |
| `chart` | `values` (2…120 numbers), `style`: `line` (default) or `bars`, optional `label`, `text`, `range`: `["Mon", "Today"]` |
| `list` | `items`: `[{title, subtitle, value, icon, open or action}]`, up to 12 |
| `image` | `path` to a file on this Mac (png, jpg, heic, gif, pdf), `height` 40…240 |
| `buttons` | `items`: `[{label, icon, primary, open or action}]`, up to 4 |
| `toggle` | `label`, `on`, `action` |
| `slider` | `label`, `value`, `min`, `max`, `step`, `unit`, `action` |

`open` works as in the table above. `action` is any word you like: Dial **runs the script again** with `DIAL_ACTION=<word>` (and `DIAL_VALUE=true`/`false` from a toggle, or the number from a slider), and shows whatever it prints. So one script both draws the card and answers it:

```sh
case "$DIAL_ACTION" in
  add) echo $((count + 1)) > "$file" ;;
esac
# …then print the JSON as usual
```

See [`water`](examples/faces/water.1h.sh) and [`keep-awake`](examples/faces/keep-awake.30s.sh). A block Dial does not understand is skipped; `-diagnose` says which one and why.

**Adjusting.** If a plugin declares `adjust`, releasing ⌥ (or the slider) re-runs the script with `DIAL_ADJUST=<new value>` in its environment, then refreshes it:

```sh
if [ -n "$DIAL_ADJUST" ]; then
  osascript -e "set volume output volume $DIAL_ADJUST"    # apply the value the user dialled in
fi
```

**Environment**: `DIAL_ACTION`, `DIAL_VALUE` and `DIAL_ADJUST` when something was touched; always `DIAL_FACE_ID` (the id from the file name) and `DIAL_APPEARANCE` (`dark` — the dial is always black). `PATH` includes `/opt/homebrew/bin` and `/usr/local/bin`.
**Limits**: 20 s timeout; stderr is logged (Console, subsystem `io.github.benjagc2002.dial`); invalid JSON, a non-zero exit or a missing `+x` shows the face as "—" and puts the reason in its card.

Ready-made examples are in [`examples/faces/`](examples/faces): `hello`, `water` and `keep-awake` (no dependencies), `github-prs` and `ci-status` (need the GitHub CLI), and `weather` (wttr.in). Copy one, `chmod +x`, and add it to `dial.json`.

To check a setup without drawing anything, run `Dial.app/Contents/MacOS/Dial -diagnose`: it loads your config, runs every plugin and the safe built-ins once, and prints what each returned.

## `dial://` URLs

`open -g dial://refresh` refreshes every face. `dial://reload`, `dial://focus/start`, `dial://focus/stop`, `dial://music/playpause`, `dial://music/next`, `dial://music/previous`, `dial://customize` and `dial://welcome` also work. `dial://show/music` opens the dial on that face for a few seconds: Shortcuts, Raycast, a keyboard shortcut or a script can drive the dial.

## Keyboard

⏎ (run the card's action) and esc (back to the group / close the card) are read through a global key monitor, which macOS only delivers if you grant Dial **Accessibility** access. Everything works without it using the pointer.

## Privacy

- Dial collects nothing. Calendar events, the now-playing track and system stats stay on your Mac.
- Dial makes **one kind of network request**: with Spotify, it downloads the cover of the song from Spotify's own image servers (`scdn.co`, `spotifycdn.com`, https only) and keeps the last 40 in `~/Library/Caches`. No account, no API key. Apple Music covers come from the app itself.
- Everything else on the network is whatever **your plugins** do (the bundled `github-prs`, `ci-status` and `weather` examples call GitHub and wttr.in; each says so in its header).
- Plugins run with your user's permissions and are never sandboxed: only install scripts you have read.

## Development

```
Sources/Core   pure logic, unit-tested: geometry, rotation, config and plugin parsing, group summary,
               adjust stepping, card blocks, face templates, reading AI answers, the editor's list operations, carousel position, music scripts and parsing, built-in maths
Sources/UI     SwiftUI: dial surface, rim glyphs, readout, knob scale, the card and its music player
Sources/App    AppKit panels, pointer and scroll handling, face store, built-in faces, plugin runner
examples/      sample plugins           docs/mockups   the original design mockups
```

`Dial.app/Contents/MacOS/Dial -snapshot <dir>` renders every scene offscreen with demo data (add `-frames` for the animation frames); `tools/make-gif.sh` turns them into `docs/dial.gif`. See [DESIGN.md](DESIGN.md) for the full design and its non-goals (nested groups, a gallery, xbar compatibility).

## License

MIT License. See [LICENSE](LICENSE) for details.
