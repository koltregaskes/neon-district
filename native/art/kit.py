"""Environment kit for the port district: every module is exported as its own GLB.
Run: python3 art/kit.py [name ...]   (no names = everything)"""
import sys, os, json, math, random
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "lib"))
import hs
DEC = json.load(open(os.path.join(hs.GEN, "decals.json")))
SIGNS = json.load(open(os.path.join(hs.GEN, "signs", "signs.json")))
MODULES = {}
def module(fn):
    MODULES[fn.__name__] = fn
    return fn

def dec(name, h, loc, rot, w=None):
    r = DEC[name]
    return hs.decal(r[:4], (w or h * r[4], h), loc, rot)

def corr(length, height, depth=0.036, period=0.278, thick=0.006, material="container_green"):
    """Corrugated sheet: x = length, extruded 'height' along local Y, ridges towards +Z."""
    pts = []
    n = max(1, round(length / period))
    p = length / n
    for i in range(n):
        x = -length / 2 + i * p
        pts += [(x, 0), (x + p * 0.12, depth), (x + p * 0.5, depth), (x + p * 0.62, 0)]
    pts += [(length / 2, 0), (length / 2, -thick), (-length / 2, -thick)]
    return hs.prism([(x, z) for x, z in reversed(pts)], height, material=material)

def place(o, loc=(0, 0, 0), rot=(0, 0, 0)):
    from mathutils import Matrix, Vector, Euler
    o.data.transform(Matrix.LocRotScale(Vector(loc), Euler([math.radians(a) for a in rot]), Vector((1, 1, 1))))
    return o

def ibeam(length, h=0.3, w=0.18, t=0.014, material="steel_dark", loc=(0, 0, 0), rot=(0, 0, 0)):
    """I-section along local Y."""
    a, b = w / 2, h / 2
    prof = [(-a, -b), (a, -b), (a, -b + t), (t / 2, -b + t), (t / 2, b - t), (a, b - t), (a, b), (-a, b), (-a, b - t), (-t / 2, b - t), (-t / 2, -b + t), (-a, -b + t)]
    return hs.prism(prof, length, loc, rot, material=material)

def flange(r, loc, axis_rot=(0, 0, 0), material="steel_bare"):
    f = hs.cyl(r * 1.45, 0.05, loc, axis_rot, segs=20, material=material)
    return f

# ------------------------------------------------------------------ containers
def container(mat_name, code=0, logo=0, L=6.06, W=2.44, H=2.59):
    m = mat_name
    P = []
    post = 0.16
    for sx in (-1, 1):
        for sy in (-1, 1):
            P.append(hs.box((post, post, H), (sx * (L - post) / 2, sy * (W - post) / 2, H / 2), material=m))
            for z in (0.06, H - 0.06):
                c = hs.box((0.19, 0.18, 0.12), (sx * (L - 0.19) / 2, sy * (W - 0.18) / 2, z), material="steel_dark")
                hs.groove(c, (0.3, 0.07, 0.05), (sx * (L - 0.19) / 2, sy * (W - 0.18) / 2 + sy * 0.09, z), material="steel_dark")
                P.append(c)
    for sy in (-1, 1):
        for z, hh in ((0.08, 0.16), (H - 0.06, 0.12)):
            P.append(hs.box((L - 2 * post, 0.08, hh), (0, sy * (W - 0.08) / 2, z), material=m))
        side = corr(L - 2 * post, H - 0.28, material=m)
        P.append(place(side, (0, sy * (W / 2 - 0.05), H / 2 + 0.02), (90, 0, 0) if sy < 0 else (90, 0, 180)))
    for z, hh in ((0.08, 0.16), (H - 0.06, 0.12)):
        P.append(hs.box((0.08, W - 2 * post, hh), (-(L - 0.08) / 2, 0, z), material=m))
        P.append(hs.box((0.1, W - 2 * post, hh), ((L - 0.1) / 2, 0, z), material=m))
    end = corr(W - 2 * post, H - 0.28, material=m)
    P.append(place(end, (-(L / 2 - 0.05), 0, H / 2 + 0.02), (90, 0, -90)))
    roof = corr(L - 0.1, W - 0.1, depth=0.02, period=0.21, material=m)
    P.append(place(roof, (0, 0, H - 0.03), (0, 0, 0)))
    P.append(hs.box((L - 0.1, W - 0.1, 0.05), (0, 0, 0.17), material="steel_dark"))
    # doors at +X end
    x = L / 2 - 0.045
    for sy in (-1, 1):
        d = hs.box((0.05, (W - 2 * post) / 2 - 0.012, H - 0.3), (x, sy * (W - 2 * post) / 4, H / 2 + 0.02), material=m)
        for k in range(3):
            hs.groove(d, (0.03, (W - 2 * post) / 2 - 0.16, 0.42), (x + 0.03, sy * (W - 2 * post) / 4, 0.62 + k * 0.72), material=m)
        P.append(d)
        for k, yy in enumerate((0.25, 0.78)):
            y = sy * yy
            P.append(hs.cyl(0.017, H - 0.2, (x + 0.05, y, H / 2 + 0.02), segs=10, material="steel_bare"))
            for z in (0.2, H - 0.16):
                P.append(hs.box((0.05, 0.09, 0.05), (x + 0.045, y, z), material="steel_dark"))
            P.append(hs.box((0.02, 0.03, 0.34), (x + 0.07, y + 0.03, 1.15), rot=(0, 0, 0), material="steel_bare"))
            P.append(hs.box((0.03, 0.1, 0.07), (x + 0.055, y + 0.03, 1.0), material="steel_dark"))
        for z in (0.45, 1.0, 1.6, 2.2):
            P.append(hs.cyl(0.02, 0.12, (x + 0.03, sy * (W / 2 - post + 0.005), z), segs=8, material="steel_dark"))
    P.append(hs.box((0.02, W - 2 * post - 0.05, H - 0.34), (x + 0.012, 0, H / 2 + 0.02), material="rubber_black"))
    body = hs.part("container", P, bevel=0.006)
    D = []
    for sy in (-1, 1):
        rot = (90, 0, 0) if sy < 0 else (90, 0, 180)
        y = sy * (W / 2 - 0.05 + 0.04)
        D.append(dec("code%d" % code, 0.16, (sy * -1.9, y, H - 0.5), rot))
        D.append(dec("logo%d" % logo, 0.62, (sy * 0.3, y, 1.45), rot))
        D.append(dec("label5", 0.2, (sy * -2.5, y, 0.6), rot))
    D.append(dec("code%d" % code, 0.13, (x + 0.065, -0.61, H - 0.42), (90, 0, 90)))
    D.append(dec("label3", 0.18, (x + 0.065, 0.61, 0.5), (90, 0, 90)))
    hs.part("container_decals", D, do_finish=False, parent=body)

for i, col in enumerate(["green", "red", "blue", "orange", "white", "teal", "rust"]):
    def mk(col=col, i=i):
        container("container_" + col, code=i % 6, logo=i % 4)
    mk.__name__ = "container_" + col
    module(mk)

