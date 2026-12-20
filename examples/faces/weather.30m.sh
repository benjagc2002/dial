#!/bin/sh
# Dial plugin — current weather from wttr.in.
# Network: this script (not Dial) calls https://wttr.in, which sees your IP address.
LOCATION=""           # e.g. "Santiago"; empty = wttr.in guesses from your IP

out=$(curl -fsS --max-time 10 "https://wttr.in/${LOCATION}?format=%t|%C|%h|%w") || { echo "wttr.in is not reachable" >&2; exit 1; }
temp=${out%%|*};  rest=${out#*|}
cond=${rest%%|*}; rest=${rest#*|}
hum=${rest%%|*};  wind=${rest#*|}
temp=${temp#+}

printf '{"value":"%s","caption":"%s","icon":"cloud.sun","color":"#5ac8fa","detail":[{"label":"Humidity","value":"%s"},{"label":"Wind","value":"%s"}],"open":"https://wttr.in/%s"}\n' \
  "$temp" "$cond" "$hum" "$wind" "$LOCATION"
