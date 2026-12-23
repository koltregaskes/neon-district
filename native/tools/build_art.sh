#!/usr/bin/env bash
# build_art.sh: rebuild every generated asset from source (needs python3 with bpy and Pillow, and the engine).
set -euo pipefail
cd "$(dirname "$0")/.."
python3 tools/fetch_assets.py
python3 tools/make_signs.py
python3 tools/make_grunge.py
python3 art/kit.py > /tmp/kit.log 2>&1 || { grep -E "LINT|Error|Traceback" -A5 /tmp/kit.log; exit 1; }
for c in art/char_*.py art/prop_*.py; do python3 "$c" > /tmp/art.log 2>&1 || { tail -20 /tmp/art.log; exit 1; }; done
python3 tools/make_ledger.py
. tools/env.sh
gd 1800 --headless --import >/dev/null
echo "art built: $(ls assets/gen/*.glb | wc -l) models"
