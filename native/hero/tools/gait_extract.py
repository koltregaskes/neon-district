"""Extract one normalised gait cycle from a BVH clip.

Lengths are in leg lengths (hip joint to ankle), angles in degrees, phase 0 is a
left foot strike. Frame of reference is the facing frame of the pelvis averaged
over the cycle: x right, y up, z forward.
"""
import json
import sys

import numpy as np

from bvh import Bvh

N = 96


def smooth(x, k):
    if k < 2:
        return x
    w = np.hanning(k + 2)[1:-1]
    w /= w.sum()
    pad = np.pad(x, [(k, k)] + [(0, 0)] * (x.ndim - 1), mode="edge")
    out = np.apply_along_axis(lambda c: np.convolve(c, w, mode="same"), 0, pad)
    return out[k:-k]


def contacts(b, side, leg):
    a = b.p(side + "Foot")
    t = b.p(side + "ToeBase")
    low = np.minimum(a[:, 1], t[:, 1])
    spd = np.minimum(np.linalg.norm(np.gradient(a[:, [0, 2]], b.dt, axis=0), axis=1),
                     np.linalg.norm(np.gradient(t[:, [0, 2]], b.dt, axis=0), axis=1))
    ground = np.percentile(low, 2)
    c = (low - ground < 0.07 * leg) & (smooth(spd, 5) < 1.1 * leg)
    return c


def runs(c):
    out, s = [], None
    for i, v in enumerate(c):
        if v and s is None:
            s = i
        if not v and s is not None:
            out.append((s, i))
            s = None
    return [(s, e) for s, e in out if e - s >= 4]


def resample(x, f0, f1):
    src = np.arange(f0, f1 + 1)
    dst = np.linspace(f0, f1, N, endpoint=False)
    if x.ndim == 1:
        return np.interp(dst, src, x[f0:f1 + 1])
    return np.stack([np.interp(dst, src, x[f0:f1 + 1, k]) for k in range(x.shape[1])], -1)


def extract(path, which=None, name=""):
    b = Bvh(path)
    li, ri = b.names.index("LeftLeg"), b.names.index("LeftFoot")
    leg = np.linalg.norm(b.offset[li]) + np.linalg.norm(b.offset[ri])
    cl, cr = contacts(b, "Left", leg), contacts(b, "Right", leg)
    rl, rr = runs(cl), runs(cr)
    strikes = [s for s, _ in rl]
    cyc = [(strikes[i], strikes[i + 1]) for i in range(len(strikes) - 1)]
    if not cyc:
        raise SystemExit("no cycle in " + path)
    if which is None:
        which = len(cyc) // 2
    f0, f1 = cyc[which]
    hips = b.p("Hips")
    hl, hr = b.p("LeftUpLeg"), b.p("RightUpLeg")
    mid = 0.5 * (hl + hr)
    R = b.r("Hips")
    fz = R[f0:f1, :, 2].mean(0)
    fz[1] = 0
    fz /= np.linalg.norm(fz)
    fx = np.cross([0, 1, 0], fz)
    F = np.stack([fx, [0, 1, 0], fz])  # world -> facing frame rows
    ground = min(np.percentile(np.minimum(b.p("LeftFoot")[:, 1], b.p("LeftToeBase")[:, 1]), 2),
                 np.percentile(np.minimum(b.p("RightFoot")[:, 1], b.p("RightToeBase")[:, 1]), 2))
    stand_ank = np.median(b.p("LeftFoot")[cl, 1]) - ground
    T = (f1 - f0) * b.dt
    travel = (mid[f1] - mid[f0]) @ F.T / leg
    vel = travel / T
    out = {"name": name, "source": path.split("/")[-1], "period": T, "vel": [vel[0], vel[2]],
           "speed": float(np.hypot(vel[0], vel[2])), "ankle_stand": float(stand_ank / leg), "n": N}
    ph = np.linspace(0, 1, N, endpoint=False)
    # pelvis
    mrel = (mid - mid[f0]) @ F.T / leg
    mrel_c = resample(mrel, f0, f1)
    drift = np.outer(ph, travel)
    out["pelvis_off"] = (mrel_c - drift)[:, [0, 2]].tolist()  # oscillation about mean travel
    out["pelvis_h"] = (resample(mid[:, 1], f0, f1) - ground).__truediv__(leg).tolist()
    Rl = np.einsum("ij,fjk->fik", F, R)  # pelvis rotation in facing frame
    fwd, up, right = Rl[:, :, 2], Rl[:, :, 1], Rl[:, :, 0]
    out["pelvis_yaw"] = np.degrees(resample(np.arctan2(fwd[:, 0], fwd[:, 2]), f0, f1)).tolist()
    out["pelvis_pitch"] = np.degrees(resample(np.arcsin(np.clip(-fwd[:, 1], -1, 1)), f0, f1)).tolist()
    out["pelvis_roll"] = np.degrees(resample(np.arcsin(np.clip(right[:, 1], -1, 1)), f0, f1)).tolist()
    ch = np.einsum("ij,fjk->fik", F, b.r("Spine1"))
    out["chest_yaw"] = np.degrees(resample(np.arctan2(ch[:, 0, 2], ch[:, 2, 2]), f0, f1)).tolist()
    out["chest_pitch"] = np.degrees(resample(np.arcsin(np.clip(-ch[:, 1, 2], -1, 1)), f0, f1)).tolist()
    out["chest_roll"] = np.degrees(resample(np.arcsin(np.clip(ch[:, 1, 0], -1, 1)), f0, f1)).tolist()
    for side, key, hip, c in (("Left", "l", hl, cl), ("Right", "r", hr, cr)):
        a, t = b.p(side + "Foot"), b.p(side + "ToeBase")
        k = b.p(side + "Leg")
        rel = (a - hip) @ F.T / leg
        out["ank_" + key] = resample(rel, f0, f1).tolist()  # ankle relative to own hip joint
        out["knee_" + key] = resample((k - hip) @ F.T / leg, f0, f1).tolist()
        out["ank_h_" + key] = ((resample(a[:, 1], f0, f1) - ground) / leg).tolist()
        d = (t - a) @ F.T
        out["foot_pitch_" + key] = np.degrees(resample(np.arctan2(d[:, 1], np.hypot(d[:, 0], d[:, 2])), f0, f1)).tolist()
        out["foot_yaw_" + key] = np.degrees(resample(np.arctan2(d[:, 0], d[:, 2]), f0, f1)).tolist()
        out["contact_" + key] = [bool(c[int(round(f0 + p * (f1 - f0)))]) for p in ph]
        awf = (a - mid[f0]) @ F.T / leg
        out["ank_w_" + key] = resample(awf, f0, f1).tolist()  # ankle in the fixed facing frame
    rest_pitch = np.median(np.array(out["foot_pitch_l"])[np.array(out["contact_l"])])
    out["foot_pitch_rest"] = float(rest_pitch)
    out["duty_l"] = float(np.mean(out["contact_l"]))
    out["duty_r"] = float(np.mean(out["contact_r"]))
    out["cycles"] = len(cyc)
    return out


if __name__ == "__main__":
    o = extract(sys.argv[1], int(sys.argv[2]) if len(sys.argv) > 2 else None)
    json.dump(o, sys.stdout)
