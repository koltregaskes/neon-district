# Sourced by the play tools. Finds the engine and the project, and runs windowed captures under a virtual display.
PLAY_TOOLS="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
NATIVE="$(cd "$PLAY_TOOLS/../.." && pwd)"
REPO="$(cd "$NATIVE/.." && pwd)"
GODOT=${GODOT:-$(command -v godot || echo /Applications/Godot.app/Contents/MacOS/Godot)}
export XDG_RUNTIME_DIR=${XDG_RUNTIME_DIR:-/tmp/xdg-run}; mkdir -p "$XDG_RUNTIME_DIR"
# headless: logic only, no renderer
gdh() { "$GODOT" --headless --path "$NATIVE" "$@"; }
# windowed with the real renderer (under Xvfb on a machine with no display)
gdw() {
  local cmd=("$GODOT" --path "$NATIVE" --audio-driver Dummy --rendering-driver vulkan "$@")
  if [ "$(uname)" = "Linux" ] && [ -z "${DISPLAY:-}" ]; then cmd=(xvfb-run -a -s "-screen 0 1280x720x24" "${cmd[@]}"); fi
  timeout "${PLAY_TIMEOUT:-3600}" "${cmd[@]}"
}
# keep the engine from importing captured frames as textures
mkdir -p "$NATIVE/out/play" && touch "$NATIVE/out/play/.gdignore"
play_import() { gdh --import >/dev/null 2>&1 || true; }
