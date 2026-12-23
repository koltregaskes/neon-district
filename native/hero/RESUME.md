# Hero lane: where the work stands (paused 23 December 2026, 17:20 UTC)

## State
- The fitter stands, walks, runs, strafes, backpedals, stops, pivots, turns on the spot, dashes, staggers, spawns,
  shuts down and fires three weapons, all through `present(state, events, delta)`.
- Chosen route: a foot planner whose swing arc, stance roll and pelvis curves come from captured motion
  (`data/fitter.gait.json`). Playback and key-pose routes exist in the solver for comparison.
- The body carries its own lights: head lamp, weapon beam, amber pack marker light, faint chest spill.
- The treadmill has a dark, hazy judging stage (`--dark`).
- Last measured floor at this commit: 11,258 frames over ten sequences, all checks pass
  (pose pop 15.1 cm, knee 19.9 to 152.6 degrees, foot slide 20.3 mm in one landing frame, aim error 1.9 degrees).

## Next three steps, in order
1. Run gait above 5.2 m/s. Apply `wip/fast_swing_unproven.patch` (`git apply native/hero/wip/fast_swing_unproven.patch`
   from the repository root). It blends the swing progress curve to a least-jerk curve above 5 m/s and adds the
   6.6 and 9.9 m/s direction sweeps to the gating set. Measure. Before the patch: slide 6.2 mm and 14.6 mm (inside 25),
   pop 21.0 cm at 9.9 m/s (limit 16), 26 cold-start failures. Cause found by trace: the landing foot sheds
   about 3 m of travel in under four frames.
2. Readability in the dark at playing size: the figure is found by its lamps, but the body is dim and the
   weapon barely reads. Wants a rim from the stage, a bolder weapon shape, thicker legs and feet, contact shadow.
3. Gate 2 set: re-render game and close clips with the current model on the dark stage, the three route
   comparison clips (never finished), four final stills, then hit reactions, physical death, idle life, springs.

## How to rerun each tool (from `native/`)
- Everything: `hero/tools/treadmill.sh` (add `clips` for the clips).
- Floor: `godot --headless --path . -s res://hero/tests/measure.gd` (writes `out/hero/measure.json`, about three minutes;
  much slower while a render runs).
- Model check: `python3 hero/tests/model_check.py`.
- Shared body check: `PLAY_BODY=res://hero/body/fitter.body.json godot --headless --path . -s res://play/tools/check_body.gd`.
- Clip: `hero/tools/clip.sh <name> <sequence> <camera> [frames] [WxH] [--dark]` (600 frames take about twelve minutes).
- Stills: `hero/tools/shots.sh <name> <WxH> <cols> "<sequence>@<frame>@<camera>,..." [--dark]`.

## Unproven
- The fast swing patch (the measurement run was stopped unfinished).
- Whether the 26 rad/s turn looks right in a clip at full rate.
- Lamp energies were judged on one dark stage of my own, not on the street corner's lighting.
- Motion data licence terms (see `RIGHTS.md`) await confirmation.

## Review notes received before the pause, not yet acted on (do these first on resume)
- Fast turns are a design matter, not solver tuning: let aim (upper body, head, weapon) snap as fast as the play
  data asks, let the feet follow at a rate legs can manage, and when the two differ by more than about a quarter
  turn play a designed pivot (a quick hop or cross-step, both feet briefly unloaded and re-planted). Measure the
  worst knee and foot jump per frame before and after; show the clip at half speed.
- Rights file: record the exact wording relied on, the address of the page it was read on, the date, which derived
  files come from which capture clips, the acknowledgement the library asks for, and a first line saying the terms
  await confirmation. Keep a plan (with a time estimate) to replace the curves with hand-keyed ones.
- Do not merge a sister branch again; run the shared checker from a second worktree of the play branch.
- Colour: keep the current hue as a candidate only; spend nothing more on paint.
- Then: contact shadows, straight-leg frames, the cutter's own handling, the 26 rad/s turn clip, route comparison clips.
