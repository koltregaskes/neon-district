#!/usr/bin/env bash
# clip.sh <name> <frames> [input] [encounter] [seed]
# Captures a fixed-step 60 fps clip of a deterministic fight at 1280x720 through the movie writer, so slow
# rendering cannot change timing. Output: native/out/play/<name>/{<name>.mp4, frames/, events.json, run.replay}
set -euo pipefail
. "$(dirname "$0")/env.sh"
NAME="${1:?name}"; FRAMES="${2:-600}"; INPUT="${3:-bot:1}"; ENC="${4:-res://play/dev/encounters/toy.encounter.json}"; SEED="${5:-1}"
OUT="$NATIVE/out/play/$NAME"; mkdir -p "$OUT/frames"; rm -f "$OUT"/frames/*.png
play_import
LOG="$OUT/engine.log"
PLAY_INPUT="$INPUT" PLAY_ENCOUNTER="$ENC" PLAY_SEED="$SEED" PLAY_FRAMES="$FRAMES" PLAY_OUT="$OUT" ${PLAY_ENV:-} \
  gdw --resolution "${RES:-1280x720}" --fixed-fps 60 --write-movie "$OUT/frames/f.png" res://play/dev/toy.tscn >"$LOG" 2>&1 || { tail -20 "$LOG"; echo "FAIL: engine"; exit 1; }
grep -E "PLAY finished|SCRIPT ERROR|ERROR" "$LOG" | head -20 || true
if grep -q "SCRIPT ERROR" "$LOG"; then echo "FAIL: script errors"; exit 1; fi
N=$(ls "$OUT/frames" | grep -c png || true)
[ "$N" -ge "$FRAMES" ] || { echo "FAIL: expected $FRAMES frames, got $N"; exit 1; }
ffmpeg -y -loglevel error -framerate 60 -i "$OUT/frames/f%08d.png" -vf "scale=${OUTW:-1280}:-2:flags=lanczos" -c:v libx264 -pix_fmt yuv420p -crf "${CRF:-23}" -preset slow -movflags +faststart "$OUT/$NAME.mp4"
ls -la "$OUT/$NAME.mp4"
