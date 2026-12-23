#!/usr/bin/env python3
"""Model floor: budgets, material names and placeholder checks on the generated fitter (reads the GLB directly)."""
import json
import pathlib
import struct
import sys

NATIVE = pathlib.Path(__file__).resolve().parents[2]
BUDGET = {"triangles": 80000, "parts": 24, "draw_calls": 110}


def main():
    raw = (NATIVE / "assets/gen/hero_fitter.glb").read_bytes()
    n = struct.unpack("<I", raw[12:16])[0]
    g = json.loads(raw[20:20 + n])
    def names(path):
        m = json.loads(path.read_text()).get("materials", {})
        return set(m.keys()) if isinstance(m, dict) else {x["name"] for x in m}

    known = names(NATIVE / "art/materials.json")
    add = NATIVE / "hero/materials.add.json"
    if add.exists():
        known |= names(add)
    tris = calls = 0
    used = set()
    bad = []
    for m in g["meshes"]:
        for p in m["primitives"]:
            calls += 1
            tris += g["accessors"][p["indices"]]["count"] // 3
            if "material" not in p:
                bad.append("primitive without a material in " + m["name"])
            else:
                used.add(g["materials"][p["material"]]["name"])
    parts = sum(1 for nd in g["nodes"] if "mesh" in nd)
    rig = json.loads((NATIVE / "hero/data/fitter.rig.json").read_text())
    got = {nd["name"] for nd in g["nodes"] if "mesh" in nd}
    res = {"triangles": tris, "parts": parts, "draw_calls": calls, "materials": sorted(used)}
    for k, lim in BUDGET.items():
        if res[k] > lim:
            bad.append("%s %d over budget %d" % (k, res[k], lim))
    for u in sorted(used - known):
        bad.append("material name does not resolve: " + u)
    if got != set(rig["parts"].keys()):
        bad.append("parts differ from rig data: %s" % sorted(got ^ set(rig["parts"].keys())))
    res["problems"] = bad
    print(json.dumps(res, indent=1))
    sys.exit(1 if bad else 0)


if __name__ == "__main__":
    main()