@module
def container_shop():
    """A container cut open along one side as a stall: counter, shutter box, shelves, awning."""
    L, W, H, m = 6.06, 2.44, 2.59, "container_white"
    post = 0.16
    P = []
    for sx in (-1, 1):
        for sy in (-1, 1):
            P.append(hs.box((post, post, H), (sx * (L - post) / 2, sy * (W - post) / 2, H / 2), material=m))
    for sy in (-1, 1):
        for z, hh in ((0.08, 0.16), (H - 0.06, 0.12)):
            P.append(hs.box((L - 2 * post, 0.08, hh), (0, sy * (W - 0.08) / 2, z), material=m))
    P.append(place(corr(L - 2 * post, H - 0.28, material=m), (0, W / 2 - 0.05, H / 2 + 0.02), (90, 0, 180)))
    for sx in (-1, 1):
        P.append(place(corr(W - 2 * post, H - 0.28, material=m), (sx * (L / 2 - 0.05), 0, H / 2 + 0.02), (90, 0, -90 * sx if sx < 0 else 90)))
    P.append(place(corr(L - 0.1, W - 0.1, depth=0.02, period=0.21, material=m), (0, 0, H - 0.03)))
    P.append(hs.box((L - 0.1, W - 0.1, 0.05), (0, 0, 0.17), material="chequer_plate"))
    # front (-Y): low wall with counter, shutter housing above
    P.append(place(corr(L - 2 * post - 1.2, 0.95, material=m), (-0.6, -W / 2 + 0.05, 0.65), (90, 0, 0)))
    P.append(hs.box((L - 2 * post - 1.2, 0.5, 0.05), (-0.6, -W / 2 + 0.02, 1.15), material="steel_bare"))
    P.append(hs.box((L - 2 * post, 0.3, 0.3), (0, -W / 2 + 0.12, H - 0.27), material="steel_dark"))
    for i in range(7):
        P.append(hs.box((L - 2 * post - 0.1, 0.012, 0.012), (0, -W / 2 - 0.03, H - 0.4 + i * 0.04), material="steel_bare"))
    # interior: back shelves with stock, strip lights
    for z in (0.9, 1.4, 1.9):
        P.append(hs.box((L - 0.6, 0.35, 0.03), (0, W / 2 - 0.3, z), material="steel_dark"))
    rnd = random.Random(5)
    for z in (0.9, 1.4, 1.9):
        x = -L / 2 + 0.5
        while x < L / 2 - 0.6:
            w = rnd.uniform(0.12, 0.4); h = rnd.uniform(0.12, 0.38)
            P.append(hs.box((w, 0.25, h), (x + w / 2, W / 2 - 0.3, z + 0.015 + h / 2), material=rnd.choice(["paint_red", "paint_blue", "paint_white", "paint_yellow", "plastic_dark", "paint_olive"])))
            x += w + rnd.uniform(0.02, 0.15)
    # awning
    for sx in (-1, 0, 1):
        P.append(hs.box((0.04, 1.5, 0.04), (sx * (L / 2 - 0.3), -W / 2 - 0.7, H - 0.02 - 0.2), rot=(-15, 0, 0), material="steel_dark"))
    P.append(place(corr(L - 0.3, 1.5, depth=0.02, period=0.15, material="corrugated"), (0, -W / 2 - 0.7, H - 0.18), (-15, 0, 0)))
    # stools
    for i in range(3):
        sxp = -2.0 + i * 0.9
        P.append(hs.cyl(0.17, 0.05, (sxp, -W / 2 - 0.55, 0.72), segs=16, material="paint_red"))
        P.append(hs.cyl(0.025, 0.7, (sxp, -W / 2 - 0.55, 0.36), segs=8, material="steel_bare"))
        P.append(hs.cyl(0.16, 0.02, (sxp, -W / 2 - 0.55, 0.012), segs=16, material="steel_bare"))
    body = hs.part("shop", P, bevel=0.005)
    lights = [hs.box((1.6, 0.05, 0.04), (sx * 1.5, 0, H - 0.1), material="emit_white") for sx in (-1, 0, 1)]
    hs.part("shop_lights", lights, bevel=0.002, parent=body)
    hs.marker("light_socket", (0, -0.2, H - 0.25), parent=body)

# ------------------------------------------------------------------ deck & structure
@module
def deck_4x4():
    P = [hs.box((4, 4, 0.3), (0, 0, -0.15), material="deck")]
    for s in (-1, 1):
        hs.groove(P[0], (4.2, 0.02, 0.02), (0, s * 1.995, 0), material="concrete_dark")
        hs.groove(P[0], (0.02, 4.2, 0.02), (s * 1.995, 0, 0), material="concrete_dark")
    hs.part("deck", P, bevel=0.01)

@module
def road_4x4():
    P = [hs.box((4, 4, 0.3), (0, 0, -0.16), material="asphalt")]
    hs.part("road", P, bevel=0.01)

@module
def deck_plate_4():
    """Deck slab with inset steel access plates and lifting rings."""
    P = [hs.box((4, 4, 0.3), (0, 0, -0.15), material="deck")]
    hs.groove(P[0], (2.6, 1.7, 0.03), (0.2, 0.5, 0), material="concrete_dark")
    for i in range(2):
        pl = hs.box((1.27, 1.66, 0.025), (-0.45 + i * 1.3, 0.5, -0.012), material="chequer_plate")
        P.append(pl)
        P.append(hs.bolts(hs.grid(2, 3, 1.1, 1.5, (-0.45 + i * 1.3, 0.5, 0.0)), r=0.02, h=0.008))
        P.append(hs.box((0.18, 0.04, 0.012), (-0.45 + i * 1.3, 0.5, 0.004), material="steel_bare"))
    hs.groove(P[0], (0.9, 0.9, 0.03), (-1.2, -1.2, 0), material="concrete_dark")
    P.append(hs.box((0.86, 0.86, 0.025), (-1.2, -1.2, -0.012), material="grate"))
    hs.part("deck_plate", P, bevel=0.006)

@module
def deck_steel_4():
    """Steel quay deck bay: four chequer plates in a bolted frame, a twist-lock socket and lifting eyes."""
    P = [hs.box((4, 4, 0.3), (0, 0, -0.15), material="steel_dark")]
    for sx in (-1, 1):
        for sy in (-1, 1):
            P.append(hs.box((1.82, 1.82, 0.02), (sx * 0.98, sy * 0.98, 0.002), material="chequer_plate"))
            P.append(hs.bolts(hs.grid(4, 4, 1.62, 1.62, (sx * 0.98, sy * 0.98, 0.012)), r=0.016, h=0.008))
            P.append(hs.box((0.16, 0.035, 0.014), (sx * 0.98, sy * 1.6, 0.016), material="steel_bare"))
    P.append(hs.box((4, 0.1, 0.012), (0, 0, 0.006), material="steel_rusty"))
    P.append(hs.box((0.1, 4, 0.012), (0, 0, 0.006), material="steel_rusty"))
    hs.groove(P[0], (0.2, 0.12, 0.05), (0, 0, 0), material="steel_bare")
    P.append(hs.box((0.34, 0.26, 0.016), (0, 0, 0.012), material="paint_yellow"))
    hs.groove(P[-1], (0.18, 0.1, 0.05), (0, 0, 0.012), material="steel_dark")
    hs.part("deck_steel", P, bevel=0.004)

@module
def deck_hatch_4():
    """Deck slab with a large hinged hatch cover, hazard border and recessed pull handles."""
    P = [hs.box((4, 4, 0.3), (0, 0, -0.15), material="deck")]
    hs.groove(P[0], (2.7, 2.7, 0.03), (0, 0, 0), material="concrete_dark")
    P.append(hs.box((2.62, 2.62, 0.03), (0, 0, 0.0), material="chequer_plate"))
    for s in (-1, 1):
        P.append(hs.box((2.62, 0.09, 0.006), (0, s * 1.2, 0.017), material="paint_yellow"))
        P.append(hs.box((0.09, 2.62, 0.006), (s * 1.2, 0, 0.017), material="paint_yellow"))
        P.append(hs.cyl(0.035, 0.42, (s * 0.7, 1.33, 0.02), (0, 90, 0), segs=10, material="steel_bare"))
        hs.groove(P[1], (0.3, 0.1, 0.03), (s * 0.8, -0.95, 0.015), material="steel_dark")
        P.append(hs.cyl(0.012, 0.26, (s * 0.8, -0.95, 0.008), (0, 90, 0), segs=8, material="steel_bare"))
    P.append(hs.bolts(hs.grid(6, 6, 2.44, 2.44, (0, 0, 0.015)), r=0.014, h=0.007))
    for s in (-1, 1):
        hs.groove(P[0], (4.2, 0.02, 0.02), (0, s * 1.995, 0), material="concrete_dark")
        hs.groove(P[0], (0.02, 4.2, 0.02), (s * 1.995, 0, 0), material="concrete_dark")
    hs.part("deck_hatch", P, bevel=0.005)

@module
def crane_rail_4():
    """Crane rail let into the deck: bed plate, rail head, clips and bolts. Lays over deck tiles."""
    P = [hs.box((4, 0.46, 0.014), (0, 0, 0.007), material="steel_rusty")]
    P.append(hs.box((4, 0.075, 0.05), (0, 0, 0.025), material="steel_bare"))
    P.append(hs.box((4, 0.16, 0.016), (0, 0, 0.016), material="steel_dark"))
    for i in range(8):
        x = -1.75 + i * 0.5
        for s in (-1, 1):
            P.append(hs.box((0.09, 0.07, 0.022), (x, s * 0.11, 0.022), material="steel_dark"))
        P.append(hs.bolts([(x, -0.17, 0.014), (x, 0.17, 0.014)], r=0.016, h=0.012))
    for s in (-1, 1):
        P.append(hs.box((4, 0.03, 0.02), (0, s * 0.225, 0.008), material="paint_yellow"))
    hs.part("crane_rail", P, bevel=0.003)

