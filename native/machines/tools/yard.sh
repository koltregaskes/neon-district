#!/usr/bin/env bash
# The machine yard: one command per job. Everything is deterministic (fixed seeds, fixed 60 Hz clock).
#   yard.sh build   <machine>                         model + rig record + data file (Blender from Python)
#   yard.sh metrics <machine> [seq,seq]               headless numeric checks -> out/yard/<machine>_metrics.json
#   yard.sh clip    <machine> <seq>@<cam> [WxH] [frames] [fps]   -> out/yard/<machine>_<seq>_<cam>.mp4
#   yard.sh stills  <machine> "name=seq:frame:cam,..." [WxH]     -> out/yard/<name>.png
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
. "$HERE/../../tools/env.sh"
JOB="${1:?job}"; M="${2:-lasher}"; OUT="$NATIVE/out/yard"; mkdir -p "$OUT"
preflight() {
  # a script that does not parse leaves the engine running with nothing to do: refuse to start instead
  local bad=0
  for f in machines/body/machine_body.gd "machines/$M/${M}_body.gd" machines/yard/yard_seq.gd machines/yard/yard.gd; do
    if ! timeout 120 "$GODOT" --headless --path "$NATIVE" --check-only --script "res://$f" >"$OUT/preflight.log" 2>&1 || grep -qE "SCRIPT ERROR|Parse Error" "$OUT/preflight.log"; then
      grep -E "SCRIPT ERROR|Parse Error" -A1 "$OUT/preflight.log" | head -12; bad=1
    fi
  done
  [ $bad -eq 0 ] || { echo "FAIL: scripts do not parse"; exit 91; }
}
case "$JOB" in
  build)
    python3 "$NATIVE/machines/art/$M.py" 2>&1 | grep -E "^(RAM|STATS|EXPORT|TIME|BUDGET)|Error|assert" ;;
  metrics)
    "$GODOT" --headless --path "$NATIVE" --import >/dev/null 2>&1 || true
    preflight
    LOG="$OUT/${M}_metrics.log"
    set +e
    YARD_MODE=metrics YARD_MACHINE="$M" YARD_SEQ="${3:-}" YARD_OUT="$OUT" timeout 3000 "$GODOT" --headless --path "$NATIVE" --fixed-fps 60 res://machines/yard/yard.tscn >"$LOG" 2>&1
    RC=$?
    set -e
    grep -E "^YARD|SCRIPT ERROR|ERROR|Parse Error" "$LOG" | head -${YARD_LINES:-80} || true
    if grep -qE "SCRIPT ERROR|Parse Error" "$LOG"; then echo "FAIL: script errors (see $LOG)"; exit 90; fi
    exit $RC ;;
  clip)
    SPEC="${3:?seq@cam}"; RES="${4:-1280x720}"; FR="${5:-600}"; FPS="${6:-60}"
    NAME="${M}_${SPEC/@/_}"; D="$OUT/frames_$NAME"; mkdir -p "$D"; rm -f "$D"/*.png
    gd 1800 --headless --import >/dev/null
    preflight
    YARD_MACHINE="$M" YARD_FOG="${YARD_FOG:-0}" gd 43200 --rendering-driver vulkan --resolution "$RES" --fixed-fps 60 --write-movie "$D/f.png" res://machines/yard/yard.tscn -- --clip="$SPEC" --frames="$FR"
    ffmpeg -y -loglevel error -framerate 60 -i "$D/f%08d.png" -r "$FPS" -c:v libx264 -pix_fmt yuv420p -crf "${CRF:-23}" -preset slow -movflags +faststart "$OUT/$NAME.mp4"
    ls -la "$OUT/$NAME.mp4" ;;
  stills)
    RES="${4:-1280x720}"
    gd 1800 --headless --import >/dev/null
    preflight
    YARD_MACHINE="$M" YARD_SHOTS="${3:?shots}" YARD_FOG="${YARD_FOG:-0}" gd 7200 --rendering-driver vulkan --resolution "$RES" --fixed-fps 60 res://machines/yard/yard.tscn -- --stills --out="$OUT" ;;
  *) echo "unknown job $JOB"; exit 2 ;;
esac
