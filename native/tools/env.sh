# Sourced by the tools: locates the engine and a display for the real renderer.
export XDG_RUNTIME_DIR=${XDG_RUNTIME_DIR:-/tmp/xdg-run}; mkdir -p "$XDG_RUNTIME_DIR"
GODOT=${GODOT:-$(command -v godot || echo /Applications/Godot.app/Contents/MacOS/Godot)}
NATIVE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# gd <timeout-seconds> <engine args...>
# Runs the engine with the real renderer. On Linux without a display it runs under Xvfb with whatever
# Vulkan device exists (a software device in a container, a GPU on a workstation). Any script error fails the run.
gd() {
  local t="$1"; shift; local log; log=$(mktemp)
  local cmd=("$GODOT" --path "$NATIVE" --audio-driver Dummy "$@")
  if [ "$(uname)" = "Linux" ] && [ -z "${DISPLAY:-}" ]; then cmd=(xvfb-run -a -s "-screen 0 2560x1440x24" "${cmd[@]}"); fi
  local rc=0; timeout "$t" "${cmd[@]}" >"$log" 2>&1 || rc=$?
  grep -vE "^$|ALSA|audio_driver|init_output_device|dummy driver" "$log" | grep -E "CAPTURE|CORNER|ERROR|WARNING|BENCH|BOT|LINT|Movie|frames at|render time" || true
  if grep -qE "SCRIPT ERROR|Parse Error|Failed to load script|missing kit module" "$log"; then echo "FAIL: script errors (log $log)"; return 90; fi
  if [ $rc -ne 0 ]; then echo "FAIL: engine exit $rc (log $log)"; return $rc; fi
  rm -f "$log"
}