@module
def crane_leg():
    """Rail-mounted gantry crane leg: wheeled bogie on the deck rail, drive housing, leg column with ladder and cable run."""
    P = []
    P.append(hs.box((3.4, 0.7, 0.55), (0, 0, 0.62), material="paint_yellow"))
    P.append(hs.box((3.5, 0.74, 0.08), (0, 0, 0.36), material="steel_dark"))
    for sx in (-1, 1):
        for wx in (0.55, 1.25):
            P.append(hs.cyl(0.3, 0.16, (sx * wx, 0, 0.3), (90, 0, 0), segs=24, material="steel_bare"))
            P.append(hs.cyl(0.36, 0.03, (sx * wx, 0.09, 0.3), (90, 0, 0), segs=24, material="steel_dark"))
            P.append(hs.cyl(0.11, 0.24, (sx * wx, 0, 0.3), (90, 0, 0), segs=12, material="steel_dark"))
        P.append(hs.box((0.5, 0.9, 0.5), (sx * 0.9, 0, 0.3), material="steel_dark"))
        P.append(hs.box((0.16, 0.4, 0.3), (sx * 1.84, 0, 0.5), material="steel_dark"))
        P.append(hs.cyl(0.12, 0.1, (sx * 1.97, 0, 0.5), (0, 90, 0), segs=12, material="rubber_black"))
        for k in range(5):
            P.append(hs.box((0.02, 0.006, 0.5), (sx * (0.2 + k * 0.28), -0.353, 0.62), (0, 35, 0), material="paint_black"))
    P.append(hs.box((0.7, 0.5, 0.6), (-0.9, 0.55, 0.75), material="steel_painted"))
    P.append(hs.cyl(0.2, 0.5, (0.1, 0.55, 0.7), (0, 90, 0), segs=16, material="steel_dark"))
    P.append(hs.bolts(hs.grid(3, 3, 0.5, 0.4, (-0.9, 0.805, 0.75), u=(1, 0, 0), v=(0, 0, 1)), r=0.014, h=0.01, normal=(0, 1, 0)))
    leg = hs.box((0.9, 0.62, 8.2), (0, 0, 5.0), material="paint_yellow")
    P.append(leg)
    for z in (1.6, 3.6, 5.6, 7.6):
        P.append(hs.box((0.98, 0.7, 0.1), (0, 0, z), material="steel_dark"))
        P.append(hs.bolts(hs.grid(4, 1, 0.7, 0.0, (0, -0.352, z), u=(1, 0, 0), v=(0, 0, 1)), r=0.016, h=0.01, normal=(0, -1, 0)))
    for sx in (-1, 1):
        P.append(hs.box((0.03, 0.03, 7.6), (0.62 + sx * 0.2, 0.0, 4.9), material="steel_bare"))
    for i in range(24):
        P.append(hs.cyl(0.012, 0.4, (0.62, 0.0, 1.3 + i * 0.3), (0, 90, 0), segs=6, material="steel_bare"))
    P.append(hs.tube([(-0.47, 0.2, 0.9), (-0.5, 0.25, 3.0), (-0.47, 0.2, 6.0), (-0.5, 0.25, 9.0)], 0.03, material="rubber_black", segs=8))
    P.append(hs.box((0.5, 0.02, 0.36), (0, -0.322, 2.4), material="paint_white"))
    P.append(hs.box((0.12, 0.1, 0.16), (0.2, -0.36, 1.25), material="emit_amber"))
    hs.part("crane_leg", P, bevel=0.006)

@module
def kerb_4():
    P = [hs.box((4, 0.3, 0.14), (0, 0, 0.07), material="concrete")]
    for i in range(4):
        hs.groove(P[0], (0.012, 0.4, 0.2), (-2 + i * 1.0, 0, 0.1), material="concrete_dark")
    P.append(hs.box((4, 0.31, 0.03), (0, 0, 0.126), material="paint_yellow"))
    hs.part("kerb", P, bevel=0.012)

@module
def pallet():
    P = []
    for y in (-0.5, 0, 0.5):
        P.append(hs.box((1.2, 0.1, 0.09), (0, y, 0.045), material="concrete_panels"))
    for i in range(7):
        P.append(hs.box((0.1, 1.1, 0.022), (-0.55 + i * 0.183, 0, 0.101), material="concrete_panels"))
    hs.part("pallet", P, bevel=0.003)

@module
def pallet_load():
    """Pallet with shrink-wrapped stacked boxes and a strap."""
    P = []
    for y in (-0.5, 0, 0.5):
        P.append(hs.box((1.2, 0.1, 0.09), (0, y, 0.045), material="concrete_panels"))
    for i in range(7):
        P.append(hs.box((0.1, 1.1, 0.022), (-0.55 + i * 0.183, 0, 0.101), material="concrete_panels"))
    rnd = random.Random(8)
    for l in range(3):
        for i in range(2):
            for j in range(2):
                P.append(hs.box((0.56, 0.52, 0.36), (-0.29 + i * 0.58 + rnd.uniform(-0.01, 0.01), -0.27 + j * 0.54, 0.3 + l * 0.37), rot=(0, 0, rnd.uniform(-2, 2)), material=rnd.choice(["paint_white", "paint_grey", "paint_olive", "paint_blue"])))
    for x in (-0.3, 0.3):
        P.append(hs.box((0.04, 1.12, 1.14), (x, 0, 0.68), material="plastic_dark"))
    hs.part("pallet_load", P, bevel=0.006)

@module
def cone():
    P = [hs.lathe([(0, 0.0), (0.2, 0.0), (0.2, 0.03), (0.13, 0.05), (0.035, 0.7), (0, 0.71)], segs=16, material="paint_orange"),
         hs.lathe([(0.108, 0.25), (0.112, 0.25), (0.082, 0.42), (0.078, 0.42)], segs=16, material="paint_white")]
    hs.part("cone", P, bevel=0.002)

@module
def cable_reel():
    P = [hs.cyl(0.9, 0.08, (0, -0.45, 0.9), (90, 0, 0), segs=28, material="concrete_panels"), hs.cyl(0.9, 0.08, (0, 0.45, 0.9), (90, 0, 0), segs=28, material="concrete_panels"),
         hs.cyl(0.55, 0.84, (0, 0, 0.9), (90, 0, 0), segs=24, material="rubber_black"), hs.cyl(0.1, 1.1, (0, 0, 0.9), (90, 0, 0), segs=10, material="steel_bare")]
    for i in range(12):
        P.append(hs.lathe([(0.55 + 0.03, -0.035), (0.55 + 0.062, 0), (0.55 + 0.03, 0.035)], (0, -0.38 + i * 0.069, 0.9), (90, 0, 0), segs=24, material="rubber_black"))
    for sy in (-1, 1):
        P.append(hs.bolts([(math.cos(a) * 0.3, sy * 0.49, 0.9 + math.sin(a) * 0.3) for a in [i * math.pi / 3 for i in range(6)]], r=0.03, h=0.02, normal=(0, sy, 0)))
    P.append(hs.prism([(0, 0), (0.3, 0), (0, 0.18)], 0.9, (0.75, 0, 0.0), material="concrete_panels"))
    P.append(hs.prism([(0, 0), (0, 0.18), (-0.3, 0)], 0.9, (-0.75, 0, 0.0), material="concrete_panels"))
    hs.part("reel", P, bevel=0.004)

@module
def flood_tower():
    """Yard floodlight tower, 22 m, with a bank of lamps."""
    P = [hs.cyl(0.35, 22, (0, 0, 11), segs=16, r2=0.2, material="steel_dark"), hs.box((1.2, 1.2, 0.4), (0, 0, 0.2), material="concrete"),
         hs.box((3.2, 0.4, 2.2), (0, 0, 22.4), material="steel_dark"), hs.cyl(0.9, 0.06, (0, 0, 20.6), segs=20, material="grate")]
    body = hs.part("tower", P, bevel=0.01)
    L = [hs.box((0.6, 0.05, 0.5), (-1.1 + i * 0.73, -0.22, 21.8 + j * 0.65), material="emit_white") for i in range(4) for j in range(3)]
    hs.part("tower_lamps", L, bevel=0.004, parent=body)

@module
def deck_drain_4():
    P = [hs.box((4, 4, 0.3), (0, 0, -0.15), material="deck")]
    hs.groove(P[0], (4.2, 0.34, 0.12), (0, 0, 0), material="concrete_dark")
    P.append(hs.box((4, 0.3, 0.02), (0, 0, -0.012), material="grate"))
    for i in range(27):
        hs.groove(P[1], (0.07, 0.24, 0.1), (-1.95 + i * 0.15, 0, 0), material="grate")
    hs.part("deck_drain", P, bevel=0.006)

@module
def deck_edge_4():
    """Deck edge: steel kerb, drop face with brackets and a service pipe below."""
    P = [hs.box((4, 0.25, 0.12), (0, 0.125, 0.06), material="paint_yellow"),
         hs.box((4, 0.5, 1.2), (0, 0.25, -0.6), material="concrete_dark"),
         ibeam(4, 0.5, 0.25, material="steel_dark", loc=(0, -0.13, -0.5), rot=(0, 0, 90))]
    for i in range(4):
        x = -1.5 + i
        P.append(hs.prism([(0, 0), (0.5, 0), (0, -0.6)], 0.03, (x, -0.26, -0.75), (0, 0, 90), material="steel_dark"))
    P.append(hs.cyl(0.08, 4, (0, -0.5, -1.05), (0, 90, 0), segs=14, material="paint_red"))
    P.append(hs.cyl(0.05, 4, (0, -0.68, -0.95), (0, 90, 0), segs=12, material="steel_bare"))
    for x in (-1.2, 1.2):
        P.append(flange(0.08, (x, -0.5, -1.05), (0, 90, 0)))
        P.append(hs.box((0.04, 0.5, 0.04), (x, -0.5, -0.9), material="steel_dark"))
    for i in range(5):
        P.append(hs.box((0.4, 0.26, 0.125), (-1.6 + i * 0.8, 0.125, 0.06), material="paint_black"))
    hs.part("deck_edge", P, bevel=0.006)

