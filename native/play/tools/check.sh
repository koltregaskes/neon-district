#!/usr/bin/env bash
# check.sh [out_dir]
# The whole headless floor in one command: import with no script errors, the test suite, and the replay check
# across fresh launches. Logs land in out_dir. Exit code is non-zero if anything fails.
set -uo pipefail
. "$(dirname "$0")/env.sh"
OUT="${1:-$NATIVE/out/play/check}"; mkdir -p "$OUT"
FAIL=0
gdh --import >"$OUT/import.log" 2>&1
if grep -q "SCRIPT ERROR\|Parse Error" "$OUT/import.log"; then echo "CHECK import: FAIL (script errors)"; grep "SCRIPT ERROR\|Parse Error" "$OUT/import.log" | head; FAIL=1; else echo "CHECK import: ok"; fi
PLAY_OUT="$OUT" gdh -s res://play/tests/run_tests.gd >"$OUT/tests.log" 2>&1 || FAIL=1
grep "^TEST\|^TESTS\|^  - \|FAIL" "$OUT/tests.log"
if grep -q "SCRIPT ERROR" "$OUT/tests.log"; then echo "CHECK tests: FAIL (script errors while testing)"; FAIL=1; fi
"$PLAY_TOOLS/determinism.sh" "$OUT" >"$OUT/determinism.log" 2>&1 || FAIL=1
tail -1 "$OUT/determinism.log"
[ "$FAIL" = 0 ] && echo "CHECK ALL PASS" || { echo "CHECK FAILED"; exit 1; }
