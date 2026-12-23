#!/usr/bin/env bash
# shots.sh <name> <WxH> <cols> <shot,shot,...> [extra user args]
#   Renders treadmill stills ("<sequence>@<frame>@<camera>") through the real renderer and tiles them into
#   out/hero/<name>.jpg. Used for looking at poses frame by frame.
set -euo pipefail
. "$(dirname "$0")/../../tools/env.sh"
NAME="$1"; RES="$2"; COLS="$3"; SHOTS="$4"; shift 4
OUT="$NATIVE/out/hero/$NAME"; mkdir -p "$OUT"; rm -f "$OUT"/*.png
gd 600 --headless --import >/dev/null
gd 7200 --rendering-driver vulkan --resolution "$RES" --fixed-fps 60 res://hero/treadmill/treadmill.tscn -- --stills --shots="$SHOTS" --warm="${WARM:-3}" --out="$OUT" "$@"
FILES=(); IFS=, read -ra S <<< "$SHOTS"; for s in "${S[@]}"; do FILES+=("$OUT/$s.png"); done
python3 "$NATIVE/tools/sheet.py" "$NATIVE/out/hero/$NAME.jpg" "$COLS" "${FILES[@]}"