@module
def railing_4():
    P = []
    for x in (-1.95, -0.65, 0.65, 1.95):
        P.append(hs.box((0.06, 0.06, 1.1), (x, 0, 0.55), material="paint_yellow"))
        P.append(hs.box((0.16, 0.16, 0.015), (x, 0, 0.008), material="steel_dark"))
        P.append(hs.bolts(hs.grid(2, 2, 0.11, 0.11, (x, 0, 0.015)), r=0.011))
    P.append(hs.cyl(0.028, 4, (0, 0, 1.1), (0, 90, 0), segs=12, material="paint_yellow"))
    P.append(hs.cyl(0.02, 4, (0, 0, 0.6), (0, 90, 0), segs=10, material="paint_yellow"))
    P.append(hs.box((4, 0.012, 0.15), (0, 0, 0.09), material="steel_dark"))
    # mesh infill panels as thin slatted bars
    for i in range(39):
        P.append(hs.box((0.008, 0.008, 0.44), (-1.9 + i * 0.1, 0, 0.36), material="steel_dark"))
    hs.part("railing", P, bevel=0.003)

@module
def stairs():
    """Steel stair, 3 m rise over 4 m run, 1.4 m wide, running along +X upward."""
    P = []
    n = 16
    for i in range(n):
        P.append(hs.box((0.28, 1.3, 0.03), (-2 + (i + 0.5) * 4 / n, 0, (i + 1) * 3 / n), material="grate"))
    ang = math.degrees(math.atan2(3, 4))
    for sy in (-1, 1):
        P.append(hs.box((5.1, 0.04, 0.3), (0, sy * 0.68, 1.45), rot=(0, -ang, 0), material="steel_dark"))
        P.append(hs.cyl(0.025, 5.0, (0, sy * 0.68, 2.55), (0, 90 - ang, 0), segs=10, material="paint_yellow"))
        for i in range(5):
            x = -1.8 + i * 0.95
            P.append(hs.box((0.05, 0.05, 1.05), (x, sy * 0.68, (x + 2) * 0.75 + 0.55), material="paint_yellow"))
    hs.part("stairs", P, bevel=0.003)

@module
def column_truss():
    """Lattice column 0.7 m square, 8 m tall."""
    P = []
    Hh = 8.0
    for sx in (-1, 1):
        for sy in (-1, 1):
            P.append(hs.box((0.1, 0.1, Hh), (sx * 0.3, sy * 0.3, Hh / 2), material="steel_dark"))
    k = 0
    for z in [i * 1.0 for i in range(9)]:
        for sx in (-1, 1):
            P.append(hs.box((0.05, 0.6, 0.05), (sx * 0.3, 0, min(z, Hh - 0.03)), material="steel_dark"))
            P.append(hs.box((0.6, 0.05, 0.05), (0, sx * 0.3, min(z, Hh - 0.03)), material="steel_dark"))
    for i in range(8):
        a = 59 if i % 2 == 0 else -59
        for sx in (-1, 1):
            P.append(hs.box((0.04, 0.04, 1.16), (sx * 0.32, 0, i + 0.5), rot=(a * sx, 0, 0), material="steel_dark"))
            P.append(hs.box((0.04, 0.04, 1.16), (0, sx * 0.32, i + 0.5), rot=(0, a * sx, 0), material="steel_dark"))
    P.append(hs.box((1.0, 1.0, 0.25), (0, 0, 0.125), material="concrete"))
    P.append(hs.box((0.9, 0.9, 0.04), (0, 0, Hh - 0.02), material="steel_dark"))
    P.append(hs.bolts(hs.grid(2, 2, 0.75, 0.75, (0, 0, 0.25)), r=0.03, h=0.03))
    for i in range(3):
        P.append(hs.box((0.72, 0.012, 0.25), (0, -0.36, 1.2 + i * 0.25), material="paint_yellow" if i % 2 == 0 else "paint_black"))
    hs.part("column", P, bevel=0.004)

@module
def beam_8():
    P = [ibeam(8, 0.5, 0.26, loc=(0, 0, 0), rot=(0, 0, 90))]
    for x in (-3.9, -2, 0, 2, 3.9):
        P.append(hs.box((0.014, 0.24, 0.46), (x, 0, 0), material="steel_dark"))
    P.append(hs.tube(hs.sag((-4, 0.1, -0.3), (4, 0.1, -0.3), 0.25), 0.02, material="rubber_black"))
    P.append(hs.tube(hs.sag((-4, -0.08, -0.3), (4, -0.08, -0.3), 0.4), 0.014, material="rubber_black"))
    hs.part("beam", P, bevel=0.003)

@module
def catwalk_4():
    """Suspended grated catwalk with rails both sides; origin at walking surface centre."""
    P = [hs.box((4, 1.2, 0.04), (0, 0, -0.02), material="grate")]
    for sy in (-1, 1):
        P.append(ibeam(4, 0.18, 0.09, loc=(0, sy * 0.6, -0.13), rot=(0, 0, 90)))
        for x in (-1.95, -0.65, 0.65, 1.95):
            P.append(hs.box((0.05, 0.05, 1.05), (x, sy * 0.6, 0.52), material="paint_yellow"))
        P.append(hs.cyl(0.025, 4, (0, sy * 0.6, 1.05), (0, 90, 0), segs=10, material="paint_yellow"))
        P.append(hs.cyl(0.018, 4, (0, sy * 0.6, 0.55), (0, 90, 0), segs=8, material="paint_yellow"))
        P.append(hs.box((4, 0.01, 0.12), (0, sy * 0.6, 0.07), material="steel_dark"))
    for x in (-1.5, 1.5):
        P.append(hs.box((0.06, 1.3, 0.06), (x, 0, -0.25), material="steel_dark"))
    P.append(hs.box((4, 0.2, 0.06), (0, 0.35, -0.3), material="steel_dark"))
    for i in range(4):
        P.append(hs.tube([(-2, 0.28 + i * 0.045, -0.26), (2, 0.28 + i * 0.045, -0.26)], 0.016, material="rubber_black", smooth=False))
    hs.part("catwalk", P, bevel=0.003)

@module
def piperack_8():
    P = []
    for x in (-3.5, 0, 3.5):
        for sy in (-1, 1):
            P.append(ibeam(3.0, 0.16, 0.12, loc=(x, sy * 0.7, 1.5), rot=(90, 0, 0)))
        for z in (1.6, 2.4, 3.0):
            P.append(ibeam(1.6, 0.14, 0.1, loc=(x, 0, z)))
        P.append(hs.box((0.3, 1.8, 0.2), (x, 0, 0.1), material="concrete"))
    spec = [(-0.5, 1.6, 0.14, "paint_red"), (-0.12, 1.6, 0.1, "steel_bare"), (0.3, 1.6, 0.16, "paint_teal"), (-0.4, 2.4, 0.09, "paint_yellow"), (0.0, 2.4, 0.2, "steel_rusty"), (0.45, 2.4, 0.07, "steel_bare"), (-0.3, 3.0, 0.11, "paint_white"), (0.25, 3.0, 0.13, "paint_blue")]
    for y, z, r, m in spec:
        zz = z + 0.07 + r
        P.append(hs.cyl(r, 8, (0, y, zz), (0, 90, 0), segs=16, material=m))
        for x in (-2.6, 1.1, 3.0):
            P.append(flange(r, (x, y, zz), (0, 90, 0)))
            P.append(hs.bolts([(x + 0.03, y + math.cos(a) * r * 1.25, zz + math.sin(a) * r * 1.25) for a in [i * math.pi / 4 for i in range(8)]], r=0.014, h=0.012, normal=(1, 0, 0)))
        for x in (-3.5, 0, 3.5):
            P.append(hs.box((0.05, r * 2.3, 0.02), (x, y, z + 0.08), material="steel_dark"))
    # a valve with hand wheel
    P.append(hs.cyl(0.13, 0.4, (-1.2, 0.3, 1.83), (0, 0, 0), segs=14, material="paint_teal"))
    P.append(hs.cyl(0.03, 0.4, (-1.2, 0.3, 2.15), segs=8, material="steel_bare"))
    P.append(hs.lathe([(0.2, -0.015), (0.22, 0), (0.2, 0.015), (0.18, 0)], (-1.2, 0.3, 2.34), segs=20, material="paint_red"))
    for a in (0, 60, 120):
        P.append(hs.box((0.38, 0.02, 0.02), (-1.2, 0.3, 2.34), rot=(0, 0, a), material="paint_red"))
    # drop leg
    P.append(hs.tube([(2.0, 0.3, 1.83), (2.0, 0.75, 1.83), (2.0, 0.95, 1.6), (2.0, 0.95, 0.0)], 0.1, material="paint_teal", segs=14))
    hs.part("piperack", P, bevel=0.003)

