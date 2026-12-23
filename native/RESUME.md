# Resume note (written 23 December 2026, 17:20 UTC)

## Where this stands

- One street-corner scene (`scenes/corner.tscn`, built in code by `scenes/corner.gd`) renders in the real renderer and has five named shots.
- The gate sample (five 1440p stills and a ten-second clip) was judged below the reference. See `../evidence/2026-12-23/GATE2.md`.
- The duel shot has been reworked against a measured reference band and is inside it on most measures (`docs/REFERENCE-BAND.md`). It is still visibly weaker than the reference. The other four shots have not been re-rendered under the new lighting.

## Next three steps, in order

1. Ground builder and wear pass, proved on a ten-metre square at the play camera: a floor kit (plates, grates, drains, kerbs, trenches with pipes, hatches, bolted panels, rails) laid by rule with variation, then chipped paint, rust runs, grime in recesses, stains and spills over all of it. Target: no flat featureless patch larger than about four times a character's footprint.
2. Duel shot to the band and past it: take the blue out of the shadows (shadow saturation 0.729 against a band of 0.188 to 0.541), lift the last crushed blacks with coloured haze, add broad pale wet sheen, replace toy-like small props (gas bottles, cones, jerrycans) with piled, broken, half-buried wreckage, darken and dirty the two bodies so they are found by light. Then settle the faction colours with pictures (`--faction=b`, `--faction=c`).
3. Carry the look to the other four shots, re-run the lint, capture all five at 1440p with a new clip, and get a fresh critique beside trailer frames.

## How to run each tool (from `native/`)

| Tool | Command | What it proves |
|---|---|---|
| Art build | `./tools/build_art.sh` | every generated asset can be rebuilt from code (not yet run end to end from clean) |
| One kit module | `python3 art/kit.py <module>` then `. tools/env.sh && gd 1800 --headless --import` | a module exports without lint errors |
| Look-dev view | `./tools/lookdev.sh <module>` | one module under neutral light (output path for new modules needs checking) |
| Stills | `./tools/capture.sh stills 2560x1440 [shot]` | frames come from the real renderer |
| Quick preview | `. tools/env.sh && gd 1500 --rendering-driver vulkan --resolution 960x540 --fixed-fps 60 res://scenes/corner.tscn -- --stills --shot=duel --norain --out=$PWD/out/test` | about a minute a frame on a software renderer |
| Clip | `./tools/capture.sh clip 2560x1440 600` | ten seconds at 60 fps; about 100 minutes on a software renderer |
| Scene lint | `./tools/lint.sh` | no primitive mesh, default material or untextured surface; modules in frame per shot |
| Band check | `python3 tools/lookcheck.py --band <still>` | frame sits inside the measured reference band (use the 1440p render, rain off) |
| Measure | `python3 tools/lookcheck.py [--json] <still>...` | luminance, edge share and saturation figures |
| Rights ledger | `python3 tools/make_ledger.py` | every external asset has a source and licence |

Scene switches after `--`: `--shot=<name>`, `--norain`, `--nofog`, `--noglow`, `--nossr`, `--nodof`, `--noshadow`, `--nosky`, `--planar[=amount]`, `--probe`, `--splash`, `--faction=b|c`, `--lint`.

## Unproven

- Frame time: never measured (no graphics card on the build machine).
- Reflection probe and mirror-camera reflection on a real graphics card. The probe corrupts frames on the software renderer; the mirror reflection changes fog brightness there. Both are opt-in.
- Lint has not been re-run since the steel deck, hatch, crane rail, crane leg and grit modules were added.
- The crane leg has only been seen in the corner of one preview.
- The trailer frames used for the band were chosen by one person by eye.
- The faction colour test switch has not been rendered.
