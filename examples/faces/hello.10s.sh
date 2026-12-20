#!/bin/sh
# Dial plugin — the smallest useful face: the current time. No dependencies.
# Save as ~/.config/dial/faces/hello.10s.sh, `chmod +x` it, then add "plugin:hello" to dial.json.
now=$(date +%H:%M)
cat <<JSON
{
  "value": "$now",
  "caption": "Clock",
  "icon": "clock",
  "color": "#5ac8fa",
  "detail": [ { "label": "Date", "value": "$(date '+%a %d %b')" } ],
  "open": "cmd:open -a Calendar"
}
JSON
