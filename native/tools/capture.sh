#!/usr/bin/env bash
# capture.sh stills [WxH] [shot]   -> out/stills/<shot>.png (+ jpg, sheet)
# capture.sh clip   [WxH] [frames] -> out/clip/corner.mp4 (60 fps, H.264)
# One command reproduces the look sample on any machine with the engine installed (Linux or macOS).
set -euo pipefail
. "$(dirname "$0")/env.sh"
MODE="${1:-stills}"; RES="${2:-2560x1440}"
SCENE=res://scenes/corner.tscn
# import any new or changed generated assets first, so a stale cache can never silently drop modules
gd 1800 --headless --import >/dev/null
if [ "$MODE" = stills ]; then
  OUT="$NATIVE/out/stills"; mkdir -p "$OUT"
  EXTRA=(); [ -n "${3:-}" ] && EXTRA=(--shot="$3")
  gd 7200 --rendering-driver vulkan --resolution "$RES" --fixed-fps 60 "$SCENE" -- --stills --out="$OUT" "${EXTRA[@]}"
  for f in "$OUT"/*.png; do python3 -c "import sys;from PIL import Image;Image.open(sys.argv[1]).convert('RGB').save(sys.argv[1][:-4]+'.jpg',quality=90)" "$f"; done
  python3 "$NATIVE/tools/sheet.py" "$OUT/sheet.jpg" 3 "$OUT"/*.png
else
  FR="${3:-600}"; OUT="$NATIVE/out/clip"; mkdir -p "$OUT/frames"; rm -f "$OUT"/frames/*.png
  gd 43200 --rendering-driver vulkan --resolution "$RES" --fixed-fps 60 --write-movie "$OUT/frames/f.png" "$SCENE" -- --clip=flythrough --frames="$FR" --out="$OUT"
  ffmpeg -y -loglevel error -framerate 60 -i "$OUT/frames/f%08d.png" -c:v libx264 -pix_fmt yuv420p -crf 20 -preset slow -movflags +faststart "$OUT/corner.mp4"
  ls -la "$OUT/corner.mp4"
fi
