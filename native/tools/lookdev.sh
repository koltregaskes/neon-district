#!/usr/bin/env bash
# lookdev.sh <res://asset> [WxH]  -> out/lookdev/<asset>_{iso,front,side,back,top,close}.png + sheet jpg
set -euo pipefail
. "$(dirname "$0")/env.sh"
A="$1"; RES="${2:-1280x720}"; OUT="$NATIVE/out/lookdev"; mkdir -p "$OUT"
gd 1800 --headless --import >/dev/null
gd 600 --rendering-driver vulkan --resolution "$RES" --fixed-fps 60 -- --lookdev="$A" --out="$OUT"
B=$(basename "${A%.*}")
python3 "$NATIVE/tools/sheet.py" "$OUT/${B}_sheet.jpg" 3 "$OUT/${B}_iso.png" "$OUT/${B}_front.png" "$OUT/${B}_side.png" "$OUT/${B}_back.png" "$OUT/${B}_top.png" "$OUT/${B}_close.png"
