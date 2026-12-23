# Hero lane: the fitter

The player character: model, pose solver, body scene, treadmill and tests.

| Path | What it is |
| --- | --- |
| `art/fitter.py` | Generates the model (`assets/gen/hero_fitter.glb`, not committed) and `data/fitter.rig.json` |
| `body/fitter.tscn`, `fitter_body.gd` | The body. `present(state, events, delta)` once per rendered frame (body contract, version 1) |
| `body/fitter_solver.gd` | The pose solver: pure maths, one world transform per rigid part |
| `body/fitter.body.json` | Size, parts, actions and sockets for the simulation |
| `data/fitter.motion.json` | Tuning: gait, body limits, per-weapon grip and recoil |
| `data/fitter.gait.json` | Gait curves measured from captured motion (see `RIGHTS.md`), built by `tools/build_gait.py` |
| `treadmill/` | Scripted state sequences and a lit scene to film them in |
| `tests/measure.gd`, `tests/floor.json` | Headless numeric checks and their thresholds |
| `tools/treadmill.sh` | One command: build, measure, stills and clips |

```
native/hero/tools/treadmill.sh            # build, measure, stills
native/hero/tools/treadmill.sh clips      # the same, then the ten-second clips (slow on a software renderer)
```

How the motion is made: a foot planner decides where and when each foot lands (cadence and stance time by speed, a flight phase when running), plants each foot in the world so it cannot slide, and moves the swinging foot along an arc measured from captured walking and running. The pelvis follows the captured rise, roll and yaw for the gait and gives way to the planted feet. The weapon is placed first, exactly on the aim line; both hands are fixed to it and the arms are solved back to the shoulders. Recoil is a spring driven by per-weapon data.
