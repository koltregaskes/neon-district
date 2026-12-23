#!/usr/bin/env python3
"""Typeset original signage and the decal atlas from open-licence fonts (deterministic).
Outputs assets/gen/signs/<id>.png (emissive art, sRGB) + signs.json, and assets/gen/decals.png + decals.json."""
import os, json, random
from PIL import Image, ImageDraw, ImageFont, ImageFilter, ImageChops
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
F = os.path.join(ROOT, "assets", "ext", "fonts")
OUT = os.path.join(ROOT, "assets", "gen", "signs")
os.makedirs(OUT, exist_ok=True)

def mk(name, size, wght=None):
    f = ImageFont.truetype(os.path.join(F, name + ".ttf"), size)
    if wght is not None:
        try:
            axes = f.get_variation_axes()
            f.set_variation_by_axes([wght if (a.get("name") in (b"Weight", "Weight") or a.get("minimum", 0) >= 100 and a.get("maximum", 0) >= 600) else a.get("default", 100) for a in axes])
        except Exception as e:
            print("font axes", name, e)
    return f

def font(name, size, wght=None):
    return (name, size, wght)

def fit(spec, s, avail):
    name, size, wght = spec
    while True:
        f = mk(name, size, wght)
        w = max(f.getlength(line) for line in s.split("\n"))
        if w <= avail or size < 12:
            return f
        size = int(size * 0.94)

def hexc(h): return tuple(int(h[i:i + 2], 16) for i in (1, 3, 5))

