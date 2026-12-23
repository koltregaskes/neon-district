#!/usr/bin/env bash
# strip.sh <name> <sequence> <camera> <from> <step> <count> [cols] [WxH] [extra user args]
#   A strip of consecutive treadmill frames for stepping through motion.
set -euo pipefail
NAME="$1"; SEQ="$2"; CAM="$3"; FROM="$4"; STEP="$5"; N="$6"; COLS="${7:-6}"; RES="${8:-640x480}"; shift $(( $# < 8 ? $# : 8 ))
S=""; for ((i=0;i<N;i++)); do S="$S,$SEQ@$((FROM+i*STEP))@$CAM"; done
"$(dirname "$0")/shots.sh" "$NAME" "$RES" "$COLS" "${S#,}" "$@"
