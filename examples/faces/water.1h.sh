#!/bin/sh
# Dial plugin — glasses of water today, with the last seven days.
# Shows how a card with buttons, a chart and a slider works. No dependencies, no network.
dir="${DIAL_STATE_DIR:-$HOME/.local/state/dial-water}"; mkdir -p "$dir"
today=$(date +%F)
read_n() { n=$(cat "$1" 2>/dev/null); case "$n" in ''|*[!0-9]*) echo "$2";; *) echo "$n";; esac; }
count=$(read_n "$dir/$today" 0); goal=$(read_n "$dir/goal" 8)

# Dial runs the script again with DIAL_ACTION when something in the card is touched.
case "$DIAL_ACTION" in
  add)    count=$((count + 1)); echo "$count" > "$dir/$today" ;;
  remove) [ "$count" -gt 0 ] && count=$((count - 1)); echo "$count" > "$dir/$today" ;;
  goal)   case "$DIAL_VALUE" in ''|*[!0-9]*) ;; *) goal=$DIAL_VALUE; echo "$goal" > "$dir/goal" ;; esac ;;
esac
[ "$goal" -gt 0 ] || goal=8

week=""
for ago in 6 5 4 3 2 1 0; do week="$week,$(read_n "$dir/$(date -v-${ago}d +%F)" 0)"; done
[ "$count" -ge "$goal" ] && note="Done for today" || note="$((goal - count)) to go"

cat <<JSON
{
  "value": "$count", "caption": "of $goal glasses", "title": "Water", "icon": "drop", "color": "#5ac8fa",
  "ring": $(awk "BEGIN { print ($count >= $goal) ? 1 : $count / $goal }"),
  "card": [
    { "type": "text", "style": "title", "text": "$count of $goal glasses" },
    { "type": "text", "style": "note", "text": "$note" },
    { "type": "buttons", "items": [
      { "icon": "minus", "action": "remove" },
      { "label": "Drink one", "icon": "drop", "action": "add", "primary": true } ] },
    { "type": "chart", "style": "bars", "label": "Last 7 days", "values": [${week#,}],
      "range": ["$(date -v-6d +%a)", "Today"] },
    { "type": "slider", "label": "Daily goal", "action": "goal", "value": $goal, "min": 4, "max": 16, "step": 1 }
  ]
}
JSON