def text_layer(size, items):
    """items: (text, font, xy(anchor mm), colour) -> RGBA layer"""
    im = Image.new("RGBA", size, (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    for it in items:
        kind = it[0]
        if kind == "t":
            _, s, f, xy, col = it[:5]
            f = fit(f, s, min(xy[0], size[0] - xy[0]) * 2 * 0.94)
            d.text(xy, s, font=f, fill=hexc(col) + (255,), anchor=it[5] if len(it) > 5 else "mm")
        elif kind == "r":
            _, box, col, w = it
            d.rounded_rectangle(box, radius=it[3] * 2 if False else 18, outline=hexc(col) + (255,), width=w)
        elif kind == "f":
            _, box, col = it
            d.rectangle(box, fill=hexc(col) + (255,))
        elif kind == "l":
            _, pts, col, w = it
            d.line(pts, fill=hexc(col) + (255,), width=w)
        elif kind == "c":
            _, box, col, w = it
            d.ellipse(box, outline=hexc(col) + (255,), width=w)
    return im

def neon(size, items, bg="#06070a", glow=14, panel=None):
    """Neon tube look: sharp bright core + wide soft halo on a dark backing."""
    base = Image.new("RGB", size, hexc(bg))
    if panel:
        ImageDraw.Draw(base).rectangle([6, 6, size[0] - 7, size[1] - 7], fill=hexc(panel))
    lay = text_layer(size, items)
    halo = lay.filter(ImageFilter.GaussianBlur(glow))
    halo2 = lay.filter(ImageFilter.GaussianBlur(glow * 3))
    out = base.convert("RGBA")
    for h, a in ((halo2, 0.5), (halo, 0.8)):
        h2 = h.copy(); h2.putalpha(h.getchannel("A").point(lambda v: int(v * a)))
        out = Image.alpha_composite(out, h2)
    out = Image.alpha_composite(out, lay)
    # white-hot core
    core = lay.filter(ImageFilter.GaussianBlur(1.2)).getchannel("A").point(lambda v: 255 if v > 200 else 0).filter(ImageFilter.MinFilter(5)).filter(ImageFilter.GaussianBlur(1.5))
    white = Image.new("RGBA", size, (255, 255, 255, 0)); white.putalpha(core.point(lambda v: int(v * 0.55)))
    return Image.alpha_composite(out, white).convert("RGB")

def lightbox(size, items, bg, noise=10, seed=1):
    """Back-lit printed panel: flat colour field, dark or light print, uneven tube lighting, dirt."""
    im = Image.new("RGB", size, hexc(bg)).convert("RGBA")
    im = Image.alpha_composite(im, text_layer(size, items))
    rnd = random.Random(seed)
    # uneven backlight: vertical tube bands
    band = Image.new("L", size, 255); d = ImageDraw.Draw(band)
    n = max(2, size[0] // 220)
    for i in range(n + 1):
        x = int(i * size[0] / n); d.rectangle([x - 10, 0, x + 10, size[1]], fill=205)
    for _ in range(40):
        x, y = rnd.randrange(size[0]), rnd.randrange(size[1]); r = rnd.randrange(6, 40)
        d.ellipse([x - r, y - r, x + r, y + r], fill=rnd.randrange(170, 230))
    band = band.filter(ImageFilter.GaussianBlur(28))
    rgb = ImageChops.multiply(im.convert("RGB"), Image.merge("RGB", (band, band, band)))
    return rgb

S = {}
def save(name, im, w_m, style):
    im.save(os.path.join(OUT, name + ".png"))
    px = [p for p in im.resize((32, 32)).getdata() if max(p) > 90] or [(255, 255, 255)]
    avg = [round(sum(c[i] for c in px) / len(px) / 255, 3) for i in range(3)]
    S[name] = {"w": w_m, "h": round(w_m * im.height / im.width, 3), "style": style, "color": avg}

# --- neon signs (name, physical width m)
save("lowtide", neon((1024, 384), [("t", "LOW TIDE", font("Monoton", 190), (512, 150), "#ff2a9a"), ("t", "BAR  ·  OPEN ALL SHIFTS", font("ChakraMed", 54), (512, 312), "#19e6ff")]), 3.6, "neon")
save("brinespark", neon((1024, 512), [("t", "BRINE", font("TiltNeon", 210), (400, 150), "#ffae26"), ("t", "& SPARK", font("TiltNeon", 170), (600, 340), "#19e6ff"), ("c", [40, 300, 240, 500], "#ff2a1a", 10), ("l", [(80, 400), (200, 400)], "#ff2a1a", 10), ("l", [(100, 360), (120, 440)], "#ff2a1a", 8), ("l", [(160, 360), (180, 440)], "#ff2a1a", 8)]), 3.0, "neon")
save("noodles", neon((384, 1024), [("t", "N", font("Bebas", 210), (192, 110), "#ff2a1a"), ("t", "O", font("Bebas", 210), (192, 280), "#ff2a1a"), ("t", "O", font("Bebas", 210), (192, 450), "#ff2a1a"), ("t", "D", font("Bebas", 210), (192, 620), "#ff2a1a"), ("t", "L", font("Bebas", 210), (192, 790), "#ff2a1a"), ("t", "E", font("Bebas", 210), (192, 960), "#ff2a1a"), ("r", [20, 12, 364, 1012], "#ffae26", 8)]), 0.9, "neon")
save("toolhire", neon((1024, 320), [("t", "PIER 9 TOOL HIRE", font("Audiowide", 96), (512, 120), "#3dff6a"), ("t", "TORQUE · CUT · WELD · 24H", font("ShareMono", 54), (512, 240), "#ffae26")]), 4.2, "neon")
save("pharmacy", neon((512, 512), [("f", [206, 80, 306, 432], "#3dff6a"), ("f", [80, 206, 432, 306], "#3dff6a"), ("r", [30, 30, 482, 482], "#3dff6a", 10)], glow=18), 1.1, "neon")
save("arrow", neon((768, 256), [("l", [(60, 128), (640, 128)], "#19e6ff", 22), ("l", [(560, 50), (700, 128), (560, 206)], "#19e6ff", 22)]), 1.8, "neon")
save("hotel", neon((320, 1024), [("t", c, font("Orbitron", 170, 800), (160, 120 + i * 190), "#b45cff") for i, c in enumerate("BUNKS")] + [("r", [16, 16, 304, 1008], "#19e6ff", 8)]), 0.8, "neon")
# --- lightboxes
save("kestrel", lightbox((1024, 256), [("t", "KESTREL FREIGHT", font("Saira", 120, 800), (540, 118), "#0b1220"), ("f", [30, 60, 110, 196], "#d6321e"), ("t", "BONDED · REEFER · BREAKBULK", font("ShareMono", 40), (540, 210), "#0b1220")], "#e8e2cf", seed=2), 5.0, "box")
save("coldstore", lightbox((1024, 256), [("t", "NORTH MOLE COLD STORE", font("Oswald", 104, 600), (512, 112), "#eaf6ff"), ("t", "−25°C   DOCKS 1—6", font("ShareMono", 48), (512, 208), "#9fd8ff")], "#12507a", seed=3), 5.0, "box")
save("berth", lightbox((512, 512), [("t", "BERTH", font("Saira", 110, 700), (256, 110), "#101010"), ("t", "14", font("Bebas", 330), (256, 320), "#101010")], "#f2b21a", seed=4), 1.6, "box")
save("quay9", lightbox((1024, 320), [("t", "QUAY 9", font("Bebas", 230), (270, 170), "#f4f4f0"), ("t", "SERVICE DECK", font("Saira", 70, 600), (790, 120), "#f4f4f0"), ("t", "FITTERS · RIGGERS · LASH CREW", font("ShareMono", 34), (790, 210), "#f2b21a"), ("l", [(540, 60), (540, 260)], "#f2b21a", 8)], "#16324a", seed=5), 4.6, "box")
save("union", lightbox((768, 384), [("t", "RIGGERS & FITTERS", font("BlackOps", 70), (384, 110), "#f4e9c8"), ("t", "LOCAL 9", font("BlackOps", 130), (384, 240), "#f4e9c8"), ("r", [24, 24, 744, 360], "#f4e9c8", 8)], "#7a1b14", seed=6), 2.6, "box")
save("tea", lightbox((512, 768), [("t", "HALCYON", font("Oswald", 110, 500), (256, 150), "#1b3b2a"), ("t", "TEA", font("Oswald", 250, 700), (256, 400), "#1b3b2a"), ("t", "HOT · SWEET · 2 CR", font("ShareMono", 40), (256, 650), "#1b3b2a"), ("c", [156, 520, 356, 600], "#1b3b2a", 8)], "#d9efc2", seed=7), 1.3, "box")
save("diesel", lightbox((1024, 256), [("t", "OKONJO MARINE DIESEL", font("RajdhaniBold", 110), (512, 105), "#111111"), ("t", "INJECTORS  TURBOS  REBUILDS", font("ShareMono", 44), (512, 205), "#111111")], "#f08a1c", seed=8), 4.6, "box")
save("warn", lightbox((1024, 200), [("t", "AUTONOMOUS PLANT OPERATING  ·  KEEP TO MARKED WALKWAYS", font("Saira", 54, 700), (512, 100), "#101010")], "#f2c21a", seed=9), 4.0, "box")
json.dump(S, open(os.path.join(OUT, "signs.json"), "w"), indent=1)

# --- decal atlas (alpha): markings for containers, deck and machines
A = Image.new("RGBA", (2048, 2048), (0, 0, 0, 0)); d = ImageDraw.Draw(A); D = {}
def cell(name, box): D[name] = [box[0] / 2048, 1 - box[3] / 2048, box[2] / 2048, 1 - box[1] / 2048, (box[2] - box[0]) / (box[3] - box[1])]
rnd = random.Random(11)
codes = ["QSLU 482913 7", "KSTR 207745 2", "NMCS 660318 4", "OKMD 119052 9", "TLLY 000009 1", "HLCN 734406 3"]
for i, c in enumerate(codes):
    y = 20 + i * 110; d.text((20, y), c, font=mk("Saira", 84, 700), fill=(235, 235, 230, 255)); cell("code%d" % i, (10, y, 760, y + 104))
for i, (t, col) in enumerate([("KESTREL", (235, 235, 230)), ("NORTH MOLE", (235, 235, 230)), ("OKONJO", (20, 20, 20)), ("TALLY", (240, 180, 30))]):
    y = 700 + i * 200; d.text((20, y), t, font=mk("Bebas", 190), fill=col + (255,)); cell("logo%d" % i, (10, y, 900, y + 180))
# hazard stripes
for x in range(-200, 1100, 80):
    d.polygon([(940 + x, 20), (980 + x, 20), (900 + x, 140), (860 + x, 140)], fill=(240, 190, 20, 255))
d.rectangle([0, 0, 0, 0]); A.paste((0, 0, 0, 0), (0, 0, 0, 0))
mask = Image.new("L", A.size, 0); ImageDraw.Draw(mask).rectangle([940, 20, 2030, 140], fill=255)
keep = Image.new("L", A.size, 255); ImageDraw.Draw(keep).rectangle([780, 0, 2048, 160], fill=0); ImageDraw.Draw(keep).rectangle([940, 20, 2030, 140], fill=255)
A.putalpha(ImageChops.multiply(A.getchannel("A"), keep)); d = ImageDraw.Draw(A)
cell("hazard", (940, 20, 2030, 140))
# big numerals and arrows for the deck
for i, t in enumerate(["9", "14", "A2", "07"]):
    x = 960 + i * 270; d.text((x, 180), t, font=mk("Bebas", 300), fill=(230, 225, 210, 255)); cell("num%d" % i, (x - 10, 190, x + 250, 450))
d.polygon([(980, 520), (1180, 520), (1180, 480), (1300, 560), (1180, 640), (1180, 600), (980, 600)], fill=(240, 190, 20, 255)); cell("arrow", (970, 470, 1310, 650))
d.text((1340, 500), "NO PLANT ZONE", font=mk("SairaStencil", 92), fill=(235, 60, 40, 255)); cell("noplant", (1330, 490, 2040, 610))
d.text((980, 680), "KEEP CLEAR", font=mk("SairaStencil", 120), fill=(240, 190, 20, 255)); cell("keepclear", (970, 670, 1700, 810))
d.text((980, 840), "WALKWAY", font=mk("SairaStencil", 120), fill=(230, 225, 210, 255)); cell("walkway", (970, 830, 1560, 970))
# warning labels
for i, (t, bg) in enumerate([("CRUSH\nHAZARD", (240, 190, 20)), ("HIGH\nVOLTAGE", (235, 60, 40)), ("HOT\nSURFACE", (240, 120, 20)), ("LIFT\nPOINT", (230, 230, 225)), ("SERVICE\nLOCKOUT", (40, 110, 200)), ("MAX\n32 T", (230, 230, 225))]):
    x = 980 + i * 175; d.rectangle([x, 1010, x + 160, 1170], fill=bg + (255,)); d.rectangle([x + 6, 1016, x + 154, 1164], outline=(15, 15, 15, 255), width=4)
    d.multiline_text((x + 80, 1090), t, font=mk("Saira", 34, 800), fill=(15, 15, 15, 255), anchor="mm", align="center", spacing=2); cell("label%d" % i, (x, 1010, x + 160, 1170))
# unit numbers for machines
for i, t in enumerate(["L4-117", "L4-042", "F-09", "S2-310"]):
    y = 1500 + i * 130; d.text((20, y), t, font=mk("SairaStencil", 110), fill=(20, 20, 20, 255)); cell("unit%d" % i, (10, y, 520, y + 124))
# lane line + dashed line + chevrons
d.rectangle([980, 1220, 2030, 1250], fill=(240, 190, 20, 255)); cell("line", (980, 1218, 2030, 1252))
for x in range(980, 2030, 150): d.rectangle([x, 1290, x + 90, 1320], fill=(230, 225, 210, 255))
cell("dash", (980, 1288, 2030, 1322))
for i in range(6):
    x = 990 + i * 170; d.polygon([(x, 1480), (x + 70, 1380), (x + 140, 1480), (x + 110, 1480), (x + 70, 1425), (x + 30, 1480)], fill=(240, 190, 20, 255))
cell("chevrons", (980, 1370, 2010, 1490))
# wear: scratch the paint so nothing looks freshly printed
wear = Image.effect_noise(A.size, 90).filter(ImageFilter.GaussianBlur(1.3)).point(lambda v: 255 if v > 92 else int(v * 1.6))
streak = Image.effect_noise((A.size[0] // 8, A.size[1]), 80).resize(A.size).point(lambda v: 255 if v > 70 else 150)
A.putalpha(ImageChops.multiply(ImageChops.multiply(A.getchannel("A"), wear), streak))
A.save(os.path.join(ROOT, "assets", "gen", "decals.png"))
json.dump(D, open(os.path.join(ROOT, "assets", "gen", "decals.json"), "w"), indent=1)
print("signs", len(S), "decals", len(D))
