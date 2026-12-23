#!/usr/bin/env bash
# clip.sh <name> <sequence> <camera> [frames] [WxH] [extra user args]
#   Renders a treadmill sequence through the real renderer at 60 frames a second and encodes
#   out/hero/<name>.mp4 (H.264). Frames are a scratch product and are removed afterwards.
set -euo pipefail
. "$(dirname "$0")/../../tools/env.sh"
NAME="$1"; SEQ="$2"; CAM="$3"; FR="${4:-600}"; RES="${5:-1280x720}"; shift $(( $# < 5 ? $# : 5 ))
OUT="$NATIVE/out/hero"; TMP="$OUT/_frames_$NAME"; mkdir -p "$TMP"; rm -f "$TMP"/*.png
gd 600 --headless --import >/dev/null
gd 43200 --rendering-driver vulkan --resolution "$RES" --fixed-fps 60 --write-movie "$TMP/f.png" res://hero/treadmill/treadmill.tscn -- --clip="$SEQ@$CAM" --frames="$FR" --out="$OUT" "$@" >/dev/null
ffmpeg -y -loglevel error -framerate 60 -i "$TMP/f%08d.png" -vf "scale=${SCALE:-1280:720}:flags=lanczos" -c:v libx264 -pix_fmt yuv420p -crf "${CRF:-23}" -preset slow -movflags +faststart "$OUT/$NAME.mp4"
rm -rf "$TMP"
ls -la "$OUT/$NAME.mp4"
