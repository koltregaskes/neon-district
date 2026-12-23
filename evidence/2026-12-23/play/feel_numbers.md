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

Not yet shown in a clip: the muzzle flash and tracer glow were reduced after the pass 1 capture, because the pass 1
sheet still shows a bright patch at the muzzle and at the hit point under sustained fire. Shake decay is in
`tuning.json` under `camera`; it is not restated here because it was not re-measured.
