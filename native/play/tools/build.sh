#!/usr/bin/env bash
# build.sh [toy|ship] [platforms...]      default: toy windows macos
# One command: exports release builds, reports size and time for each, and fails if any is over the size
# budget. "ship" also proves the build holds nothing from play/dev/ (today that fails, honestly: the only
# playable scene is still the grey test arena with stand-in bodies).
# Builds land in native/build/, which is never committed.
set -euo pipefail
. "$(dirname "$0")/env.sh"
MODE="${1:-toy}"; shift || true
PLATFORMS=("$@"); [ ${#PLATFORMS[@]} -gt 0 ] || PLATFORMS=(windows macos)
BUDGET_MB="${BUDGET_MB:-250}"
BUILD="$NATIVE/build"; mkdir -p "$BUILD"
REPORT="$BUILD/build_report.txt"; : > "$REPORT"
play_import
PRESETS="$NATIVE/export_presets.cfg"
if [ "$MODE" = ship ]; then
  # same presets with the dev folder left out
  cp "$PRESETS" "$BUILD/presets.backup"
  trap 'cp "$BUILD/presets.backup" "$PRESETS"' EXIT
  sed -i.tmp 's#exclude_filter="play/tests/\*,#exclude_filter="play/dev/*, play/tests/*,#; s#play/dev/\*.json, play/dev/arenas/\*.json, play/dev/bodies/\*.json, play/dev/encounters/\*.json##' "$PRESETS"; rm -f "$PRESETS.tmp"
fi
FAIL=0
for P in "${PLATFORMS[@]}"; do
  case "$P" in
    windows) PRESET="Windows"; OUT="$BUILD/windows/Slackwater.exe" ;;
    linux)   PRESET="Linux";   OUT="$BUILD/linux/Slackwater.x86_64" ;;
    macos)   PRESET="macOS";   OUT="$BUILD/macos/Slackwater.zip" ;;
    *) echo "unknown platform $P"; exit 2 ;;
  esac
  rm -rf "$(dirname "$OUT")"; mkdir -p "$(dirname "$OUT")"
  T0=$(date +%s)
  LOG="$BUILD/export_$P.log"
  if ! gdh --export-release "$PRESET" "$OUT" >"$LOG" 2>&1 || [ ! -s "$OUT" ]; then
    echo "BUILD $P FAIL: export did not produce $OUT (see $LOG)" | tee -a "$REPORT"; grep -E "ERROR" "$LOG" | head -8 | tee -a "$REPORT"; FAIL=1; continue
  fi
  # the build opens on the play lane's entry scene; the project file keeps its own main scene
  printf '[application]\n\nrun/main_scene="res://play/main.tscn"\n' > "$(dirname "$OUT")/override.cfg"
  T1=$(date +%s)
  KB=$(du -sk "$(dirname "$OUT")" | cut -f1); MB=$(( (KB + 1023) / 1024 ))
  LINE="BUILD $P mode=$MODE size=${MB}MB budget=${BUDGET_MB}MB time=$((T1 - T0))s"
  if [ "$MB" -gt "$BUDGET_MB" ]; then LINE="$LINE FAIL: over the size budget"; FAIL=1; fi
  if grep -a -q "SCRIPT ERROR\|Parse Error" "$LOG"; then LINE="$LINE FAIL: script errors during export"; FAIL=1; fi
  DEVHITS=$(grep -a -c "play/dev/" "$OUT" || true)
  if [ "$P" = macos ]; then DEVHITS=$(unzip -p "$OUT" '*.pck' 2>/dev/null | grep -a -c "play/dev/" || true); fi
  if [ "$MODE" = ship ]; then
    if [ "$DEVHITS" != 0 ]; then LINE="$LINE FAIL: $DEVHITS references to play/dev/ inside a shipping build"; FAIL=1; else LINE="$LINE dev-free"; fi
  else
    LINE="$LINE (toy build: holds the dev arena and stand-in bodies, $DEVHITS dev references, not for shipping)"
  fi
  echo "$LINE" | tee -a "$REPORT"
done
[ "$FAIL" = 0 ] && echo "BUILD OK" | tee -a "$REPORT" || { echo "BUILD FAILED" | tee -a "$REPORT"; exit 1; }
