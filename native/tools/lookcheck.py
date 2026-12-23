#!/usr/bin/env python3
"""Measure a still: luminance mean and 5th percentile, and edge share.
All images are scaled to 1280x720 first. Luminance is Rec.709 on 0..1 display values.
Edge share = fraction of pixels whose Sobel gradient magnitude on luminance exceeds 0.32 (chosen so the figures agree with the review that set the floors, within about 0.02).
Usage: lookcheck.py image [image...] [--floor]   (--floor applies the play-camera floors and exits 1 on failure)
Floors (read-only once written): p5 <= 0.12, 0.30 <= mean <= 0.36, edge share >= 0.24 with rain off."""
import sys
import numpy as np
from PIL import Image

def measure(path):
    im = Image.open(path).convert("RGB").resize((1280, 720), Image.LANCZOS)
    a = np.asarray(im, dtype=np.float32) / 255.0
    y = a[..., 0] * 0.2126 + a[..., 1] * 0.7152 + a[..., 2] * 0.0722
    gx = np.zeros_like(y); gy = np.zeros_like(y)
    gx[1:-1, 1:-1] = (y[:-2, 2:] + 2 * y[1:-1, 2:] + y[2:, 2:]) - (y[:-2, :-2] + 2 * y[1:-1, :-2] + y[2:, :-2])
    gy[1:-1, 1:-1] = (y[2:, :-2] + 2 * y[2:, 1:-1] + y[2:, 2:]) - (y[:-2, :-2] + 2 * y[:-2, 1:-1] + y[:-2, 2:])
    mag = np.hypot(gx, gy)
    mx = a.max(axis=2); mn = a.min(axis=2)
    sat = np.where(mx > 1e-4, (mx - mn) / np.maximum(mx, 1e-4), 0.0)
    def band(lo, hi):
        k = (y >= lo) & (y < hi)
        return float(sat[k].mean()) if k.any() else 0.0
    return dict(mean=float(y.mean()), median=float(np.median(y)), p5=float(np.percentile(y, 5)), p95=float(np.percentile(y, 95)),
                near_black=float((y < 0.03).mean()), dark=float((y < 0.05).mean()), bright=float((y > 0.8).mean()),
                edge=float((mag > 0.32).mean()), sat_shadow=band(0.0, 0.2), sat_mid=band(0.2, 0.6), sat_high=band(0.6, 1.01))

FLOOR = dict(p5_max=0.12, mean_min=0.30, mean_max=0.36, edge_min=0.24)
def band_check(m, band):
    """Compare a measurement with a reference band file (min and max per key). Returns the list of failures."""
    return ["%s=%.3f outside %.3f..%.3f" % (k, m[k], lo, hi) for k, (lo, hi) in band.items() if not (lo <= m[k] <= hi)]

if __name__ == "__main__":
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    bad = False
    import json, os
    bandfile = os.path.join(os.path.dirname(__file__), "..", "docs", "reference_band.json")
    if "--json" in sys.argv:
        print(json.dumps({p.split("/")[-1]: measure(p) for p in args}, indent=1)); sys.exit(0)
    for p in args:
        m = measure(p)
        if "--band" in sys.argv:
            f = band_check(m, json.load(open(bandfile))["play_camera_trailer"])
            print(p.split("/")[-1], "BAND ok" if not f else "BAND FAILED: " + "; ".join(f)); bad |= bool(f); continue
        line = "%s mean=%.3f p5=%.3f near_black=%.3f edge=%.3f" % (p.split("/")[-1], m["mean"], m["p5"], m["near_black"], m["edge"])
        if "--floor" in sys.argv:
            ok = m["p5"] <= FLOOR["p5_max"] and FLOOR["mean_min"] <= m["mean"] <= FLOOR["mean_max"] and m["edge"] >= FLOOR["edge_min"]
            line += "  FLOOR " + ("ok" if ok else "FAILED"); bad |= not ok
        print(line)
    sys.exit(1 if bad else 0)
