#!/usr/bin/env bash
# lint.sh: fails if any shipped scene has a primitive mesh, default material or untextured surface.
set -euo pipefail
. "$(dirname "$0")/env.sh"
gd 900 --headless --import >/dev/null
out=$(gd 900 --rendering-driver vulkan --resolution 320x180 res://scenes/corner.tscn -- --lint) || { echo "$out"; exit 1; }
echo "$out" | grep LINT
