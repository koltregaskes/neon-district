#!/usr/bin/env python3
"""Build native/hero/data/fitter.gait.json from the cached motion capture clips.

Output holds, in leg lengths and degrees:
  cycles: whole gait cycles for direct playback (the retarget route used for comparison)
  shapes: per gait kind, the swing arc (progress, height, pitch over swing time), the stance foot roll
          and the pelvis curves, which the foot planner uses in place of hand-drawn curves.
Signs follow the solver: positive foot pitch is toe down, yaw is towards the actor's left.
"""
import json
import pathlib
import sys

import numpy as np

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from gait_extract import extract  # noqa: E402

HERE = pathlib.Path(__file__).resolve().parent.parent
CACHE = HERE / "cache" / "mocap"
KINDS = {"run": ("09_01", None), "walk": ("35_01", None), "back": ("69_50", None), "side": ("141_33", None)}
NS, NST, NP = 17, 9, 24


def rs(x, n):
    x = np.asarray(x, float)
    return np.interp(np.linspace(0, 1, n), np.linspace(0, 1, len(x)), x)


def periodic(x, n):
    x = np.asarray(x, float)
    xx = np.concatenate([x, x[:1]])
    return np.interp(np.linspace(0, 1, n, endpoint=False), np.linspace(0, 1, len(xx)), xx)


def r3(a):
    return [round(float(v), 4) for v in np.asarray(a).ravel()]


def shape(o):
    n = o["n"]
    c = np.array(o["contact_l"])
    end = int(np.argmin(c)) if not c.all() else n      # first swing sample
    st, sw = slice(0, end), slice(max(end - 1, 0), n)
    rest = o["foot_pitch_rest"]
    pitch = -(np.array(o["foot_pitch_l"]) - rest)
    aw = np.array(o["ank_w_l"])
    # swing: wrap to the next strike, which is the cycle start shifted by one cycle of travel
    travel = np.array([o["vel"][0], 0.0, o["vel"][1]]) * o["period"]
    pts = np.vstack([aw[sw], aw[0] + travel])
    hh = np.concatenate([np.array(o["ank_h_l"])[sw], [o["ank_h_l"][0]]])
    pp = np.concatenate([pitch[sw], [pitch[0]]])
    d = pts[-1] - pts[0]
    d[1] = 0
    dist = np.linalg.norm(d)
    s = (pts - pts[0]) @ d / (dist * dist)
    lat = (pts - pts[0]) @ np.cross([0, 1, 0], d / dist)
    lat -= np.linspace(lat[0], lat[-1], len(lat))
    h = hh - np.linspace(hh[0], hh[-1], len(hh))
    out = {
        "speed": o["speed"], "period": o["period"], "duty": 0.5 * (o["duty_l"] + o["duty_r"]),
        "stride": float(dist), "ankle_stand": o["ankle_stand"],
        "sw_s": r3(rs(s, NS)), "sw_h": r3(rs(h, NS)), "sw_p": r3(rs(pp, NS)), "sw_lat": r3(rs(lat, NS)),
        "sw_peak": float(hh.max() - o["ankle_stand"]),
        "st_p": r3(rs(pitch[st], NST)),
        "st_z0": float(np.array(o["ank_l"])[0, 2]), "st_z1": float(np.array(o["ank_l"])[max(end - 1, 0), 2]),
    }
    # pelvis: height and pitch repeat every step, roll, yaw and sway alternate
    def sym(x):
        x = np.asarray(x, float)
        return 0.5 * (x + np.roll(x, -n // 2))

    def anti(x):
        x = np.asarray(x, float)
        return 0.5 * (x - np.roll(x, -n // 2))

    ph = np.array(o["pelvis_h"]) - o["ankle_stand"]
    out["pel_h"] = r3(periodic(sym(ph)[: n // 2], NP))
    out["pel_pitch"] = r3(periodic(sym(o["pelvis_pitch"])[: n // 2], NP))
    out["pel_roll"] = r3(periodic(anti(o["pelvis_roll"]), NP))
    out["pel_yaw"] = r3(periodic(anti(o["pelvis_yaw"]), NP))
    out["pel_sway"] = r3(periodic(anti(np.array(o["pelvis_off"])[:, 0]), NP))
    out["pel_surge"] = r3(periodic(sym(np.array(o["pelvis_off"])[:, 1])[: n // 2] - np.mean(np.array(o["pelvis_off"])[:, 1]), NP))
    out["chest_yaw"] = r3(periodic(anti(np.array(o["chest_yaw"]) - np.array(o["pelvis_yaw"])), NP))
    out["chest_pitch"] = float(np.mean(o["chest_pitch"]))
    return out


def cycle(o, n=48):
    c = {"speed": o["speed"], "period": o["period"], "ankle_stand": o["ankle_stand"], "n": n,
         "stride": float(np.hypot(*o["vel"]) * o["period"])}
    rest = o["foot_pitch_rest"]
    for k in ("l", "r"):
        a = np.array(o["ank_" + k])
        c["ank_" + k] = [r3(periodic(a[:, j], n)) for j in range(3)]
        c["pitch_" + k] = r3(periodic(-(np.array(o["foot_pitch_" + k]) - rest), n))
        c["yaw_" + k] = r3(periodic(np.array(o["foot_yaw_" + k]), n))
        c["contact_" + k] = [int(v) for v in np.array(o["contact_" + k])[:: o["n"] // n]]
    c["pel_h"] = r3(periodic(np.array(o["pelvis_h"]) - o["ankle_stand"], n))
    off = np.array(o["pelvis_off"])
    c["pel_x"] = r3(periodic(off[:, 0] - off[:, 0].mean(), n))
    c["pel_z"] = r3(periodic(off[:, 1] - off[:, 1].mean(), n))
    for k in ("pitch", "roll", "yaw"):
        c["pel_" + k] = r3(periodic(o["pelvis_" + k], n))
    return c


def main():
    out = {"note": "Derived from the CMU Graphics Lab Motion Capture Database; see native/hero/RIGHTS.md.",
           "shapes": {}, "cycles": {}}
    for kind, (clip, which) in KINDS.items():
        o = extract(str(CACHE / (clip + ".bvh")), which, kind)
        out["shapes"][kind] = shape(o)
        out["shapes"][kind]["clip"] = clip
        if kind in ("run", "walk"):
            out["cycles"][kind] = cycle(o)
            out["cycles"][kind]["clip"] = clip
    p = HERE / "data" / "fitter.gait.json"
    p.write_text(json.dumps(out, separators=(",", ":")) + "\n")
    print("wrote", p, p.stat().st_size, "bytes")
    for k, s in out["shapes"].items():
        print(k, "speed %.2f period %.2f duty %.2f stride %.2f peak %.2f st_z %.2f..%.2f" % (
            s["speed"], s["period"], s["duty"], s["stride"], s["sw_peak"], s["st_z0"], s["st_z1"]))
        print("  sw_s", s["sw_s"]); print("  sw_h", s["sw_h"]); print("  sw_p", s["sw_p"]); print("  st_p", s["st_p"])
        print("  pel_h", s["pel_h"][::2]); print("  pel_roll", s["pel_roll"][::2]); print("  pel_yaw", s["pel_yaw"][::2])


if __name__ == "__main__":
    main()
