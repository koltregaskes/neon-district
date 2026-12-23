# Playbook so far: making a game body of this kind

A body here is a tree of rigid parts posed every frame by pure maths from one state dictionary.

## Order of work
1. Write the measuring script and the thresholds first; never loosen them afterwards.
2. Build a treadmill: scripted state sequences, fixed ground marks every two metres, a game camera, a side
   camera and a close camera. One command runs model, checks, stills and clips.
3. Get a rough whole body moving end to end (stand, walk, aim) before polishing anything.
4. Feet first: world-locked stance, a clock per foot, swing arcs taken from captured motion. Pelvis follows the feet.
5. Then the weapon: place the weapon on the aim line first, fix both hands to it, solve the arms last.
6. Then actions as pure functions of action, phase and progress, so any phase length from half to double works.
7. Only then looks: values, own lights, silhouette at about 60 pixels, judged on a dark hazy stage.
8. After every unit: measure, look at frames side by side, commit with a resume note.

## Craft words that mattered
Foot locking and plant/unplant hysteresis; stance and swing; duty factor; heel strike, roll, toe-off; pelvis sink;
two-bone analytic IK and pole (swivel) direction; soft stop short of full extension; least-jerk (quintic) curves;
inertial blending; cold start; second difference as a pop measure; three-value read; rim light; contact shadow.

## Tools built, what each proves, how to run (from `native/`)
- `hero/tests/measure.gd` with `hero/tests/floor.json`: from output transforms alone, proves foot slide, penetration,
  float, joint gaps, knee and elbow limits, pops, aim error, both hands on the weapon, cold starts from any frame,
  determinism and solve cost. `godot --headless --path . -s res://hero/tests/measure.gd`
- `hero/tests/model_check.py`: triangle, part and draw-call budgets, material names resolve, parts match the rig data.
- `hero/treadmill/sequences.gd`: the coverage sets (directions at each speed, starts and stops, pivots, turns on the
  spot, actions, a ten-second review).
- `hero/tools/clip.sh`, `shots.sh`, `strip.sh`: clips, tiled stills and 60 pixel strips through the real renderer.
- `hero/tools/fetch_motion.py`, `gait_extract.py`, `build_gait.py`, `bvh.py`: fetch captured motion and reduce it to a
  small table of curves; only the table is committed.
- Trace scripts (print per-frame foot state around a fault): how every root cause below was found.

## Mistakes and the rules they became
- A foot cold-started in mid swing had no landing target. Rule: every state must be rebuildable from one frame;
  the cold-start check replays every sequence from many frames.
- A 180 degree turn flipped the swing foot the wrong way round when its target crossed half a turn.
  Rule: carry a signed span for anything angular that can pass 180 degrees; never re-wrap mid motion.
- The nearer foot stepped twice while the other stayed backwards. Rule: the worst foot steps next.
- A knee direction blend that switched branch popped the knee. Rule: blends must be continuous in their inputs.
- A dash at 25 m/s tore the legs because locked feet could not keep up. Rule: above a speed the gait cannot
  honestly serve, change mode on purpose and say so in the data.
- A hard reach clamp snaps the knee straight. Rule: stop short of full extension (here 98.5 per cent).
- Tuning numbers against a fault three times without a trace wasted an hour. Rule: restore, trace, find the
  cause, then change one thing.
- Parts added after the part was closed doubled the part count. Rule: the model check compares parts with the rig.
- Bright paint read as a toy. Rule: dark worn suit, found by its own lamps and rim light; judge on a dark stage.
- A render and a measurement run together take three times as long. Rule: do not overlap them near a deadline.
- Clock estimates drifted. Rule: read the clock, do not estimate it.

## Measured floor (thresholds in `hero/tests/floor.json`)
Foot slide 25 mm a frame, penetration 1 mm, float 2 mm, no airborne frames below 2 m/s, joint and hand gaps 0.5 mm,
aim error 2 degrees, knee 5 to 155 degrees, elbow 20 to 150, wrist 110, torso twist 72, pose pop 16 cm,
solve 400 microseconds, cold-start failures 0, not-a-number values 0, deterministic.
Current: all pass over 11,258 frames; pop 15.1 cm, slide 20.3 mm, aim 1.9 degrees, solve about 95 microseconds.
