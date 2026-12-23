#!/usr/bin/env python3
"""Fetch the motion capture clips this lane studies into a git-ignored cache.

Source: CMU Graphics Lab Motion Capture Database, BVH conversion by B. Hahne, mirrored at
https://github.com/una-dinosauria/cmu-mocap . Licence text is quoted in native/hero/RIGHTS.md.
Nothing fetched here is committed.
"""
import pathlib
import urllib.request

BASE = "https://raw.githubusercontent.com/una-dinosauria/cmu-mocap/master/"
CLIPS = ["09_01", "35_01", "136_25", "69_50", "141_33", "143_40", "16_55", "77_10"]
OUT = pathlib.Path(__file__).resolve().parent.parent / "cache" / "mocap"


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    items = [("READMEFIRST.txt", "READMEFIRST.txt")]
    items += [("data/%03d/%s.bvh" % (int(c.split("_")[0]), c), c + ".bvh") for c in CLIPS]
    for src, dst in items:
        p = OUT / dst
        if p.exists() and p.stat().st_size > 0:
            continue
        with urllib.request.urlopen(BASE + src, timeout=60) as r:
            p.write_bytes(r.read())
        print("fetched", dst, p.stat().st_size)


if __name__ == "__main__":
    main()
