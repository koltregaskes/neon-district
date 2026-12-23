#!/usr/bin/env bash
# treadmill.sh [clips]
#   One command: build the model and gait table, run the numeric floor, render stills, and (with "clips")
#   the Gate clips. Output goes to native/out/hero (not committed). Deterministic: same inputs, same poses.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; NATIVE="$(cd "$HERE/../.." && pwd)"
. "$NATIVE/tools/env.sh"
python3 "$HERE/../art/fitter.py"
if [ -d "$HERE/../cache/mocap" ] || python3 "$HERE/fetch_motion.py"; then python3 "$HERE/build_gait.py" >/dev/null; fi
gd 600 --headless --import >/dev/null
python3 "$HERE/../tests/model_check.py" >/dev/null
( cd "$NATIVE" && godot --headless --path . -s res://hero/tests/measure.gd )
"$HERE/shots.sh" stills 1280x720 2 "gate2@96@game,gate2@96@close,gate2@236@close,gate2@470@close"
"$HERE/strip.sh" run_strip routes sidec 100 3 12 6 640x480 --plain
if [ "${1:-}" = clips ]; then
  "$HERE/clip.sh" gate2_game gate2 game 600
  "$HERE/clip.sh" gate2_close gate2 close 600
  for r in plan clip keys; do SCALE=854:480 "$HERE/clip.sh" "routes_$r" routes sidec 470 854x480 --route="$r"; done
fi