@module
def light_pole():
    P = [hs.cyl(0.09, 7.0, (0, 0, 3.5), segs=14, r2=0.06, material="steel_dark"),
         hs.cyl(0.2, 0.5, (0, 0, 0.25), segs=14, r2=0.11, material="steel_dark"),
         hs.box((0.5, 0.5, 0.06), (0, 0, 0.03), material="concrete"),
         hs.box((2.2, 0.08, 0.08), (0, 0, 6.9), material="steel_dark"),
         hs.box((0.25, 0.3, 0.5), (0, 0.12, 1.4), material="paint_grey")]
    P.append(hs.bolts(hs.grid(2, 2, 0.36, 0.36, (0, 0, 0.06)), r=0.022, h=0.02))
    for sx in (-1, 1):
        P.append(hs.box((0.75, 0.28, 0.09), (sx * 0.72, 0, 6.82), material="steel_dark"))
        for i in range(6):
            P.append(hs.box((0.7, 0.01, 0.05), (sx * 0.72, -0.1 + i * 0.04, 6.89), material="steel_dark"))
    P.append(hs.tube([(0, 0.1, 1.65), (0.05, 0.14, 2.4), (0, 0.1, 3.2)], 0.015, material="rubber_black"))
    body = hs.part("pole", P, bevel=0.004)
    L = [hs.box((0.66, 0.2, 0.012), (sx * 0.72, 0, 6.77), material="emit_white") for sx in (-1, 1)]
    hs.part("pole_lamps", L, bevel=0, do_finish=False, parent=body)
    hs.marker("light_socket", (0, 0, 6.7), parent=body)

@module
def bollard():
    P = [hs.lathe([(0.0, 0), (0.14, 0), (0.14, 0.05), (0.1, 0.08), (0.1, 0.8), (0.12, 0.83), (0.12, 0.9), (0.08, 0.96), (0.0, 0.97)], segs=20, material="paint_yellow"),
         hs.cyl(0.103, 0.12, (0, 0, 0.6), segs=20, material="paint_black"), hs.cyl(0.103, 0.12, (0, 0, 0.3), segs=20, material="paint_black")]
    hs.part("bollard", P, bevel=0.003)

@module
def tank():
    P = [hs.lathe([(0, 0.4), (1.3, 0.4), (1.4, 0.5), (1.4, 5.2), (1.25, 5.6), (0.7, 5.9), (0, 6.0)], segs=40, material="paint_white")]
    for z in (1.5, 2.9, 4.3):
        P.append(hs.lathe([(1.4, z - 0.04), (1.43, z - 0.04), (1.43, z + 0.04), (1.4, z + 0.04)], segs=40, material="paint_white"))
    for a in range(0, 360, 60):
        r = math.radians(a)
        P.append(ibeam(0.5, 0.16, 0.12, loc=(math.cos(r) * 1.2, math.sin(r) * 1.2, 0.2), rot=(90, 0, 0)))
    P.append(hs.cyl(1.5, 0.1, (0, 0, 0.0), segs=40, material="concrete"))
    # ladder with cage hoops
    for sx in (-1, 1):
        P.append(hs.cyl(0.02, 5.6, (sx * 0.22, -1.52, 3.0), segs=8, material="paint_yellow"))
    for i in range(18):
        P.append(hs.cyl(0.012, 0.44, (0, -1.52, 0.5 + i * 0.3), (0, 90, 0), segs=6, material="paint_yellow"))
    for i in range(5):
        P.append(hs.tube([(-0.22, -1.52, 2.4 + i * 0.75), (-0.36, -1.85, 2.4 + i * 0.75), (0, -2.05, 2.4 + i * 0.75), (0.36, -1.85, 2.4 + i * 0.75), (0.22, -1.52, 2.4 + i * 0.75)], 0.012, material="paint_yellow", segs=6))
    P.append(hs.tube([(1.0, 0.9, 5.6), (1.2, 1.1, 6.2), (1.7, 1.5, 6.2), (1.7, 1.5, 0.3)], 0.09, material="steel_bare", segs=12))
    P.append(hs.cyl(0.25, 0.3, (0, 0, 6.1), segs=16, material="steel_dark"))
    P.append(place(dec("label1", 0.5, (0, 0, 0), (0, 0, 0)), (1.0, -1.02, 2.2), (90, 0, 44.5)))
    hs.part("tank", P, bevel=0.004)

@module
def vent_stack():
    P = [hs.box((1.2, 1.2, 1.0), (0, 0, 0.5), material="paint_grey"),
         hs.cyl(0.42, 2.6, (0, 0, 2.3), segs=20, material="steel_bare"),
         hs.lathe([(0.42, 3.6), (0.6, 3.75), (0.6, 3.85), (0.0, 4.1)], segs=20, material="steel_dark")]
    for sy in (-1, 1):
        g = hs.box((0.9, 0.04, 0.6), (0, sy * 0.6, 0.55), material="steel_dark")
        P.append(g)
        for i in range(8):
            P.append(hs.box((0.86, 0.05, 0.02), (0, sy * 0.62, 0.3 + i * 0.07), rot=(30 * sy, 0, 0), material="steel_dark"))
    for z in (1.6, 2.6):
        P.append(hs.lathe([(0.42, z - 0.03), (0.45, z - 0.03), (0.45, z + 0.03), (0.42, z + 0.03)], segs=20, material="steel_dark"))
    hs.part("vent", P, bevel=0.005)

@module
def wall_warehouse():
    """Warehouse wall bay 8 m wide, 9 m tall: concrete plinth, corrugated cladding, high windows, pilasters."""
    P = [hs.box((8, 0.4, 2.4), (0, 0.2, 1.2), material="concrete_dirty")]
    P.append(place(corr(8, 6.6, depth=0.03, period=0.2, material="corrugated"), (0, 0.05, 5.7), (90, 0, 0)))
    P.append(hs.box((8, 0.3, 6.6), (0, 0.25, 5.7), material="concrete_dark"))
    for x in (-4, 4):
        P.append(hs.box((0.5, 0.6, 9), (x, 0.2, 4.5), material="concrete"))
    P.append(hs.box((8.2, 0.7, 0.35), (0, 0.2, 9.1), material="concrete"))
    P.append(hs.box((8, 0.5, 0.12), (0, 0.1, 2.46), material="concrete"))
    win = []
    for i in range(4):
        x = -2.7 + i * 1.8
        P.append(hs.box((1.5, 0.12, 1.1), (x, -0.02, 6.6), material="steel_dark"))
        win.append(hs.box((1.36, 0.02, 0.96), (x, -0.085, 6.6), material="emit_amber" if i in (1, 2) else "glass_dark"))
        for k in (-1, 0, 1):
            P.append(hs.box((0.03, 0.04, 0.96), (x + k * 0.45, -0.1, 6.6), material="steel_dark"))
        P.append(hs.box((1.36, 0.04, 0.03), (x, -0.1, 6.6), material="steel_dark"))
    P.append(hs.tube([(-3.6, -0.12, 9.0), (-3.6, -0.12, 0.1)], 0.07, material="steel_bare", smooth=False, segs=10))
    body = hs.part("wall", P, bevel=0.006)
    hs.part("wall_windows", win, bevel=0, do_finish=False, parent=body)

@module
def wall_door():
    """Warehouse bay with a 4.5 m roller door and personnel door."""
    P = [hs.box((8, 0.3, 9), (0, 0.25, 4.5), material="concrete_dark")]
    hs.groove(P[0], (4.5, 0.5, 4.6), (-1.0, 0.1, 2.3), material="concrete_dark")
    P.append(place(corr(8, 4.2, depth=0.03, period=0.2, material="corrugated"), (0, 0.05, 6.9), (90, 0, 0)))
    P.append(hs.box((1.5, 0.12, 4.7), (3.2, 0.06, 2.35), material="concrete_dirty"))
    P.append(hs.box((1.9, 0.12, 4.7), (-4.0 + 0.4, 0.06, 2.35), material="concrete_dirty"))
    P.append(place(corr(4.2, 4.5, depth=0.02, period=0.09, material="shutter"), (-1.0, 0.16, 2.25), (0, 90, 90)))
    P.append(hs.box((4.9, 0.45, 0.5), (-1.0, 0.0, 4.85), material="steel_dark"))
    for sx in (-1, 1):
        P.append(hs.box((0.14, 0.2, 4.6), (-1.0 + sx * 2.3, 0.05, 2.3), material="paint_yellow"))
        for i in range(5):
            P.append(hs.box((0.145, 0.205, 0.25), (-1.0 + sx * 2.3, 0.05, 0.3 + i * 0.5), material="paint_black"))
    P.append(hs.box((1.0, 0.06, 2.1), (3.1, -0.02, 1.05), material="paint_grey"))
    P.append(hs.box((0.04, 0.05, 0.14), (2.72, -0.07, 1.05), material="steel_bare"))
    for x in (-4, 4):
        P.append(hs.box((0.5, 0.6, 9), (x, 0.2, 4.5), material="concrete"))
    P.append(hs.box((8.2, 0.7, 0.35), (0, 0.2, 9.1), material="concrete"))
    body = hs.part("wall_door", P, bevel=0.006)
    hs.part("wall_door_lamp", [hs.box((0.5, 0.08, 0.06), (3.1, -0.06, 2.35), material="emit_white")], bevel=0.002, parent=body)
    hs.part("wall_door_decals", [dec("num1", 1.1, (-1.0, 0.129, 3.4), (90, 0, 0)), dec("keepclear", 0.3, (-1.0, 0.129, 2.3), (90, 0, 0))], do_finish=False, parent=body)

