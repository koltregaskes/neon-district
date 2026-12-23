# Hero lane: rights ledger

Everything under `native/hero/` was made in this lane except the item below.

## Motion capture data (flagged for the owner's decision)

| Item | Detail |
| --- | --- |
| What | Eight clips from the CMU Graphics Lab Motion Capture Database, in the BVH conversion by B. Hahne: 09_01 (run), 35_01 (walk), 69_50 (walk sideways and backwards), 141_33 (side step), plus 136_25, 143_40, 16_55 and 77_10 studied but not used |
| Fetched from | https://github.com/una-dinosauria/cmu-mocap (a mirror of the conversion), by `tools/fetch_motion.py`, into `native/hero/cache/` which git ignores |
| Original source | http://mocap.cs.cmu.edu (could not be opened from the build machine: the network proxy answered "connect_rejected, HTTP 403 (this session's network settings don't allow this host)") |
| What is committed | No clip. Only `data/fitter.gait.json` (about 21 KB): one resampled gait cycle each for the run and the walk, and short curves (swing arc, foot roll, pelvis rise, roll and yaw) for run, walk and backward walk. The sideways clip was measured and rejected; the sideways arc is hand written |
| Use | The foot planner reads the curves; the two whole cycles are used only by the comparison routes |

Licence text, quoted from `READMEFIRST.txt` in the mirror (version 1.1, 26 June 2010), section "USAGE RIGHTS":

> CMU places no restrictions on the use of the original dataset, and I (Bruce) place no additional restrictions on the use of this particular BVH conversion.

The same file quotes the CMU site:

> Use this data! This data is free for use in research and commercial projects worldwide. If you publish results obtained using this data, we would appreciate it if you would send the citation to your published paper to jkh+mocap@cs.cmu.edu, and also would add this text to your acknowledgments section: "The data used in this project was obtained from mocap.cs.cmu.edu. The database was created with funding from NSF EIA-0196217."

Open points for the owner:

1. The licence was read from the mirror, not from CMU's own site. It should be confirmed against mocap.cs.cmu.edu before release.
2. If the data is kept, the acknowledgement sentence above belongs in the game's credits.
3. If the data is not wanted, delete `data/fitter.gait.json`, restore hand-written curves in its place and re-run the floor; nothing else depends on it.

## Tools (not shipped)

Godot 4.8 (MIT), Blender 5.3 as the `bpy` module (GPL, used as a tool only), ffmpeg (used to encode evidence clips), NumPy (BSD).
