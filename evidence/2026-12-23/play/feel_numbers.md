# Feel numbers beside the half-speed clips

Same seed and inputs before and after, so the frames line up (dodge at frame 165, lance arm breaks at 301, kill at 474).

| Item | Value | Source |
|---|---|---|
| Input read to first visible response | 0 simulation ticks in 12 of 13 samples; one sample reads minus 1, a probe fault | `gate2_events.json`, key `input_to_picture` |
| Worst case input to state | 1 tick | `tests.json`, `input_latency` |
| Freeze on a part break | 3 ticks | `native/play/data/tuning.json`, `hitstop.part_break` |
| Freeze on a kill | 5 ticks | `hitstop.kill` |
| Longest stacked freeze | 5 ticks (was 8 in the before clips) | `hitstop.max` |
| Freeze and input | presses made during a freeze are kept and act on release | `tests.json`, `input_buffer` |
| Break flash | 2 frames, 0.42 m across (was 3 frames, 0.8 m) | `native/play/view/fx.gd` |
| Hit flash on the part | 2 drawn frames (was 0.09 s of world time, which a freeze stretched) | `native/play/dev/bodies/standin_body.gd` |
| Break light | reach 4 m for 0.08 s (was 11 m for 0.16 s) | `native/play/view/fx.gd` |
| Shake on a part break | trauma 0.32 | `tuning.json`, `trauma.part_break` |
| Shake on a kill | trauma 0.55 | `trauma.kill` |

The after clips and sheets are from the fourth capture. The simulation changed between before and after (freezes
no longer chain), so the same seed plays out differently: after, the dodge is at frame 165, the lance arm breaks at
329 and the kill is at 519.

| Added after the first look | Value | Source |
|---|---|---|
| Gap before another ordinary freeze | 8 ticks; kills, blasts and being hurt always land theirs | `tuning.json`, `hitstop.gap` |
| Longest frozen run under bot fire | 5 ticks | `tests.json`, `freezes_do_not_chain` |
| Most frozen ticks in any one second | 11 of 60 | same |
| Thrown part clear of the body | visible from the break frame, moving through the freeze at half speed | `break_sheet_after.jpg`, frames 329 to 335 |
| Thrown parts on the ground | stay until the body is reused | `kill_sheet_after.jpg` |

Still weak, seen in `break_sheet_after.jpg` frames 337 and 338: the chassis goes white for two frames when it is hit
again. Ordinary hits were cut to one frame after this capture; not yet seen. The lurch on losing a leg is in the code
and I could not pick it out in stills; it needs judging in motion.

Added from the fifth capture (`break_sheet_after.jpg` and `half_speed_break_after.mp4` are now from it):

| Item | Value | Source |
|---|---|---|
| Ordinary hit flash on a part | 1 drawn frame (was 2); seen on the chassis at frame 337 only | `break_sheet_after.jpg` |
| Struck machine trembles while held | 0.07 m side to side, dying away over the hold; picture only, hit shapes still | `tuning.json`, `hitstop.vibrate_m` |
| Camera thrown along the shot as the hold ends | 0.8 | `tuning.json`, `hitstop.release_kick` |
| Camera shake | rotation only (pitch 0.9 degrees, roll 1.1 degrees), no sideways slide | `tuning.json`, `camera.shake_*` |
| Light events on the bus in 400 frames | 48 | `native/out/play/after5/events.json`, `bus_counts` (not committed) |

Still weak: frames 329 and 330 show the whole floor a shade lighter at the break; cause not yet found.
