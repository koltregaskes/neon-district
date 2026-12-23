# Kingpost (working title)

An original isometric science-fiction shooter: the working machines of a container port against the people who used to service them. Native PC game, Godot 4.8 Forward+ renderer. The browser prototype elsewhere in this repository is separate and untouched.

## Layout

- `art/` procedural model generators (Blender as a Python module) and the material library
- `game/` runtime code (material loader, capture harness, scene lint, post effects)
- `scenes/` scenes; `scenes/corner.tscn` is the look sample
- `shaders/` the master surface shader (triplanar scan, wear, grime, rain, puddles)
- `tools/` one-command scripts
- `docs/` rights ledger, title proposals, originality note, reference board
- `assets/ext/` downloaded CC0 assets, `assets/gen/` generated assets (neither is committed)

## Commands

| Command | What it does |
|---|---|
| `tools/build_art.sh` | downloads the CC0 assets and regenerates every model, sign and decal |
| `tools/capture.sh stills [WxH] [shot]` | renders the five look stills in the real renderer |
| `tools/capture.sh clip [WxH] [frames]` | renders the fly-through clip at 60 fps |
| `tools/lookdev.sh res://assets/gen/<model>.glb` | six-view sheet of one model |
| `tools/lint.sh` | fails on any primitive mesh, default material or untextured surface |

Captures refuse to run on anything but the Forward+ renderer.
