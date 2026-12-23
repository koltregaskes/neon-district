#!/usr/bin/env python3
"""Generate ground grunge decal textures (tyre tracks, oil stains, tar patches, scuffs). Deterministic."""
import os, random, math
from PIL import Image, ImageDraw, ImageFilter
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "assets", "gen", "grunge"); os.makedirs(OUT, exist_ok=True)
R = random.Random(4242)

def save(img, name):
    img.save(os.path.join(OUT, name + ".png"))

def blobs(n, size, spread, rmin, rmax, a):
    m = Image.new("L", (size, size), 0); d = ImageDraw.Draw(m)
    for _ in range(n):
        x = size / 2 + R.gauss(0, spread); y = size / 2 + R.gauss(0, spread); r = R.uniform(rmin, rmax)
        d.ellipse([x - r, y - r, x + r, y + r], fill=R.randint(int(a * 0.5), a))
    return m

def edge_fade(m, margin):
    w, h = m.size
    f = Image.new("L", (w, h), 0)
    ImageDraw.Draw(f).rectangle([margin, margin, w - margin, h - margin], fill=255)
    f = f.filter(ImageFilter.GaussianBlur(margin * 0.5))
    return Image.composite(m, Image.new("L", (w, h), 0), f)

# oil / coolant stains: dark soft core with a wider faint halo
for i in range(4):
    s = 256
    core = blobs(14, s, 30, 10, 34, 255).filter(ImageFilter.GaussianBlur(7))
    halo = blobs(30, s, 48, 14, 40, 120).filter(ImageFilter.GaussianBlur(14))
    a = Image.eval(Image.blend(halo, core, 0.55), lambda v: min(255, int(v * 1.5)))
    a = edge_fade(a, 26)
    col = [(10, 10, 12), (16, 12, 8), (8, 12, 14), (22, 14, 8)][i]
    img = Image.merge("RGBA", [Image.new("L", (s, s), c) for c in col] + [a])
    save(img, "stain%d" % i)

# tyre tracks: twin bands with tread blocks, fading along the length
for i in range(3):
    w, h = 256, 1024
    a = Image.new("L", (w, h), 0); d = ImageDraw.Draw(a)
    for cx in (64, 192):
        for y in range(0, h, 14):
            k = int(150 * (0.35 + 0.65 * math.sin(math.pi * y / h)) * R.uniform(0.5, 1.0))
            for j in range(4):
                x0 = cx - 34 + j * 18 + (5 if (y // 14) % 2 else 0)
                d.polygon([(x0, y), (x0 + 12, y + 2), (x0 + 12, y + 10), (x0, y + 8)], fill=k)
    a = a.filter(ImageFilter.GaussianBlur(1.6))
    n = Image.effect_noise((w, h), 50).filter(ImageFilter.GaussianBlur(3))
    a = Image.composite(a, Image.new("L", (w, h), 0), Image.eval(n, lambda v: 255 if v > 105 else 60))
    a = edge_fade(a, 20)
    save(Image.merge("RGBA", [Image.new("L", (w, h), 8)] * 3 + [a]), "tyre%d" % i)

# tar repair patches: darker rectangle with ragged sealed edge
for i in range(3):
    s = 512
    a = Image.new("L", (s, s), 0); d = ImageDraw.Draw(a)
    x0, y0, x1, y1 = 60 + R.randint(0, 40), 90 + R.randint(0, 60), 450 - R.randint(0, 40), 420 - R.randint(0, 60)
    d.rectangle([x0, y0, x1, y1], fill=150)
    for _ in range(260):
        t = R.random(); side = R.randint(0, 3)
        x = x0 + (x1 - x0) * t if side < 2 else (x0 if side == 2 else x1)
        y = (y0 if side == 0 else y1) if side < 2 else y0 + (y1 - y0) * t
        r = R.uniform(3, 9); d.ellipse([x - r, y - r, x + r, y + r], fill=235)
    a = a.filter(ImageFilter.GaussianBlur(1.4))
    save(Image.merge("RGBA", [Image.new("L", (s, s), c) for c in (14, 14, 15)] + [a]), "patch%d" % i)

# scuffs and drag marks: bundles of thin pale scratches
for i in range(3):
    s = 512
    a = Image.new("L", (s, s), 0); d = ImageDraw.Draw(a)
    ang = R.uniform(0, math.pi)
    for _ in range(70):
        x = s / 2 + R.gauss(0, 70); y = s / 2 + R.gauss(0, 70); L = R.uniform(40, 190); t = ang + R.gauss(0, 0.07)
        d.line([x - math.cos(t) * L, y - math.sin(t) * L, x + math.cos(t) * L, y + math.sin(t) * L], fill=R.randint(60, 170), width=R.choice([1, 1, 2, 3]))
    a = edge_fade(a.filter(ImageFilter.GaussianBlur(0.8)), 40)
    save(Image.merge("RGBA", [Image.new("L", (s, s), c) for c in (150, 150, 145)] + [a]), "scuff%d" % i)
print("grunge textures", len(os.listdir(OUT)))
