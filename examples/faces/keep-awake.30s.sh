#!/bin/sh
# Dial plugin — keep the Mac awake (macOS' own `caffeinate`), with a switch and timed buttons.
# No dependencies, no network.
dir="$HOME/.local/state/dial-keep-awake"; mkdir -p "$dir"; pidfile="$dir/pid"; endfile="$dir/end"
running() { pid=$(cat "$pidfile" 2>/dev/null); [ -n "$pid" ] && ps -p "$pid" -o comm= 2>/dev/null | grep -q caffeinate; }
stop() { running && kill "$pid"; rm -f "$pidfile" "$endfile"; }
start() { # minutes, 0 = until turned off
  stop
  if [ "$1" -gt 0 ]; then nohup caffeinate -di -t $(($1 * 60)) >/dev/null 2>&1 </dev/null & 
  else nohup caffeinate -di >/dev/null 2>&1 </dev/null & fi
  echo $! > "$pidfile"
  if [ "$1" -gt 0 ]; then echo $(($(date +%s) + $1 * 60)) > "$endfile"; fi
}

case "$DIAL_ACTION" in
  power) [ "$DIAL_VALUE" = true ] && start 0 || stop ;;
  30) start 30 ;;
  60) start 60 ;;
  120) start 120 ;;
esac

if running; then
  on=true; value="On"; note="Until you turn it off"
  if [ -f "$endfile" ]; then left=$((($(cat "$endfile") - $(date +%s) + 59) / 60)); value="${left}m"; note="$left min left"; fi
else on=false; value="Off"; note="The Mac sleeps as usual"; fi

cat <<JSON
{
  "value": "$value", "caption": "Keep awake", "title": "Keep awake", "icon": "cup.and.saucer", "color": "#ff9f43",
  "ring": $([ $on = true ] && echo 1 || echo 0),
  "card": [
    { "type": "toggle", "label": "Keep this Mac awake", "on": $on, "action": "power" },
    { "type": "text", "style": "note", "text": "$note" },
    { "type": "buttons", "items": [
      { "label": "30 min", "action": "30" }, { "label": "1 h", "action": "60" }, { "label": "2 h", "action": "120" } ] }
  ]
}
JSON
