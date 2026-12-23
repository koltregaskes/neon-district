#!/usr/bin/env bash
# determinism.sh [out_dir]
# Records the bot on three seeds, then replays each recording in two separate fresh launches of the engine.
# Passes only if both launches reproduce the recorded final state hash for every seed.
set -euo pipefail
. "$(dirname "$0")/env.sh"
OUT="${1:-$NATIVE/out/play/determinism}"; mkdir -p "$OUT"
play_import
PLAY_OUT="$OUT" PLAY_SEEDS="1,2,3" gdh -s res://play/tools/bot_run.gd | grep "^BOT" | tee "$OUT/bot.log"
FAIL=0
: > "$OUT/replay.log"
for s in 1 2 3; do
  A=$(PLAY_REPLAY="$OUT/bot_seed_$s.replay" gdh -s res://play/tools/replay_check.gd | grep "^REPLAY" || true)
  B=$(PLAY_REPLAY="$OUT/bot_seed_$s.replay" gdh -s res://play/tools/replay_check.gd | grep "^REPLAY" || true)
  echo "launch 1: $A" | tee -a "$OUT/replay.log"
  echo "launch 2: $B" | tee -a "$OUT/replay.log"
  HA=$(echo "$A" | sed -n 's/.*hash=\([0-9a-f]*\).*/\1/p'); HB=$(echo "$B" | sed -n 's/.*hash=\([0-9a-f]*\).*/\1/p')
  if [ -z "$HA" ] || [ "$HA" != "$HB" ] || ! echo "$A" | grep -q MATCH || ! echo "$B" | grep -q MATCH; then FAIL=1; fi
done
if [ "$FAIL" = 0 ]; then echo "DETERMINISM PASS: three seeds, two fresh launches each, hashes equal" | tee -a "$OUT/replay.log"; else echo "DETERMINISM FAIL" | tee -a "$OUT/replay.log"; exit 1; fi