@module
def crane_gantry():
    """Ship-to-shore gantry crane for the skyline: 60 m tall. Origin at quay level between the legs."""
    P = []
    m = "paint_red"
    for sx in (-1, 1):
        for sy in (-1, 1):
            P.append(hs.box((1.6, 1.6, 42), (sx * 13, sy * 9, 21), material=m))
            P.append(hs.box((3.0, 4.0, 1.6), (sx * 13, sy * 9, 0.8), material="steel_dark"))
        P.append(hs.box((1.4, 18, 1.4), (sx * 13, 0, 12), material=m))
        P.append(hs.box((1.4, 18, 1.4), (sx * 13, 0, 41), material=m))
        for k in (-1, 1):
            P.append(hs.box((0.7, 0.7, 31.5), (sx * 13, 0, 26.5), rot=(k * 35, 0, 0), material=m))
    for sy in (-1, 1):
        P.append(hs.box((26, 1.2, 1.2), (0, sy * 9, 41), material=m))
        P.append(hs.box((0.7, 0.7, 39), (0, sy * 9, 26.5), rot=(0, 42, 0), material=m))
    # boom along X, 95 m, box girder pair with lattice
    for sy in (-1, 1):
        P.append(hs.box((95, 0.9, 2.2), (12, sy * 3.2, 44), material=m))
    for i in range(24):
        P.append(hs.box((0.4, 6.4, 0.4), (-33 + i * 4, 0, 43.2), material=m))
    # A-frame apex and stays
    P.append(hs.box((1.2, 1.2, 20), (-6, 0, 54), rot=(0, -12, 0), material=m))
    P.append(hs.box((1.2, 1.2, 21), (6, 0, 54), rot=(0, 14, 0), material=m))
    for x2 in (55, 30, -30):
        dx = x2 - 0; L = math.hypot(dx, 19)
        P.append(hs.cyl(0.18, L, (dx / 2, 0, 54.5), (0, math.degrees(math.atan2(dx, 19)) , 0), segs=8, material="steel_dark"))
    # machinery house and cab
    P.append(hs.box((12, 7, 5), (-16, 0, 47.5), material="paint_white"))
    P.append(hs.box((3, 2.6, 2.6), (22, 0, 41.2), material="paint_white"))
    P.append(hs.box((2.6, 2.2, 1.2), (22.3, 0, 41.0), material="glass_dark"))
    # spreader hanging
    P.append(hs.box((12.4, 2.5, 0.6), (30, 0, 22), material="paint_yellow"))
    for sx in (-1, 1):
        for sy in (-1, 1):
            P.append(hs.cyl(0.05, 21, (30 + sx * 3, sy * 1.0, 32.5), segs=6, material="steel_dark"))
    P.append(hs.box((5, 4, 1.6), (30, 0, 43.5), material="steel_dark"))
    body = hs.part("crane", P, bevel=0.03)
    L = [hs.box((0.5, 0.5, 0.5), (x, y, z), material="emit_red") for x, y, z in ((59, 0, 45.5), (-35, 0, 45.5), (0, 0, 64.3), (13, 9, 42.2), (-13, -9, 42.2))]
    L += [hs.box((1.2, 0.3, 0.3), (x, sy * 3.2, 42.7), material="emit_white") for x in (-20, 0, 20, 40) for sy in (-1, 1)]
    hs.part("crane_lights", L, bevel=0, do_finish=False, parent=body)

@module
def agv():
    """Automated ground carrier for the lower lanes: flat bed, eight wheels, light bars."""
    P = [hs.box((7.0, 2.7, 0.5), (0, 0, 0.75), material="paint_teal"), hs.box((6.4, 2.5, 0.12), (0, 0, 1.06), material="steel_dark")]
    hs.groove(P[0], (7.2, 0.03, 0.03), (0, -1.35, 0.8), material="steel_dark")
    for sx in (-2.5, -1.4, 1.4, 2.5):
        for sy in (-1, 1):
            P.append(hs.cyl(0.42, 0.36, (sx, sy * 1.15, 0.42), (90, 0, 0), segs=20, material="rubber_black"))
            P.append(hs.cyl(0.2, 0.38, (sx, sy * 1.15, 0.42), (90, 0, 0), segs=12, material="steel_bare"))
    for sx in (-1, 1):
        P.append(hs.box((0.4, 2.2, 0.35), (sx * 3.4, 0, 0.8), material="steel_dark"))
        P.append(hs.box((0.2, 0.3, 0.5), (sx * 3.3, 1.0, 1.3), material="paint_yellow"))
        for i in range(4):
            P.append(hs.box((0.02, 2.72, 0.12), (sx * (3.1 - i * 0.25), 0, 0.75), material="paint_yellow" if i % 2 == 0 else "paint_black"))
    for sx in (-1, 1):
        for sy in (-1, 1):
            P.append(hs.box((0.2, 0.2, 0.1), (sx * 2.93, sy * 1.12, 1.16), material="steel_bare"))
    body = hs.part("agv", P, bevel=0.01)
    L = [hs.box((0.03, 1.6, 0.06), (sx * 3.61, 0, 0.85), material="emit_cyan" if sx > 0 else "emit_red") for sx in (-1, 1)]
    L.append(hs.cyl(0.08, 0.1, (3.3, 1.0, 1.6), segs=10, material="emit_amber"))
    hs.part("agv_lights", L, bevel=0.002, parent=body)

@module
def rail_track_8():
    P = [hs.box((8, 3.2, 0.2), (0, 0, -0.1), material="concrete_dark")]
    for sy in (-1, 1):
        P.append(ibeam(8, 0.16, 0.14, t=0.03, material="steel_bare", loc=(0, sy * 0.72, 0.08), rot=(0, 0, 90)))
        hs.groove(P[0], (8.2, 0.3, 0.06), (0, sy * 0.72, 0.0), material="concrete_dark")
    for i in range(14):
        P.append(hs.box((0.22, 2.4, 0.03), (-3.7 + i * 0.57, 0, 0.012), material="concrete"))
    hs.part("track", P, bevel=0.004)

@module
def cable_span():
    """Bundle of sagging cables across 12 m (origin at the midpoint between anchors)."""
    rnd = random.Random(3)
    P = []
    for i in range(7):
        y = (i - 3) * 0.07
        P.append(hs.tube(hs.sag((-6, y, rnd.uniform(-0.1, 0.1)), (6, y + rnd.uniform(-0.2, 0.2), rnd.uniform(-0.1, 0.1)), rnd.uniform(0.5, 1.3), n=12), rnd.choice([0.015, 0.02, 0.028]), material="rubber_black", segs=6))
    for sx in (-1, 1):
        P.append(hs.box((0.08, 0.6, 0.3), (sx * 6, 0, 0), material="steel_dark"))
    hs.part("cables", P, bevel=0, do_finish=False)

@module
def canopy():
    """Corrugated canopy on four posts, 6 x 3 m, 3.2 m clear."""
    P = []
    for sx in (-1, 1):
        for sy in (-1, 1):
            P.append(hs.box((0.1, 0.1, 3.2 + (0.25 if sy > 0 else 0)), (sx * 2.9, sy * 1.4, 1.6), material="steel_dark"))
            P.append(hs.box((0.3, 0.3, 0.02), (sx * 2.9, sy * 1.4, 0.01), material="steel_dark"))
    P.append(place(corr(6.2, 3.3, depth=0.03, period=0.18, material="corrugated_light"), (0, 0, 3.36), (5, 0, 0)))
    for sy in (-1, 1):
        P.append(hs.box((6.0, 0.06, 0.12), (0, sy * 1.4, 3.2 + sy * 0.12), material="steel_dark"))
    body = hs.part("canopy", P, bevel=0.003)
    hs.part("canopy_lamp", [hs.box((2.4, 0.06, 0.04), (0, 0, 3.12), material="emit_white")], bevel=0.002, parent=body)
    hs.marker("light_socket", (0, 0, 3.0), parent=body)

