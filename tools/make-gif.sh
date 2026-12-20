#!/bin/sh
# Builds docs/dial.gif from the offscreen frames:
#   Dial.app/Contents/MacOS/Dial -snapshot build/gif -frames
#   tools/make-gif.sh build/gif/frames docs/dial.gif
set -eu
frames="${1:?frames dir}"; out="${2:?output gif}"
list="$frames/frames.txt"
# ffmpeg's concat demuxer ignores the duration of the last entry unless the file is repeated.
last=$(grep "^file" "$list" | tail -1)
{ cat "$list"; echo "$last"; } > "$frames/concat.txt"
# Crop the empty desk on the left, scale down, one optimised palette for the whole animation.
filters="crop=708:720:240:0,fps=24,scale=560:-1:flags=lanczos"
ffmpeg -y -loglevel error -f concat -safe 0 -i "$frames/concat.txt" -vf "$filters,palettegen=max_colors=96:stats_mode=diff" "$frames/palette.png"
ffmpeg -y -loglevel error -f concat -safe 0 -i "$frames/concat.txt" -i "$frames/palette.png" \
  -lavfi "$filters [x]; [x][1:v] paletteuse=dither=bayer:bayer_scale=4:diff_mode=rectangle" "$out"
echo "wrote $out ($(du -h "$out" | cut -f1))"
