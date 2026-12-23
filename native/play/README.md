# Play lane

The playable core: a fixed 60 Hz simulation, the view that draws it, the tools that prove it.

## Layout

- `sim/` the simulation. Pure code, no engine clock, no engine randomness, no scene. Deterministic.
- `view/` camera, effects, heads-up display, input, and the game loop that steps the simulation and tells
  each body what to show.
- `data/` every number: `tuning.json` (feel and balance), `roster.json` (which body and data each actor uses),
  `machines/` (what each part does and how each attack hurts).
- `dev/` test arenas, stand-in bodies, test encounters, rendered tests. Nothing in here ships.
- `tests/` the headless test suite. `tools/` scripts. `docs/` the reference board.

## Run

All tools take their settings from environment variables, never from command-line arguments.

| Command | What it does |
|---|---|
| `tools/check.sh` | Import, the whole headless test suite, and the replay check across fresh launches |
| `tools/determinism.sh` | Bot on three seeds, each recording replayed in two fresh launches, hashes compared |
| `tools/clip.sh <name> <frames> [bot:<seed>] [encounter] [seed]` | Fixed-step 60 fps clip plus frames, events and a replay under `native/out/play/<name>/` |
| `tools/sheet.py <frames> <out.jpg> <frame>` | Contact sheet of the frames around one moment |
| `tools/check_body.gd` | Does a body file plug into the play data: names, required keys, phase lengths (see below) |
| `tools/bench.gd` | Worst-case crowd, simulation tick times, average and 99th percentile |
| `tools/build.sh [toy\|ship] [windows macos linux]` | Release builds with size and time, failing over the size budget |

### Checking a body file without merging this branch

From any checkout, add this branch as a second worktree and point the checker at your file (absolute path):

    git fetch origin native/play && git worktree add ../play-check origin/native/play
    PLAY_BODY=/abs/path/to/<id>.body.json godot --headless --path ../play-check/native -s res://play/tools/check_body.gd

To measure foot slide as well, add `PLAY_SCENE=/abs/path/to/<body>.tscn` and list the ground-contact sockets under `feet` in the
body file; each must be a node of that name in the scene. Gaits go under `gaits` (`{name: {max_speed, turn_rate, min_speed}}`).
The limit is `PLAY_SLIDE_MM`, 25 by default until agreed from measurements.

The first run in a new worktree needs `godot --headless --path ../play-check/native --import` once. Exit code 0 is a pass.

Play it from the editor by running `play/dev/toy.tscn`.

Controls: move with WASD or the left stick, aim with the mouse or the right stick, fire with the left button
or right trigger, alternate fire with the right button or left trigger, dodge with Space or A, vent heat with
R or X, weapons on 1 2 3 or Y.

## Rules the code keeps

- The simulation steps on input frames of six integers. The same seed and the same inputs give the same
  state hash, in one process or across launches.
- Freeze frames live inside the simulation, so they replay exactly. Presses made during a freeze are kept.
- Every sound and effect cue leaves on one bus (`view/bus.gd`) as name, position, intensity.
- Bodies follow the body contract: the game calls `present(state, events, delta)` once a rendered frame and
  the body only shows what it is told.
- The damage zone of an attack is the zone that was drawn while it wound up.

## Light events

Every shot, hit, part break, kill and blast also sends a `light` event on the bus so the scene can be lit by the
fight: `pos` is where, `intensity` is relative brightness (a rivet shot is about 0.7, a blast 4), `part` names the
kind (`muzzle`, `spark`, `blast`) and `detail` is how long it lasts in milliseconds. The rig's own lights in
`view/fx.gd` are a stand-in for whatever renders these in the shipped scene.