@module
def billboard_frame():
    """Lattice frame behind a large sign, 6 x 3 m face, on two legs 3 m tall (sign face added by the scene)."""
    P = []
    for sx in (-1, 1):
        P.append(ibeam(6.2, 0.2, 0.14, loc=(sx * 2.2, 0.25, 3.1), rot=(90, 0, 0)))
        P.append(hs.box((0.06, 0.06, 3.4), (sx * 2.2, 0.9, 1.5), rot=(-25, 0, 0), material="steel_dark"))
        P.append(hs.box((0.5, 0.5, 0.2), (sx * 2.2, 0.25, 0.1), material="concrete"))
    for z in (3.2, 4.6, 6.0):
        P.append(hs.box((6.2, 0.08, 0.08), (0, 0.12, z), material="steel_dark"))
    for i in range(6):
        P.append(hs.box((0.05, 0.05, 3.2), (-2.6 + i * 1.04, 0.14, 4.6), rot=(0, 20 if i % 2 else -20, 0), material="steel_dark"))
    P.append(hs.box((6.3, 0.6, 0.04), (0, -0.25, 2.95), material="grate"))
    P.append(hs.cyl(0.02, 6.3, (0, -0.55, 3.9), (0, 90, 0), segs=8, material="paint_yellow"))
    body = hs.part("billboard", P, bevel=0.003)
    hs.part("billboard_lamps", [hs.box((0.3, 0.12, 0.06), (x, -0.5, 6.35), material="emit_white") for x in (-2, 0, 2)], bevel=0.002, parent=body)

def _festoon(emit):
    rnd = random.Random(11)
    pts = hs.sag((-6, 0, 0), (6, 0, 0), 1.1, n=24)
    P = [hs.tube(pts, 0.012, material="rubber_black", segs=6)]
    B = []
    for i in range(2, 23, 2):
        x, y, z = pts[i]
        P.append(hs.cyl(0.022, 0.06, (x, y, z - 0.04), segs=8, material="plastic_dark"))
        B.append(hs.sphere(0.05, (x, y, z - 0.11), (1, 1, 1.25), segs=10, rings=6, material=emit))
    body = hs.part("festoon", P, bevel=0, do_finish=False)
    hs.part("festoon_bulbs", B, bevel=0, do_finish=False, parent=body)

@module
def festoon_warm(): _festoon("emit_amber")
@module
def festoon_cool(): _festoon("emit_cyan")

def _neon_tube(emit):
    """4 m neon tube on stand-off brackets; origin at centre, tube runs along X, mounts on a wall facing -Y."""
    P = [hs.box((0.03, 0.08, 0.03), (x, 0.04, 0), material="steel_dark") for x in (-1.8, -0.6, 0.6, 1.8)]
    P.append(hs.box((0.12, 0.06, 0.08), (2.05, 0.05, 0), material="plastic_dark"))
    body = hs.part("neon_mount", P, bevel=0.002)
    hs.part("neon_tube", [hs.cyl(0.018, 4.0, (0, 0, 0), (0, 90, 0), segs=10, material=emit)], bevel=0, do_finish=False, parent=body)

for _c in ("cyan", "magenta", "amber", "green", "red", "white"):
    def _mk(c=_c): _neon_tube("emit_" + c)
    _mk.__name__ = "neon_" + _c
    module(_mk)

def _vending(paint, emit, logo):
    P = [hs.box((1.0, 0.8, 1.9), (0, 0, 0.98), material=paint), hs.box((1.04, 0.84, 0.06), (0, 0, 0.03), material="steel_dark"),
         hs.box((1.04, 0.86, 0.1), (0, 0, 1.95), material="steel_dark")]
    hs.groove(P[0], (0.62, 0.06, 1.25), (-0.14, -0.4, 1.15), material="plastic_dark")
    hs.groove(P[0], (0.5, 0.06, 0.2), (-0.14, -0.4, 0.3), material="plastic_dark")
    P.append(hs.box((0.2, 0.02, 0.5), (0.34, -0.41, 1.25), material="steel_bare"))
    P += [hs.box((0.6, 0.02, 0.012), (-0.14, -0.375, 0.62 + i * 0.25), material="steel_bare") for i in range(5)]
    P.append(hs.bolts([(0.34, -0.42, 1.42), (0.34, -0.42, 1.3), (0.3, -0.42, 1.1), (0.38, -0.42, 1.1)], r=0.014, h=0.01, normal=(0, -1, 0)))
    P.append(dec("logo%d" % logo, 0.22, (0.34, -0.401, 1.7), (90, 0, 0)))
    P.append(dec("label2", 0.1, (0.34, -0.401, 0.85), (90, 0, 0)))
    body = hs.part("vending", P, bevel=0.006)
    G = [hs.box((0.6, 0.01, 1.22), (-0.14, -0.365, 1.15), material=emit)]
    rnd = random.Random(logo)
    cols = ["paint_red", "paint_teal", "paint_yellow", "paint_white", "paint_orange"]
    for r in range(5):
        for c in range(6):
            G.append(hs.cyl(0.033, 0.12, (-0.39 + c * 0.1, -0.39, 0.7 + r * 0.25), segs=8, material=rnd.choice(cols)))
    hs.part("vending_glow", G, bevel=0, do_finish=False, parent=body)

@module
def vending_a(): _vending("paint_blue", "emit_white", 1)
@module
def vending_b(): _vending("paint_red", "emit_amber", 2)

