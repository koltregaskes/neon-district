# Gate 2: street corner look sample

Date: 23 December 2026. Scene: `native/scenes/corner.tscn`. Renderer: Godot 4.8 Forward+ on a software Vulkan device (no GPU on the build machine).

## What was captured

| File | What | How |
|---|---|---|
| `gate2_establish_1440p.jpg` | wide view of the corner | `native/tools/capture.sh stills 2560x1440` |
| `gate2_duel_1440p.jpg` | machine and player at gameplay distance | same |
| `gate2_shops_1440p.jpg` | shop fronts from low | same |
| `gate2_edge_1440p.jpg` | deck edge and lower level | same |
| `gate2_street_1440p.jpg` | branch street under the gantry | same |
| `gate2_corner_1440p60.mp4` | ten-second fly-through, 600 frames at 60 fps, of the scene as it stood at the gate (before the darker rework) | `native/tools/capture.sh clip 2560x1440 600` |
| `wip01_*`, `wip02_*` | earlier passes, for the record | 1280x720 previews |

Stills are JPEG re-saves of the PNG captures (quality 80 to 88) to stay under 600 KB.

## Measured

- Scene lint (`native/tools/lint.sh`): 1,128 meshes, 2,904 surfaces, 0 primitive meshes, 0 default materials, 0 untextured surfaces, 0 unknown material names. 6 particle emitters are reported separately as effects.
- Distinct modules and props in frame (counted by the lint from the camera frustum): establish 88, street 64, shops 53, edge 53, duel 28. The duel shot is below the 40 asked for; the other four are above it.
- Distinct modules and props in the scene: 112.
- Frame time: not measured. There is no GPU here, so no frame-time figure exists yet.

## Checklist against the gate

| Asked for | State |
|---|---|
| Real renderer at 2560x1440 | Yes (capture refuses any other renderer) |
| Wet ground with puddle reflections | Partly. The ground is wet and glossy and picks up coloured light. True mirror reflections of signs and characters barely register: screen-space reflection cannot see what is off-screen at this camera angle, and the reflection probe corrupts frames on the software device so it is switched off. |
| Volumetric fog lit by signage | Yes |
| Rain with splashes | Yes, but the splashes read as small specks, not rings |
| 40 or more distinct modules in frame | Yes in four shots, no in the duel shot (28) |
| Layered depth below the walkway | Yes, but thin: the lower level reads as a dark plane with lights rather than a place |
| One machine and the player standing in it | Yes, both in rest pose (not yet animated) |
| Depth of field and a grade | Yes |
| Five stills and a ten-second 60 fps clip | Yes |
| Beside five reference stills | No. The reference hosts are refused by the network proxy; see `native/docs/REFERENCE-BOARD.md` |

## Independent review (two fresh reviewers, neither made the work, neither can pass it)

Both returned REWORK on all five shots.

- First review (720p previews, before the last pass): "a 2015 to 2017 indie or mobile title"; worse than the target in every shot.
- Second review (these 1440p stills): "2016 to 2017"; establish and street nearest the target, shops and edge clearly worse. Main reasons: no real mirror reflections in the wet ground; shelf stock and crates read as coloured cubes; vending machines clip to white; the lower level is a void; stiff character poses; splash specks; no life (people, vehicles, motion).

## Honest answer: what year does this look like?

About 2016 to 2018. It is below the reference board. The lighting, fog, signage and kit hold up; the missing reflections, the thin lower level, the simple small props and the lifeless characters do not.

## Change of approach before any more game is built

1. Reflections: add a planar reflection for the deck (a mirrored camera rendering to a texture, sampled by puddles) so signs and characters mirror in the ground without relying on screen-space data, and test the reflection probe on a real GPU.
2. Small props: stop building them from boxes. Use scanned CC0 props for shelf stock, crates and clutter, and give generated props proper silhouettes.
3. Lower level: build it as a real yard (floor detail, structure under the deck, moving carriers) or frame it out.
4. Characters: pose and animate them with the procedural rig before the next capture; add contact shadows.
5. Emissive discipline: cap emitter brightness so nothing clips; make the splashes rings.
6. Get the scene on a real GPU for one session: frame time, probe test, and a true view of the picture at speed.

## After the gate: the duel shot reworked against measured reference (same day)

The reference stills and the official trailer became reachable after the gate note was written. `native/docs/REFERENCE-BAND.md` holds the measurements; `native/tools/lookcheck.py --band` checks a frame against them.

`duel_dark_1440p_norain.jpg` is the duel shot after the rework (rain switched off for measuring). Measured from the 2560x1440 render scaled to 1280x720:

| Measure | Ours at the gate | Ours now | Trailer gameplay band (10th to 90th percentile) |
|---|---|---|---|
| mean luminance | 0.435 | 0.245 | 0.245 to 0.373 |
| median | not taken | 0.208 | 0.190 to 0.368 |
| 5th percentile | 0.249 | 0.073 | 0.069 to 0.162 |
| 95th percentile | not taken | 0.569 | 0.555 to 0.803 |
| share above 0.8 | not taken | 0.012 | 0.006 to 0.052 |
| share below 0.05 | not taken | 0.020 | 0.000 to 0.000 (fails) |
| edge share | 0.086 | 0.122 | 0.089 to 0.213 |
| saturation in shadows | not taken | 0.729 | 0.188 to 0.541 (fails: too blue) |
| saturation in mid-tones | not taken | 0.434 | 0.259 to 0.462 |
| saturation in highlights | not taken | 0.389 | 0.152 to 0.378 (fails narrowly) |

Beside a trailer gameplay frame at the same size (pair kept off the repository) ours is now in the same family of tone, and still weaker: the surfaces look clean and computer-made, the shadows are too blue, the wet deck lacks the broad pale sheen, the small props (gas bottles, cones, jerrycans) read as toys, the debris is tidy chips where the reference has heaps of wreckage, and nothing is alive or firing. It is a step, not a pass.
