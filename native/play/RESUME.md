# Resume note (paused 23 December 2026, about 17:15 UTC)

## Where this is
Step 1 of 5 (the toy: one fitter against three lashers in a grey test arena) plays, wins and loses, and is
covered by 22 tests, a three-seed bot and a replay check. Step 2 (three machine roles, an encounter with
pacing) has not started. Bodies are stand-ins under `dev/bodies/`; the real ones come from the body makers.
The lasher is a heavy that walks at 3.2 and charges at 16 (role A in `data/machines/lasher.machine.json`).

## Next three steps, in order
1. Build a dark, hazy test arena under `dev/` and judge flashes, tracers and warnings at playing size in it.
   Find why the floor goes a shade lighter for two frames at a part break (`break_sheet_after.jpg`, 329 to 330).
2. Split feet facing (limited to `turning.feet_turn_rate`) from aim in `view/game.gd`; set `split_in_view` true;
   send the canonical player action names to the fitter body.
3. Step 2: two more machine roles and an encounter script with build-up, peak and rest; keep the attack
   token count checked every tick.

## How to rerun each tool (from `native/play`, after `source tools/env.sh`)
- Everything: `tools/check.sh` (import, tests, replay on three seeds in two fresh launches).
- Tests only: `godot --headless --path .. -s res://play/tests/run_tests.gd` (`PLAY_ONLY=<name>` for one).
- Bot: `PLAY_SEEDS=1,2,3 PLAY_SKILL=0.5 godot --headless --path .. -s res://play/tools/bot_run.gd`.
- Sim benchmark: `godot --headless --path .. -s res://play/tools/bench.gd`.
- Body checker: `PLAY_BODY=<id.body.json> [PLAY_DATA=..] [PLAY_SCENE=<body scene>] godot --headless --path .. -s res://play/tools/check_body.gd`.
- Capture: `PLAY_TIMEOUT=900 tools/clip.sh <name> <frames> bot:11:0.5 res://play/dev/encounters/toy.encounter.json 11`
  (frames land in `native/out/play/<name>`, never committed); `tools/sheet.py` makes a contact sheet.
- Other lasher role for a recording: prefix `PLAY_GAIT=B`.
- Build: `tools/build.sh toy windows linux`.

## Unproven
- Windows build has never been started (the Windows layer here aborts on any program). macOS build not attempted.
- All render timings: this machine draws in software, so no frame-time number from it means anything.
- Benchmark is not a true worst case (few projectiles, some stuck actors). No soak run yet.
- Foot slide limit (25 mm) is a starting point; not measured on the real bodies.
- The lurch on losing a leg is in code but not confirmed in motion. Feel has not been judged by a person.
- Input-to-picture probe gave one reading of -1 in 13; probe fault not found.
- Shell (start, pause, settings, rebinding screen) not built.