@module
def crate_stack():
    """Stacked returnable plastic crates, two columns: ribbed sides, hand holes, a few bottles showing."""
    rnd = random.Random(5)
    P = []
    for col, n in ((0, 5), (1, 3)):
        for i in range(n):
            m = rnd.choice(["paint_blue", "paint_red", "paint_yellow", "paint_teal"])
            cx, cy, cz, rz = col * 0.5 + rnd.uniform(-0.015, 0.015), rnd.uniform(-0.015, 0.015), 0.14 + i * 0.285, rnd.uniform(-3, 3)
            b = hs.box((0.45, 0.33, 0.27), (cx, cy, cz), (0, 0, rz), material=m)
            hs.groove(b, (0.39, 0.27, 0.2), (cx, cy, cz + 0.135), (0, 0, rz), material="plastic_dark")
            for sy in (-1, 1):
                hs.groove(b, (0.12, 0.04, 0.035), (cx, cy + sy * 0.165, cz + 0.07), (0, 0, rz), material="plastic_dark")
                for k in range(5):
                    P.append(hs.box((0.012, 0.008, 0.2), (cx - 0.18 + k * 0.09, cy + sy * 0.168, cz - 0.02), (0, 0, rz), material=m))
            P.append(b)
        top = 0.14 + (n - 1) * 0.285
        for k in range(6):
            P.append(hs.cyl(0.03, 0.2, (col * 0.5 - 0.13 + (k % 3) * 0.13, -0.07 + (k // 3) * 0.14, top + 0.06), segs=8, material=rnd.choice(["glass_dark", "paint_olive", "glass_dark"])))
    hs.part("crates", P, bevel=0.004)

@module
def ground_cables():
    """Service cables snaking 8 m across the deck through a rubber cable ramp."""
    rnd = random.Random(9)
    P = []
    for i in range(4):
        y0 = (i - 1.5) * 0.07
        pts = [(-4 + t * 8 / 16, y0 + 0.35 * math.sin(t * 0.7 + i * 1.3) + rnd.uniform(-0.03, 0.03), 0.022 + (0.05 if 7 <= t <= 9 else 0)) for t in range(17)]
        P.append(hs.tube(pts, rnd.choice([0.018, 0.022, 0.028]), material=rnd.choice(["rubber_black", "rubber_black", "paint_orange", "paint_yellow"]), segs=6))
    P.append(hs.prism([(-0.35, 0), (0.35, 0), (0.2, 0.075), (-0.2, 0.075)], 0.9, (0, 0.45, 0), (90, 0, 0), material="rubber_black"))
    P.append(hs.prism([(-0.16, 0.076), (0.16, 0.076), (0.16, 0.082), (-0.16, 0.082)], 0.86, (0, 0.43, 0), (90, 0, 0), material="paint_yellow"))
    hs.part("ground_cables", P, bevel=0, do_finish=False)

@module
def gas_rack():
    """Rack of six gas bottles with chain and regulator."""
    P = [hs.box((1.3, 0.05, 0.05), (0, -0.2, 0.9), material="steel_dark"), hs.box((1.3, 0.05, 0.05), (0, 0.28, 0.9), material="steel_dark"),
         hs.box((1.3, 0.5, 0.04), (0, 0.04, 0.02), material="chequer_plate")]
    for sx in (-1, 1):
        P.append(hs.box((0.05, 0.05, 1.3), (sx * 0.65, 0.28, 0.65), material="steel_dark"))
        P.append(hs.box((0.05, 0.5, 0.05), (sx * 0.65, 0.04, 0.9), material="steel_dark"))
    cols = ["paint_red", "paint_grey", "paint_blue", "paint_grey", "paint_orange", "paint_white"]
    for i in range(6):
        x = -0.5 + i * 0.2
        P.append(hs.lathe([(0, 0.04), (0.085, 0.04), (0.095, 0.08), (0.095, 1.15), (0.07, 1.28), (0.03, 1.33), (0.03, 1.4), (0, 1.4)], (x, 0.04, 0), segs=14, material=cols[i]))
        P.append(hs.cyl(0.045, 0.1, (x, 0.04, 1.44), segs=10, material="steel_bare"))
    P.append(hs.tube(hs.sag((-0.65, -0.23, 0.9), (0.65, -0.23, 0.9), 0.08, n=10), 0.008, material="steel_bare", segs=5))
    hs.part("gas_rack", P, bevel=0.004)

@module
def window_lit():
    """Lit office window, 2.4 x 1.3 m, with frame, mullions and half-drawn blind; mounts on a wall facing -Y."""
    P = [hs.box((2.5, 0.12, 1.4), (0, 0.06, 0), material="steel_dark")]
    hs.groove(P[0], (2.36, 0.06, 1.26), (0, 0, 0), material="plastic_dark")
    for x in (-0.6, 0.6):
        P.append(hs.box((0.04, 0.05, 1.26), (x, 0.02, 0), material="steel_dark"))
    P += [hs.box((2.36, 0.02, 0.03), (0, 0.035, 0.6 - i * 0.07), (12, 0, 0), material="paint_white") for i in range(7)]
    P.append(hs.box((2.6, 0.2, 0.04), (0, 0.02, -0.72), material="concrete"))
    body = hs.part("window", P, bevel=0.004)
    hs.part("window_glow", [hs.box((2.34, 0.01, 1.24), (0, 0.05, 0), material="emit_amber")], bevel=0, do_finish=False, parent=body)

@module
def mast():
    """Roof antenna mast, 7 m, with dishes, whip aerials and a red obstruction lamp."""
    P = [hs.cyl(0.06, 7.0, (0, 0, 3.5), segs=10, material="steel_bare"), hs.box((0.5, 0.5, 0.06), (0, 0, 0.03), material="steel_dark")]
    for i, (z, a) in enumerate(((5.2, 20), (4.3, 140), (3.5, 250))):
        r = math.radians(a)
        P.append(hs.lathe([(0, 0), (0.2, 0.03), (0.33, 0.1), (0.35, 0.13), (0.33, 0.12), (0.2, 0.05), (0, 0.02)], (math.cos(r) * 0.22, math.sin(r) * 0.22, z), (90, 0, a + 90), segs=18, material="paint_white"))
        P.append(hs.box((0.2, 0.04, 0.04), (math.cos(r) * 0.12, math.sin(r) * 0.12, z), (0, 0, a), material="steel_dark"))
    for dx in (-0.25, 0.25):
        P.append(hs.cyl(0.008, 1.6, (dx, 0, 6.6), segs=5, material="steel_bare"))
    P.append(hs.box((0.6, 0.03, 0.03), (0, 0, 5.9), material="steel_bare"))
    for a in (0, 120, 240):
        r = math.radians(a)
        P.append(hs.tube([(0, 0, 4.8), (math.cos(r) * 1.6, math.sin(r) * 1.6, 0.05)], 0.006, material="steel_bare", segs=4))
    body = hs.part("mast", P, bevel=0.002)
    hs.part("mast_lamp", [hs.sphere(0.07, (0, 0, 7.06), segs=10, rings=6, material="emit_red")], bevel=0, do_finish=False, parent=body)

@module
def beacon_post():
    """Low amber marker light on a striped post, used along plant routes."""
    P = [hs.lathe([(0, 0), (0.1, 0), (0.1, 0.04), (0.06, 0.06), (0.06, 0.55), (0.08, 0.57), (0.08, 0.6), (0, 0.6)], segs=14, material="paint_black"),
         hs.cyl(0.062, 0.1, (0, 0, 0.3), segs=14, material="paint_yellow")]
    body = hs.part("beacon_post", P, bevel=0.003)
    hs.part("beacon_lens", [hs.lathe([(0, 0.6), (0.065, 0.6), (0.06, 0.7), (0.03, 0.74), (0, 0.745)], segs=14, material="emit_amber")], bevel=0, do_finish=False, parent=body)

@module
def litter():
    """A drift of rubbish for kerbs and corners: flattened cartons, cans, a bag."""
    rnd = random.Random(21)
    P = []
    for i in range(7):
        P.append(hs.box((rnd.uniform(0.2, 0.5), rnd.uniform(0.15, 0.35), 0.012), (rnd.uniform(-0.9, 0.9), rnd.uniform(-0.5, 0.5), 0.008 + i * 0.004), (rnd.uniform(-3, 3), rnd.uniform(-3, 3), rnd.uniform(0, 180)), material=rnd.choice(["concrete_panels", "paint_white", "paint_grey"])))
    for i in range(9):
        P.append(hs.cyl(0.033, 0.12, (rnd.uniform(-1.0, 1.0), rnd.uniform(-0.6, 0.6), 0.034), (90, 0, rnd.uniform(0, 180)), segs=8, material=rnd.choice(["paint_red", "paint_teal", "steel_bare", "paint_yellow"])))
    P.append(hs.sphere(0.28, (0.5, 0.2, 0.16), (1.0, 0.8, 0.6), segs=10, rings=6, material="plastic_dark"))
    P.append(hs.sphere(0.22, (0.15, 0.35, 0.13), (1.0, 0.9, 0.6), segs=10, rings=6, material="plastic_dark"))
    hs.part("litter", P, bevel=0, do_finish=False)

@module
def grit():
    """Fine deck debris: chips, shards, bolts, washers, paper scraps and wire offcuts, for dense scatter."""
    rnd = random.Random(77)
    P = []
    for i in range(46):
        x, y = rnd.uniform(-1.1, 1.1), rnd.uniform(-0.7, 0.7)
        k = rnd.random()
        if k < 0.45:   # concrete and rust chips
            sz = (rnd.uniform(0.02, 0.07), rnd.uniform(0.015, 0.05), rnd.uniform(0.008, 0.025))
            P.append(hs.box(sz, (x, y, sz[2] / 2), (rnd.uniform(-12, 12), rnd.uniform(-12, 12), rnd.uniform(0, 180)), material=rnd.choice(["concrete_dark", "concrete_dirty", "rust", "steel_rusty", "concrete_dirty", "rubber_black"])))
        elif k < 0.65:  # bolts and offcuts
            P.append(hs.cyl(rnd.uniform(0.006, 0.014), rnd.uniform(0.03, 0.09), (x, y, 0.012), (90, 0, rnd.uniform(0, 180)), segs=6, material=rnd.choice(["steel_rusty", "steel_dark", "steel_bare"])))
        elif k < 0.9:   # washers and caps
            P.append(hs.cyl(rnd.uniform(0.015, 0.03), 0.006, (x, y, 0.003), (0, 0, 0), segs=10, material=rnd.choice(["steel_dark", "steel_rusty", "paint_red"])))
        else:           # paper and tape scraps
            P.append(hs.box((rnd.uniform(0.05, 0.14), rnd.uniform(0.03, 0.1), 0.003), (x, y, 0.003), (rnd.uniform(-4, 4), rnd.uniform(-4, 4), rnd.uniform(0, 180)), material=rnd.choice(["paint_grey", "concrete_panels", "concrete_dirty"])))
    hs.part("grit", P, bevel=0, do_finish=False)

def sign(name):
    s = SIGNS[name]
    w, h = s["w"], s["h"]
    d = 0.16 if s["style"] == "box" else 0.08
    P = [hs.box((w + 0.08, d, h + 0.08), (0, d / 2, 0), material="steel_dark")]
    hs.groove(P[0], (w, 0.04, h), (0, 0, 0), material="plastic_dark")
    for sx in (-1, 1):
        P.append(hs.box((0.05, 0.3, 0.05), (sx * (w / 2 - 0.15), d + 0.15, h / 2 - 0.1), material="steel_dark"))
        P.append(hs.box((0.05, 0.3, 0.05), (sx * (w / 2 - 0.15), d + 0.15, -h / 2 + 0.1), material="steel_dark"))
    P.append(hs.tube([(w / 2 - 0.2, d, -h / 2), (w / 2 - 0.1, d + 0.2, -h / 2 - 0.3), (w / 2 - 0.15, d + 0.3, -h / 2 - 0.8)], 0.012, material="rubber_black", segs=6))
    body = hs.part("sign", P, bevel=0.004)
    face = hs.decal((0, 0, 1, 1), (w, h), (0, 0.018, 0), (90, 0, 0), material="sign_" + name, offset=0.0)
    hs.part("sign_face", [face], do_finish=False, parent=body)

for n in SIGNS:
    def mk(n=n): sign(n)
    mk.__name__ = "sign_" + n
    module(mk)

if __name__ == "__main__":
    names = sys.argv[1:] or list(MODULES)
    for n in names:
        hs.reset()
        MODULES[n]()
        hs.export(n, ground=0.0 if not n.startswith(("sign_", "cable", "beam", "catwalk", "festoon", "neon_", "window")) else None, ao_dist=1.2 if n in ("crane_gantry",) else 0.6)
