#!/usr/bin/env python3
"""Fetch CC0 Poly Haven assets by ID and open-licence fonts into the git-ignored cache (native/assets/ext).

Usage: fetch_assets.py            # everything in art/asset_manifest.json
The manifest is the rights ledger source: every ID listed is CC0 (polyhaven.com/license).
"""
import json, os, sys, urllib.request, concurrent.futures as cf
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
EXT = os.path.join(ROOT, "assets", "ext")
MAN = json.load(open(os.path.join(ROOT, "art", "asset_manifest.json")))
UA = {"User-Agent": "asset-fetch/1.0"}

def get(url):
    return urllib.request.urlopen(urllib.request.Request(url, headers=UA), timeout=120).read()

def dl(url, path):
    if os.path.exists(path) and os.path.getsize(path) > 0:
        return
    os.makedirs(os.path.dirname(path), exist_ok=True)
    data = get(url)
    with open(path + ".part", "wb") as f:
        f.write(data)
    os.replace(path + ".part", path)

def texture(tid, res):
    f = json.loads(get(f"https://api.polyhaven.com/files/{tid}"))
    out = os.path.join(EXT, "tex", tid)
    for key, name in (("Diffuse", "albedo"), ("nor_gl", "normal"), ("arm", "arm"), ("Displacement", "height")):
        if key in f and res in f[key] and "jpg" in f[key][res]:
            dl(f[key][res]["jpg"]["url"], os.path.join(out, name + ".jpg"))
    return tid

def model(mid, res):
    f = json.loads(get(f"https://api.polyhaven.com/files/{mid}"))
    g = f["gltf"][res]["gltf"]
    out = os.path.join(EXT, "model", mid)
    dl(g["url"], os.path.join(out, mid + ".gltf"))
    for rel, inc in g.get("include", {}).items():
        dl(inc["url"], os.path.join(out, rel))
    return mid

def hdri(hid, res):
    f = json.loads(get(f"https://api.polyhaven.com/files/{hid}"))
    dl(f["hdri"][res]["hdr"]["url"], os.path.join(EXT, "hdri", hid + ".hdr"))
    return hid

jobs = []
with cf.ThreadPoolExecutor(8) as ex:
    for t in MAN.get("textures", []): jobs.append(ex.submit(texture, t, MAN.get("texture_res", "2k")))
    for m in MAN.get("models", []): jobs.append(ex.submit(model, m, MAN.get("model_res", "2k")))
    for h in MAN.get("hdris", []): jobs.append(ex.submit(hdri, h, MAN.get("hdri_res", "2k")))
    for src, name in MAN.get("fonts", []):
        jobs.append(ex.submit(lambda s=src, n=name: (dl("https://raw.githubusercontent.com/google/fonts/main/" + s, os.path.join(EXT, "fonts", n)), n)[1]))
    bad = 0
    for j in jobs:
        try: print("ok", j.result())
        except Exception as e: bad += 1; print("FAIL", e)
sys.exit(1 if bad else 0)
