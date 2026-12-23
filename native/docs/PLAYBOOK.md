# Playbook so far: making the look of a dark, dense isometric action game

Written at a pause. It records what was learned building one street corner, so the next pass starts here.

## Order of work (what to do next time)

1. Get the reference pictures and moving footage first, and measure them before placing a light. Write the band down. Everything after is judged against it.
2. Prove the real renderer produces frames on the build machine and build the capture command the same day.
3. Build the ground before anything else. It is most of every frame at the play camera. Floor kit, then wear and dirt, then clutter.
4. Light it last and dark: ambient near black and coloured, haze on and coloured, light only from sources you can point at, one hue per area with one opposing accent.
5. Take one shot at play distance all the way to the band, side by side with a reference frame at the same size, before touching a second shot.
6. Only then spread to other shots, bodies, signage and motion.

The mistake this order corrects: the first pass built a wide establishing view, signage and coloured light first, and left the ground as a clean sheet. The wide view measured close to the reference; the play view was a third too bright with a third of the fine detail.

## Craft words that mattered

- Dark base, small hot lights: median well under the mean, only a few per cent of pixels above 0.8.
- Hazy, not black: in motion almost no pixel is below 0.05; haze lifts the blacks and the haze carries colour.
- Colour lives in light, not paint. Fully tinted paint reads as plastic; let the scanned texture show through and dirty it.
- The floor is built, not painted: plates, grates, drains, rails, hatches, each with its own edge and dirt line.
- Debris in drifts against things, dark and tonal. Even, bright scatter reads as confetti.
- Hard raking light from structure gives graphic shadows and something for bodies to read against.
- Big, medium and small together in every frame.
- Bodies are small (about a tenth of frame height) and found by rim light and their own lamps.
- Rain belongs to the world (seen where it crosses light) or it reads as an overlay.

## Tools built

| Tool | What it proves | Run (from `native/`) |
|---|---|---|
| `tools/capture.sh` | stills and clips come from the real renderer at a stated size | `./tools/capture.sh stills 2560x1440 [shot]` |
| `tools/lint.sh` with `game/lint.gd` | no placeholder mesh, default material or untextured surface; modules in frame | `./tools/lint.sh` |
| `tools/lookcheck.py` | a frame's luminance, edge share and saturation sit inside the reference band | `python3 tools/lookcheck.py --band <still>` |
| `art/lib/hs.py`, `art/kit.py` | hard-surface modules generated from code with baked wear, grime and occlusion | `python3 art/kit.py <module>` |
| `game/mat.gd`, `shaders/master.gdshader` | one master surface (scanned texture, tint, wear, grime, wet response) by material name; unknown names are errors | loaded automatically |
| rule-driven debris and decal scatter in `scenes/corner.gd` | clutter density by rule with a fixed seed | part of the scene |
| `game/planar_reflection.gd` | mirror-camera reflection for one plane (prototype, opt-in) | `--planar` |
| `tools/make_ledger.py`, `tools/fetch_assets.py` | every external asset fetched from a manifest and listed with source and licence | `python3 tools/make_ledger.py` |

## Mistakes and the rules they became

- New modules silently missing from frames because the engine had not imported them. Rule: every capture imports first, and a missing module is a hard failure.
- Lint rejected emissive sign faces as untextured. Rule: a surface needs an albedo or an emission texture.
- Judged brightness by eye and was a third too bright. Rule: measure against the band; the eye then judges what the numbers cannot.
- Chased the edge-share number with a bright uniform scatter. Rule: a measure can be gamed; reject by eye what reads wrong even when the number improves.
- Went too dark and crushed the blacks after "darker". Rule: the band has a lower edge as well as an upper one.
- Measured fine detail on an upscaled preview. Rule: measure the band on the full-size render scaled down.
- Stills used a short warm-up and came out hazier than the steady state. Rule: warm up long enough that still and clip agree (still to fix).
- Pushed a script that did not parse. Rule: run the scene once before every push (wire the lint into a pre-push check).
- A names note listed terms that had not been searched. Rule: list only what was checked.

## The reference band

See `REFERENCE-BAND.md` and `reference_band.json`. Play camera, official trailer, 42 gameplay frames, 10th to 90th percentile at 1280x720: mean luminance 0.245 to 0.373; median 0.190 to 0.368; 5th percentile 0.069 to 0.162; 95th percentile 0.555 to 0.803; share below 0.05 nil; share above 0.8 0.006 to 0.052; edge share 0.089 to 0.213; saturation 0.188 to 0.541 in shadows, 0.259 to 0.462 in mid-tones, 0.152 to 0.378 in highlights.
