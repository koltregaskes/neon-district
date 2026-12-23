"""Lasher: a four-legged dock machine that locks and cuts container lashings (fleet fork).

Forked from native/art/char_lasher.py. Differences: hydraulic rams are two parts each so they track
their joints; the elbow ram spans the elbow; the rear power pack is its own part; lamps are separate
'lamp_*' parts; every part carries rig metadata (joint axis, limits, shootable group); damaged-state
variants are generated; a rig record is written to machines/data/lasher.rig.json.

Front faces Blender -Y. The machine's own left is +X. Every part is rigid, at identity rotation in the
rest pose, with its origin on its joint pivot.
"""
import sys, os, math, time
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from mlib import *
import mlib

T0 = time.time()
hs.reset()

# ------------------------------------------------------------------ leg (flat frame: X outward, Z up, origin on the yaw axis at hip pitch height)

HIP_Z = 0.80                       # world height of the hip pitch axis
P1 = Vector((0.19, 0, 0))          # hip pitch pin
UA, UL = 30.0, 0.72                # upper leg rise and length
LA, LL = 84.0, 1.00                # lower leg: Ry(LA) turns +X to point down and 6 degrees out
TAIL = 0.15                        # lever above the knee that the knee ram pushes
KNEE = P1 + UL * Vector((math.cos(rad(UA)), 0, math.sin(rad(UA))))
ANK = KNEE + LL * Vector((math.cos(rad(LA)), 0, -math.sin(rad(LA))))
GROUND = -HIP_Z
M_UP = Tr(P1) @ Ry(-UA)
M_LO = Tr(KNEE) @ Ry(LA)
RING_TOP = 0.155                   # top of the slew ring above the pitch axis

def build_hip():
    big, med, raw = [], [], []
    med += [cylz(0.165, 0.02, (0, 0, 0.105), segs=24, mat=DARK), cylz(0.132, 0.04, (0, 0, 0.135), segs=24, mat=BARE)]
    raw += [hs.bolts(ring_pts((0, 0, 0.115), 0.149, 12, "z"), r=0.009, h=0.007, material=BARE)]
    big += [plate([(-0.14, -0.09), (0.0, -0.11), (0.07, -0.09), (0.09, -0.03), (0.09, 0.095), (-0.14, 0.095)], 0.17)]
    cheek = [(-0.14, 0.095), (-0.14, -0.065), (-0.03, -0.112)] + arc(P1.x, 0, 0.092, -105, 75, 8) + [(0.13, 0.095)]
    for s in (-1, 1):
        big.append(plate(cheek, 0.038, s * 0.101))
        raw += [hs.bolts([(-0.10, s * 0.12, 0.055), (-0.10, s * 0.12, -0.03), (0.0, s * 0.12, 0.055), (0.01, s * 0.12, -0.075)], r=0.009, h=0.007, normal=(0, s, 0), material=BARE)]
    # pitch actuator drum on the front-facing side, plain cap on the other
    med += [cyly(0.078, 0.08, (P1.x, -0.16, 0), segs=18, mat=DARK), NOBEV(cyly(0.085, 0.012, (P1.x, -0.14, 0), segs=16, mat=DARK)),
            NOBEV(cyly(0.085, 0.012, (P1.x, -0.178, 0), segs=16, mat=DARK))]
    med += cap((P1.x, -0.20, 0), 0.052, -1) + cap((P1.x, 0.12, 0), 0.06, 1)
    med += [hs.box((0.012, 0.13, 0.11), (-0.144, 0, 0.0), material=DARK)]
    raw += [hs.bolts(hs.grid(2, 2, 0.10, 0.08, (-0.15, 0, 0), (0, 1, 0), (0, 0, 1)), r=0.007, h=0.005, normal=(-1, 0, 0), material=BARE)]
    raw += [tube([(P1.x, -0.165, 0.075), (P1.x - 0.05, -0.165, 0.12), (P1.x - 0.13, -0.11, 0.11), (-0.03, -0.07, 0.098)], 0.012)]
    return asm("hip", (big, 0.007, 1), (med, 0.003, 1), (raw, 0, 0))

def hyd(a, b, r, split=0.56, y_w=0.07, boot=0.0):
    """Hydraulic cylinder from a to b in the XZ plane: barrel, gland, chrome rod, eyes. boot > 0 adds a bellows at the rod end."""
    a, b = Vector(a), Vector(b)
    d = (b - a)
    L = d.length
    u = d / L
    med = [rod(a + u * r, a + u * split * L, r, DARK, 12)]
    raw = [rod(a + u * (split * L - 0.004), a + u * (split * L + 0.03), r * 1.16, BARE, 12),
           rod(a + u * r * 0.2, a + u * (r * 0.2 + 0.02), r * 1.12, BARE, 12),
           cyly(r * 0.85, y_w * 0.55, tuple(a), segs=10, mat=DARK), cyly(r * 0.42, y_w, tuple(a), segs=6, mat=BARE)]
    raw += [rod(a + u * split * L, b - u * r * 0.4, r * 0.5, CHROME, 8)]
    if boot > 0:
        raw.append(bellows(b - u * (boot + r), b - u * r * 0.8, r * 0.75, r * 1.15, 4, segs=10))
    raw += [cyly(r * 0.85, y_w * 0.55, tuple(b), segs=10, mat=DARK), cyly(r * 0.42, y_w, tuple(b), segs=6, mat=BARE)]
    n = Vector((-u.z, 0, u.x))
    pa, pb = a + u * (r + 0.03) + n * r, a + u * (split * L - 0.03) + n * r
    raw += [hs.box((0.022, 0.022, 0.016), tuple(pa), material=BARE), hs.box((0.022, 0.022, 0.016), tuple(pb), material=BARE)]
    raw.append(tube([tuple(pa + n * 0.01), tuple(pb + n * 0.01)], 0.005, BARE, smooth=False, bev=0))
    return med, raw

def build_upper():
    big, med, raw = [], [], []
    L = UL
    web = plate(arc(L, 0, 0.070, -85, 85, 6) + [(0.54, 0.095), (0.30, 0.118), (0.11, 0.108)] + arc(0, 0, 0.088, 100, 262, 8), 0.04)
    hole_y(web, [(0.18, 0.008, 0.048), (0.34, 0.012, 0.044), (0.49, 0.010, 0.036)], YEL)
    big.append(web)
    top = [(0.03, 0.094), (0.11, 0.108), (0.30, 0.118), (0.54, 0.095), (0.67, 0.072)]
    big += [strip(top, 0.014, 0.15), strip([(0.67, -0.070), (0.03, -0.087)], 0.014, 0.15)]
    for x, h in ((0.26, 0.20), (0.415, 0.192), (0.575, 0.158)):
        raw.append(hs.box((0.012, 0.136, h), (x, 0, 0.011), material=YEL))
    med += [cyly(0.078, 0.15, (0, 0, 0), segs=18, mat=DARK), cyly(0.066, 0.13, (L, 0, 0), segs=18, mat=DARK),
            cyly(0.032, 0.158, (0, 0, 0), segs=10, mat=BARE), cyly(0.028, 0.138, (L, 0, 0), segs=10, mat=BARE)]
    # knee ram on top of the boom, pushing the lower leg's tail lever
    # (the ram itself is two separate parts, see knee_ram)
    for s in (-1, 1):
        med.append(plate([(0.15, 0.114), (0.25, 0.118), (0.228, 0.202), (0.20, 0.222), (0.172, 0.202)], 0.014, s * 0.037))
    # hose run along the top flange with strap clips
    for y, rr, mt in ((-0.058, 0.011, RUB), (0.056, 0.009, RUB)):
        raw.append(tube([(0.035, y, 0.085), (0.06, y, 0.118), (0.11, y, 0.132), (0.30, y, 0.142), (0.54, y, 0.119), (0.67, y, 0.096), (0.72, y, 0.078)], rr, mt, res=2))
    for x, z, ry in ((0.13, 0.126, -5), (0.40, 0.132, 5), (0.61, 0.108, 10)):
        raw.append(hs.box((0.024, 0.15, 0.008), (x, 0, z + 0.013), rot=(0, ry, 0), material=BARE))
    raw += [hs.bolts([(x, s * 0.066, z) for x, z in ((0.22, 0.129), (0.46, 0.117), (0.64, 0.091)) for s in (-1, 1)], r=0.007, h=0.005, material=BARE)]
    return xf(asm("upper", (big, 0.006, 1), (med, 0.003, 1), (raw, 0, 0)), M_UP)

KNEE_LIM = (-42.0, 50.0)            # knee flexion about the knee pin, degrees from rest
def knee_ram():
    """Barrel pinned to the upper link's bracket, rod pinned to the lower link's tail lever (leg flat frame)."""
    a = M_UP @ Vector((0.20, 0, 0.19))
    b = M_LO @ Vector((-TAIL, 0, 0))
    cyl, rd, info = ram(a, b, 0.037, y_w=0.08, lc=0.62, lr=0.66)
    lo, hi = ram_range(lambda d: a, lambda d: KNEE + (Ry(d) @ (b - KNEE)), *KNEE_LIM)
    check_ram("knee", info, lo, hi)
    return cyl, rd, info, a, b

def build_lower():
    big, med, raw = [], [], []
    L = LL
    cheek = arc(-TAIL, 0, 0.046, 90, 270, 5) + [(-0.03, -0.098)] + arc(0, 0, 0.098, -100, -80, 2) + [(0.35, -0.082)] + arc(0.36, 0, 0.082, -80, 80, 5) + arc(0, 0, 0.098, 80, 100, 2)
    ch = plate(cheek, 0.032, 0)
    hole_y(ch, [(0.215, 0.0, 0.036)], YEL)
    for s in (-1, 1):
        big.append(copy(ch, Tr(0, s * 0.087, 0)))
        med += cap((0, s * 0.103, 0), 0.062, s)
        raw += [NOBEV(cyly(0.084, 0.008, (0, s * 0.105, 0), segs=16, mat=DARK))]
        raw += [hs.box((0.17, 0.008, 0.016), (0.20, s * 0.105, k * 0.062), rot=(0, k * 2.6, 0), material=YEL) for k in (-1, 1)]
        raw += [hs.box((0.03, 0.006, 0.07), (0.375, s * 0.104, 0), material=BLACK)]
        raw += [hs.bolts([(0.31, s * 0.103, 0.045), (0.31, s * 0.103, -0.045), (0.12, s * 0.103, 0.062), (0.12, s * 0.103, -0.062)], r=0.008, h=0.006, normal=(0, s, 0), material=BARE)]
    bpy.data.objects.remove(ch)
    med += [cyly(0.019, 0.225, (-TAIL, 0, 0), segs=8, mat=BARE), cyly(0.034, 0.14, (-TAIL, 0, 0), segs=10, mat=DARK)]
    # main boom, outer gusset, sliding collar, inner stanchion
    big.append(tbox(0.125, 0.60, (0.148, 0.18), (0.134, 0.146)))
    gus = plate([(0.02, 0.08), (0.06, 0.158), (0.16, 0.162), (0.50, 0.076), (0.50, 0.04), (0.02, 0.04)], 0.03)
    hole_y(gus, [(0.12, 0.116, 0.025), (0.225, 0.103, 0.019)], YEL)
    big.append(gus)
    med += [hs.box((0.05, 0.156, 0.166), (0.612, 0, 0), material=DARK)]
    raw += [hs.box((0.012, 0.166, 0.176), (0.594, 0, 0), material=BARE)]
    big.append(tbox(0.63, 0.94, (0.116, 0.126), (0.096, 0.102), mat=BARE))
    big.append(tbox(0.855, 0.935, (0.112, 0.118), (0.106, 0.112)))
    raw += hazard(Tr(0.895, 0, 0.0585) @ Rx(90), 0.07, 0.09, 2)
    med += [tbox(0.92, 0.985, (0.084, 0.104), (0.068, 0.082), mat=DARK), cyly(0.054, 0.07, (L, 0, 0), segs=14, mat=DARK), cyly(0.024, 0.078, (L, 0, 0), segs=8, mat=BARE)]
    raw += [hs.bolts([(0.68 + i * 0.06, 0, 0.0615 - i * 0.0023) for i in range(4)], r=0.009, h=0.007, material=DARK)]
    # bolted wear plate and hazard blocks on the outer face
    raw += [hs.box((0.26, 0.112, 0.010), (0.43, 0, 0.0795), rot=(0, 2.1, 0), material=DARK)]
    raw += [hs.bolts([(0.33 + i * 0.10, s * 0.042, 0.088 - i * 0.0037) for i in range(3) for s in (-1, 1)], r=0.007, h=0.005, material=BARE)]
    raw += hazard(Tr(0.57, 0, 0.0745) @ Ry(2.1) @ Rx(90), 0.05, 0.11, 2)
    # clamp ram down the inner face
    m, r = hyd((0.25, 0, -0.124), (0.905, 0, -0.082), 0.024, split=0.56, y_w=0.055, boot=0.06)
    med += m; raw += r
    raw += [hs.box((0.045, 0.055, 0.05), (0.25, 0, -0.10), material=DARK), hs.box((0.035, 0.05, 0.04), (0.905, 0, -0.062), material=DARK)]
    # hoses on the front-facing flank
    for z, rr in ((0.034, 0.011), (0.006, 0.009)):
        raw.append(tube([(0.03, -0.112, z + 0.05), (0.13, -0.122, z + 0.02), (0.23, -0.09, z), (0.40, -0.086, z), (0.585, -0.095, z * 0.8), (0.70, -0.085, z * 0.8), (0.85, -0.064, z * 0.6), (0.94, -0.052, z * 0.5)], rr, res=2))
    for x in (0.30, 0.50):
        raw.append(hs.box((0.022, 0.014, 0.07), (x, -0.086 + (x - 0.3) * 0.02, 0.02), material=BARE))
    raw.append(hs.box((0.02, 0.014, 0.055), (0.85, -0.062, 0.012), material=BARE))
    return xf(asm("lower", (big, 0.007, 1), (med, 0.003, 1), (raw, 0, 0)), M_LO)

def octagon(hx, hy, c): return [(hx - c, -hy), (hx, -hy + c), (hx, hy - c), (hx - c, hy), (-hx + c, hy), (-hx, hy - c), (-hx, -hy + c), (-hx + c, -hy)]

FOOT_S = 1.15
def build_foot():
    big, med, raw = [], [], []
    h = (ANK.z - GROUND) / FOOT_S          # ankle height above the sole, before scaling
    # rubber sole: a slab with separate tread bars (no boolean, so the mesh is identical on every run)
    big.append(plan(octagon(0.215, 0.155, 0.065), 0.028, 0.03, RUB))
    hw = lambda x: 0.155 if abs(x) <= 0.15 else 0.155 - (abs(x) - 0.15)
    for x0, x1 in ((-0.215, -0.162), (-0.138, -0.102), (-0.078, -0.042), (-0.018, 0.018), (0.042, 0.078), (0.102, 0.138), (0.162, 0.215)):
        big.append(plan([(x0, -hw(x0)), (x1, -hw(x1)), (x1, hw(x1)), (x0, hw(x0))], 0.02, 0.01, RUB))
    big.append(plan(octagon(0.205, 0.145, 0.06), 0.03, 0.057, YEL))
    dome = hs.cyl(0.115, 0.045, (0, 0, 0.094), segs=8, material=DARK, r2=0.07, rot=(0, 0, 22.5))
    xf(dome, Matrix.Diagonal((1.25, 1.0, 1.0, 1.0)))
    big.append(dome)
    for a in (38, 142, 218, 322):
        g = plate([(0.07, 0.07), (0.20, 0.07), (0.20, 0.08), (0.085, 0.12), (0.07, 0.12)], 0.016, 0, DARK)
        xf(g, Rz(a)); raw.append(g)
    lug = [(-0.078, 0.068), (0.078, 0.068)] + arc(0, h, 0.05, -25, 205, 6)
    for s in (-1, 1):
        big.append(plate(lug, 0.024, s * 0.054, DARK))
        med += cap((0, s * 0.066, h), 0.03, s, n=5, bolt=0.005)
    med.append(cyly(0.018, 0.12, (0, 0, h), segs=8, mat=BARE))
    # toe clamp: two hooked jaws on a cross shaft, with its own short ram
    jaw = [(0.118, 0.078), (0.128, 0.118), (0.168, 0.136), (0.232, 0.122), (0.272, 0.07), (0.274, 0.012), (0.246, 0.006), (0.240, 0.05), (0.212, 0.086), (0.165, 0.094)]
    for s in (-1, 1):
        big.append(plate(jaw, 0.03, s * 0.075, BARE))
    med += [cyly(0.016, 0.21, (0.15, 0, 0.108), segs=8, mat=DARK), hs.box((0.07, 0.11, 0.03), (0.15, 0, 0.084), material=DARK),
            cyly(0.012, 0.15, (0.238, 0, 0.108), segs=8, mat=DARK), hs.box((0.03, 0.12, 0.04), (0.258, 0, 0.035), material=BARE)]
    med.append(hs.box((0.045, 0.21, 0.034), (-0.188, 0, 0.088), material=YEL))
    raw += hazard(Tr(-0.211, 0, 0.088) @ Rz(90), 0.19, 0.026, 4)
    raw += [hs.bolts([(x, s * 0.125, 0.072) for x in (-0.12, 0.0, 0.12) for s in (-1, 1)], r=0.009, h=0.007, material=DARK)]
    return xf(asm("foot", (big, 0.006, 1), (med, 0.003, 1), (raw, 0, 0)), Tr(ANK.x, 0, GROUND) @ Matrix.Scale(FOOT_S, 4))

# ------------------------------------------------------------------ arm (flat frame: X forward, Z up, origin on the shoulder pitch pin)

SH_Z = 1.245
ARM_S = 1.18                      # overall arm scale                       # world height of the shoulder pitch axis
AU, AUL = 60.0, 0.45               # upper arm rise and length
AF, AFL = 56.0, 0.50               # forearm droop and length
ELB = AUL * Vector((math.cos(rad(AU)), 0, math.sin(rad(AU))))
WRI = ELB + AFL * Vector((math.cos(rad(AF)), 0, -math.sin(rad(AF))))
M_AU = Ry(-AU)
M_AF = Tr(ELB) @ Ry(AF)
M_AT = Tr(WRI) @ Ry(AF)
TIP_L, TIP_R = 0.345, 0.62

def build_shoulder():
    big, med, raw = [], [], []
    med += [cylz(0.092, 0.022, (0, 0, -0.124), segs=24, mat=DARK), cylz(0.076, 0.03, (0, 0, -0.098), segs=24, mat=BARE)]
    raw += [hs.bolts(ring_pts((0, 0, -0.113), 0.083, 10, "z"), r=0.006, h=0.005, material=BARE)]
    big.append(hs.box((0.13, 0.15, 0.035), (-0.005, 0, -0.068), material=YEL))
    ck = [(-0.07, -0.085), (0.06, -0.085)] + arc(0, 0, 0.062, -20, 200, 10)
    for s in (-1, 1):
        big.append(plate(ck, 0.026, s * 0.064))
    med += [cyly(0.052, 0.06, (0, 0.107, 0), segs=18, mat=DARK), cyly(0.057, 0.01, (0, 0.092, 0), segs=18, mat=DARK)]
    med += cap((0, 0.137, 0), 0.038, 1, n=5, bolt=0.005) + cap((0, -0.077, 0), 0.042, -1, n=5, bolt=0.005)
    raw.append(tube([(-0.03, 0.115, 0.03), (-0.075, 0.10, 0.0), (-0.08, 0.06, -0.06), (-0.06, 0.04, -0.09)], 0.008))
    return asm("shoulder", (big, 0.005, 1), (med, 0.0025, 1), (raw, 0, 0))

def build_upper_arm():
    big, med, raw = [], [], []
    L = AUL
    med += [cyly(0.054, 0.098, (0, 0, 0), segs=18, mat=DARK), cyly(0.02, 0.104, (0, 0, 0), segs=10, mat=BARE)]
    body = tbox(0.02, 0.36, (0.094, 0.112), (0.082, 0.088))
    cutmany(body, [hs.box((0.20, 0.012, 0.045), (0.19, s * 0.046, 0.0), rot=(0, 0, s * -1.0), material=DARK) for s in (-1, 1)])
    big.append(body)
    fork = stadium(0.15, 0.042, 0.054, 7)
    for s in (-1, 1):
        o = plate(fork, 0.02, s * 0.053)
        xf(o, Tr(L - 0.15, 0, 0)); big.append(o)
        med += cap((L, s * 0.063, 0), 0.04, s, n=5, bolt=0.005)
    med.append(cyly(0.014, 0.13, (L, 0, 0), segs=8, mat=BARE))
    # elbow ram underneath, cable trunk on top
    med += [hs.box((0.04, 0.04, 0.04), (0.07, 0, -0.065), material=DARK)]
    med += [tbox(0.05, 0.33, (0.04, 0.02), (0.036, 0.018), 0.064, 0.052, mat=DARK)]
    raw += [hs.bolts([(0.08 + i * 0.075, 0, 0.0735 - i * 0.0032) for i in range(4)], r=0.005, h=0.004, material=BARE)]
    raw.append(tube([(0.33, 0, 0.052), (0.38, 0.0, 0.075), (L + 0.02, 0.0, 0.085), (L + 0.06, 0, 0.05)], 0.011, res=3))
    raw += [hs.bolts([(x, s * 0.047, z) for x in (0.06, 0.32) for z in (-0.03, 0.03) for s in (-1, 1)], r=0.005, h=0.004, normal=(0, 1, 0), material=BARE)]
    return xf(asm("uarm", (big, 0.005, 1), (med, 0.0025, 1), (raw, 0, 0)), M_AU)

ELB_LIM = (-55.0, 50.0)
def elbow_ram():
    """Barrel pinned under the upper arm, rod pinned to the forearm's rear lug (arm flat frame)."""
    a = M_AU @ Vector((0.07, 0, -0.085))
    b = M_AF @ Vector((-0.035, 0, -0.058))
    cyl, rd, info = ram(a, b, 0.02, y_w=0.045, lc=0.62, lr=0.68)
    lo, hi = ram_range(lambda d: a, lambda d: ELB + (Ry(d) @ (b - ELB)), *ELB_LIM)
    check_ram("elbow", info, lo, hi)
    return cyl, rd, info, a, b

def build_forearm():
    big, med, raw = [], [], []
    L = AFL
    med += [cyly(0.05, 0.084, (0, 0, 0), segs=18, mat=DARK), hs.box((0.05, 0.05, 0.05), (-0.035, 0, -0.058), rot=(0, 0, 0), material=DARK)]
    body = tbox(0.03, 0.32, (0.082, 0.098), (0.074, 0.082))
    cutmany(body, [hs.box((0.008, 0.2, 0.2), (0.22, 0, 0), material=DARK), hs.box((0.15, 0.2, 0.008), (0.12, 0, 0.0), material=DARK)])
    big.append(body)
    med += [cylx(0.05, 0.035, (0.335, 0, 0), segs=16, mat=BARE)]
    raw += [cylx(0.042, 0.07, (0.385, 0, 0), segs=14, mat=DARK), cylx(0.047, 0.014, (0.41, 0, 0), segs=14, mat=DARK)]
    raw += [hs.bolts(ring_pts((0.353, 0, 0), 0.04, 8, "x"), r=0.005, h=0.004, normal=(1, 0, 0), material=DARK)]
    fork = stadium(0.085, 0.036, 0.04, 6)
    for s in (-1, 1):
        o = plate(fork, 0.016, s * 0.043)
        xf(o, Tr(L - 0.085, 0, 0)); big.append(o)
        med += cap((L, s * 0.051, 0), 0.03, s, n=5, bolt=0.004, h=0.012)
    med.append(hs.box((0.03, 0.10, 0.07), (0.425, 0, 0), material=YEL))
    # service loop of hoses along the top to the tool
    for y, rr in ((-0.022, 0.008), (0.0, 0.0065), (0.022, 0.008)):
        raw.append(tube([(0.02, y, 0.06), (0.06, y, 0.062), (0.30, y, 0.052), (0.36, y, 0.064), (0.43, y, 0.062), (L, y * 0.8, 0.066)], rr, res=2))
    med += [hs.box((0.018, 0.075, 0.012), (x, 0, 0.058 - (x - 0.08) * 0.03), material=BARE) for x in (0.09, 0.26)]
    return xf(asm("farm", (big, 0.005, 1), (med, 0.0025, 1), (raw, 0, 0)), M_AF)

def tool_base(med, raw):
    med += [cyly(0.038, 0.066, (0, 0, 0), segs=16, mat=DARK), cyly(0.012, 0.11, (0, 0, 0), segs=8, mat=BARE)]
    med += [tbox(0.0, 0.07, (0.06, 0.06), (0.07, 0.075), mat=DARK)]

def build_driver():
    """Twistlock driver: geared head with a chunky socket and two reaction prongs."""
    big, med, raw = [], [], []
    tool_base(med, raw)
    gb = cylx(0.082, 0.13, (0.135, 0, 0), segs=24, mat=YEL)
    big.append(gb)
    med += [cylx(0.09, 0.016, (0.074, 0, 0), segs=24, mat=DARK), cylx(0.09, 0.018, (0.20, 0, 0), segs=24, mat=DARK)]
    raw += [hs.bolts(ring_pts((0.209, 0, 0), 0.08, 10, "x"), r=0.006, h=0.005, normal=(1, 0, 0), material=BARE)]
    # drive motor piggy-backed on top with a finned can
    med += [cylz(0.046, 0.12, (0.13, 0, 0.13), segs=18, mat=DARK), cylz(0.05, 0.012, (0.13, 0, 0.196), segs=18, mat=BARE)]
    med += [cylz(0.051, 0.006, (0.13, 0, 0.10 + i * 0.022), segs=18, mat=DARK) for i in range(4)]
    raw.append(tube([(0.13, 0, 0.20), (0.10, 0, 0.235), (0.03, 0, 0.21), (-0.02, 0, 0.10)], 0.009))
    sock = hs.lathe([(0.0, 0.208), (0.086, 0.208), (0.086, 0.285), (0.097, 0.295), (0.097, 0.345), (0.0, 0.345)], rot=(0, 90, 0), segs=20, material=BARE)
    cutmany(sock, [hs.box((0.08, 0.105, 0.05), (0.35, 0, 0), material=DARK), cylx(0.04, 0.08, (0.35, 0, 0), segs=12, mat=DARK)])
    big.append(sock)
    raw += [cylx(0.089, 0.02, (0.232, 0, 0), segs=20, mat=BLACK)]
    # torque reaction arm under the head: braces against the corner casting
    big.append(tbox(0.09, 0.33, (0.07, 0.04), (0.055, 0.03), -0.112, -0.118, mat=DARK))
    raw += [hs.box((0.05, 0.08, 0.05), (0.115, 0, -0.088), material=DARK), hs.box((0.035, 0.065, 0.045), (0.335, 0, -0.118), material=YEL)]
    return xf(asm("tool", (big, 0.005, 1), (med, 0.0025, 1), (raw, 0, 0)), M_AT)

def build_lance():
    """Cutting lance: valve block, shrouded barrel, long nozzle with a heat-stained tip and pilot ring."""
    big, med, raw = [], [], []
    tool_base(med, raw)
    big.append(yz([(-0.05, -0.045), (0.05, -0.045), (0.05, 0.03), (0.03, 0.05), (-0.03, 0.05), (-0.05, 0.03)], 0.12, 0.0))
    xf(big[-1], Tr(0.125, 0, 0))
    med += [cylz(0.016, 0.03, (0.10, s * 0.025, 0.062), segs=10, mat=BARE) for s in (-1, 1)]
    med += [cylz(0.022, 0.008, (0.10, s * 0.025, 0.08), segs=6, mat=DARK) for s in (-1, 1)]
    med += [cylx(0.045, 0.03, (0.20, 0, 0), segs=14, mat=DARK)]
    raw += [cylx(0.04 if i % 2 == 0 else 0.032, 0.02, (0.225 + i * 0.02, 0, 0), segs=12, mat=DARK) for i in range(8)]
    raw += [cylx(0.021, 0.14, (0.45, 0, 0), segs=10, mat=BARE), cylx(0.062, 0.008, (0.395, 0, 0), segs=14, mat=DARK), cylx(0.028, 0.02, (0.405, 0, 0), segs=10, mat=DARK)]
    raw += [cylx(0.0215, 0.06, (0.535, 0, 0), segs=10, mat=HEAT), cylx(0.03, 0.02, (0.568, 0, 0), segs=10, mat=HEAT), cylx(0.026, 0.045, (0.5975, 0, 0), segs=10, mat=HEAT, r2=0.012)]
    # oxygen feed pipe with stand-off clamps, gas hoses back to the wrist
    raw.append(tube([(0.17, 0, -0.035), (0.21, 0, -0.055), (0.40, 0, -0.055), (0.50, 0, -0.045), (0.555, 0, -0.03)], 0.008, BARE, res=2))
    raw += [hs.box((0.014, 0.016, 0.06), (x, 0, -0.03), material=DARK) for x in (0.43, 0.515)]
    for s in (-1, 1):
        raw.append(tube([(0.10, s * 0.025, 0.085), (0.07, s * 0.03, 0.11), (0.0, s * 0.025, 0.10), (-0.05, s * 0.022, 0.085)], 0.008, res=3))
    raw += hazard(Tr(0.125, -0.0605, 0.0), 0.10, 0.04, 3) + hazard(Tr(0.125, 0.0605, 0.0), 0.10, 0.04, 3)
    return xf(asm("tool", (big, 0.005, 1), (med, 0.0025, 1), (raw, 0, 0)), M_AT)

# ------------------------------------------------------------------ body

HIPS = {"fl": ((0.53, -0.55), -25.0), "rl": ((0.53, 0.55), 38.0)}      # yaw axis in plan, leg heading from +X
SHO = (0.38, -0.915)                                                    # shoulder yaw axis in plan
MAST = (0.0, -0.53)
DECK = 1.34
HEAD_S = 1.6
HEAD_YAW_Z = DECK + 0.215
HEAD_PITCH_Z = HEAD_YAW_Z + 0.14 * HEAD_S
FAN = (0.0, 0.6175)
LID = 1.44
BEACON = (0.265, 0.835, 1.675)

def build_body():
    big, med, raw = [], [], []          # centre-line items
    lb, lm, lr = [], [], []             # left-hand items, mirrored at the end
    # --- structural frame (dark): rails, cross-members, belly pan, core spine
    lb.append(hs.box((0.10, 1.66, 0.11), (0.23, 0, 0.85), material=DARK))
    raw += [hs.box((0.56, 0.07, 0.07), (0, y, 0.85), material=DARK) for y in (-0.70, -0.24, 0.24, 0.70)]
    raw += [hs.box((0.36, 1.30, 0.02), (0, 0, 0.80), material=DARK)]
    raw += [hs.box((0.40, 0.03, 0.035), (0, y, 0.795), material=DARK) for y in (-0.45, 0.0, 0.45)]
    big.append(hs.box((0.52, 1.60, 0.40), (0, 0, 1.10), material=DARK))

    # --- mid module: yellow shell with chamfered shoulders, clad in bolted cover panels
    big.append(hs.prism([(-0.47, 0.905), (0.47, 0.905), (0.47, 1.21), (0.385, DECK), (-0.385, DECK), (-0.47, 1.21)], 0.72, material=YEL))
    for y0, y1 in ((-0.348, -0.122), (-0.112, 0.112), (0.122, 0.348)):
        lb.append(hs.box((0.018, y1 - y0, 0.25), (0.474, (y0 + y1) / 2, 1.068), material=YEL))
        lr.append(hs.bolts([(0.483, y, z) for y in (y0 + 0.02, y1 - 0.02) for z in (0.963, 1.173)], r=0.008, h=0.006, normal=(1, 0, 0), material=BARE))
    lr += [hs.box((0.016, 0.17, 0.018), (0.486, 0, 1.0 + i * 0.027), rot=(0, -24, 0), material=DARK) for i in range(6)]
    lm += [hs.box((0.008, 0.13, 0.17), (0.484, -0.235, 1.068), material=DARK)]
    lr.append(tube([(0.488, -0.20, 1.01), (0.512, -0.20, 1.03), (0.512, -0.20, 1.11), (0.488, -0.20, 1.13)], 0.008, BARE, smooth=False))
    lr += [hs.box((0.01, 0.05, 0.03), (0.489, -0.265, 1.10), material=BARE), hs.box((0.01, 0.05, 0.03), (0.489, -0.265, 1.04), material=BARE)]
    lm += [cylx(0.04, 0.014, (0.488, 0.235, 1.10), segs=14, mat=BARE), cylx(0.026, 0.02, (0.49, 0.235, 1.10), segs=10, mat=DARK),
           hs.box((0.012, 0.09, 0.04), (0.487, 0.235, 1.005), material=DARK)]
    lr += hazard(Tr(0.471, 0, 0.924) @ Rz(90), 0.68, 0.026, 10)
    nx, nz = 0.837, 0.547
    lb.append(hs.box((0.014, 0.68, 0.125), (0.4275 + nx * 0.003, 0, 1.275 + nz * 0.003), rot=(0, -33.2, 0), material=YEL))
    rail = [(0.4275 + nx * d, y, 1.275 + nz * d) for d, y in ((0.007, -0.29), (0.045, -0.26), (0.045, 0.26), (0.007, 0.29))]
    raw.append(xf(tube(rail, 0.012, BARE, smooth=False, bev=1), MIR))
    for k, (d, yo) in enumerate(((0.03, 0.0), (0.03, 0.0))):
        t = (k - 0.5) * 0.045
        px, pz = 0.4275 + nx * d - nz * t, 1.275 + nz * d + nx * t
        raw.append(tube([(px + nx * 0.03, -0.40, pz + nz * 0.03), (px, -0.375, pz), (px, 0.37, pz)], 0.011, BARE, smooth=False, bev=1))
        raw.append(tube(ring_pts((px, 0.395, pz), 0.025, 8, "x"), 0.008, BARE, closed=True, res=1))
    raw += [hs.box((0.05, 0.03, 0.09), (0.4275 + nx * 0.025, y, 1.275 + nz * 0.025), rot=(0, -33.2, 0), material=DARK) for y in (-0.25, 0.0, 0.25)]
    lr += [hs.bolts([(0.4275 + nx * 0.01 + 0.035 * k * -nz, y, 1.275 + nz * 0.01 + 0.035 * k * nx) for y in (-0.32, 0.0, 0.32) for k in (-1, 1)], r=0.007, h=0.005, normal=(nx, 0, nz), material=BARE)]
    lr.append(tube(ring_pts((0.285, 0.0, 0.785), 0.035, 8, "x"), 0.009, BARE, closed=True, res=1))
    # engine cowl: one clean raised mass over the deck, so the chassis reads as a block from the game camera
    cowl = hs.prism([(-0.41, DECK), (0.41, DECK), (0.41, DECK + 0.09), (0.31, DECK + 0.19), (-0.31, DECK + 0.19), (-0.41, DECK + 0.09)], 0.68, material=YEL)
    big.append(xf(cowl, Tr(0, 0.02, 0)))
    raw += hazard(Tr(0, 0.02, DECK + 0.19) @ Rx(90), 0.56, 0.05, 8)
    # deck: hinged hatch (left), louvred vent and filler cap (right)
    big.append(hs.box((0.27, 0.56, 0.014), (0.225, 0.0, DECK + 0.007), material=YEL))
    raw += [hs.box((0.014, 0.014, 0.022), (0.14, y, DECK + 0.022), material=BARE) for y in (-0.05, 0.05)]
    raw += [hs.box((0.014, 0.12, 0.012), (0.14, 0, DECK + 0.036), material=BARE)]
    raw += [cyly(0.012, 0.09, (0.366, y, DECK + 0.01), segs=8, mat=BARE) for y in (-0.18, 0.18)]
    raw += [hs.bolts(hs.grid(2, 3, 0.225, 0.51, (0.215, 0, DECK + 0.014)), r=0.008, h=0.006, material=BARE)]
    big.append(hs.box((0.27, 0.32, 0.014), (-0.225, 0.11, DECK + 0.007), material=YEL))
    raw += [hs.box((0.20, 0.022, 0.012), (-0.225, 0.11 + (i - 3) * 0.036, DECK + 0.018), rot=(28, 0, 0), material=DARK) for i in range(7)]
    raw += [hs.bolts(hs.grid(2, 2, 0.24, 0.29, (-0.225, 0.11, DECK + 0.014)), r=0.008, h=0.006, material=BARE)]
    med += [cylz(0.05, 0.02, (-0.23, -0.20, DECK + 0.01), segs=14, mat=DARK), cylz(0.04, 0.024, (-0.23, -0.20, DECK + 0.03), segs=12, mat=BARE)]
    raw += [hs.box((0.08, 0.014, 0.012), (-0.23, -0.20, DECK + 0.048), material=BARE)]
    raw += hazard(Tr(-0.23, -0.30, DECK) @ Rx(90), 0.22, 0.04, 5)
    # lifting eyes at the four deck corners
    eye = plate([(-0.055, 0.0), (0.055, 0.0), (0.042, 0.05)] + arc(0, 0.055, 0.036, 20, 160, 5) + [(-0.042, 0.05)], 0.02, 0, DARK)
    hole_y(eye, [(0, 0.057, 0.017)], DARK)
    for sy in (-1, 1):
        lb.append(copy(eye, Tr(0.35, sy * 0.325, DECK - 0.002) @ Rz(90 - sy * 30)))
    bpy.data.objects.remove(eye)

    # --- front module: sloped bonnet carrying the mast, nose with sensor window and work lights
    big.append(yz([(-0.365, 0.905), (-0.365, DECK), (-0.66, DECK), (-0.82, 1.17), (-0.835, 1.0), (-0.78, 0.905)], 0.66))
    lb.append(hs.box((0.016, 0.33, 0.27), (0.332, -0.60, 1.075), material=YEL))
    lr.append(hs.bolts([(0.34, y, z) for y in (-0.745, -0.455) for z in (0.96, 1.19)], r=0.008, h=0.006, normal=(1, 0, 0), material=BARE))
    lr += [hs.box((0.014, 0.20, 0.012), (0.342, -0.60, 1.03 + i * 0.03), material=DARK) for i in range(3)]
    lb.append(hs.box((0.17, 0.25, 0.014), (0.225, -0.515, DECK + 0.007), material=YEL))
    lr.append(hs.bolts(hs.grid(2, 2, 0.14, 0.22, (0.225, -0.515, DECK + 0.014)), r=0.007, h=0.005, material=BARE))
    sn, cs = math.sin(rad(46.7)), math.cos(rad(46.7))
    bc = Vector((0, -0.74 - sn * 0.004, 1.255 + cs * 0.004))
    big.append(hs.box((0.58, 0.205, 0.014), tuple(bc), rot=(46.7, 0, 0), material=YEL))
    for k in range(-2, 3):
        raw.append(hs.box((0.36, 0.02, 0.014), (0, bc.y - cs * k * 0.034 - sn * 0.008, bc.z - sn * k * 0.034 + cs * 0.008), rot=(46.7 + 30, 0, 0), material=DARK))
    raw += [hs.bolts([(sx * 0.265, bc.y - cs * k * 0.08 - sn * 0.007, bc.z - sn * k * 0.08 + cs * 0.007) for sx in (-1, 1) for k in (-1, 1)], r=0.008, h=0.006, normal=(0, -sn, cs), material=BARE)]
    med += [hs.box((0.26, 0.02, 0.10), (0, -0.832, 1.085), rot=(-5, 0, 0), material=DARK), hs.box((0.21, 0.02, 0.055), (0, -0.838, 1.085), rot=(-5, 0, 0), material=GLASS)]
    lm += [cyly(0.045, 0.03, (0.235, -0.834, 1.085), segs=14, mat=BARE), cyly(0.034, 0.036, (0.235, -0.836, 1.085), segs=12, mat=GLASS)]
    # shoulder beam (carries both arm turrets) with gussets and hazard face
    big.append(hs.box((1.0, 0.19, 0.13), (0, -0.915, 1.02), material=DARK))
    big.append(hs.box((0.60, 0.012, 0.10), (0, -1.013, 1.02), material=YEL))
    raw += hazard(Tr(0, -1.019, 1.02), 0.56, 0.07, 8)
    lb.append(plan([(0.33, -0.56), (0.33, -0.83), (0.49, -0.83)], 0.02, 1.075, DARK))
    lm.append(cylz(0.105, 0.008, (SHO[0], SHO[1], 1.087), segs=20, mat=DARK))
    lr.append(tube(ring_pts((0.20, -1.025, 0.985), 0.03, 8, "y"), 0.008, BARE, closed=True, res=1))
    lr.append(hs.bolts([(0.45, -1.011, z) for z in (0.985, 1.055)], r=0.01, h=0.008, normal=(0, -1, 0), material=BARE))

    # --- hip outriggers with yaw motors (left pair, mirrored below)
    oz = HIP_Z + RING_TOP
    for key, ((hx, hy), ang) in HIPS.items():
        sy = -1 if hy < 0 else 1
        c0 = (0.30, sy * 0.40)
        v = Vector((hx - c0[0], hy - c0[1])); Lr = v.length
        a = math.degrees(math.atan2(v.y, v.x))
        o = hs.prism(stadium(Lr, 0.13, 0.172, 8), 0.05, (0, 0, 0), material=DARK)
        xf(o, Tr(c0[0], c0[1], oz + 0.025) @ Rz(a) @ Rx(-90)); lb.append(o)
        lm += [cylz(0.09, 0.10, (hx, hy, oz + 0.10), segs=16, mat=YEL), cylz(0.097, 0.014, (hx, hy, oz + 0.058), segs=16, mat=DARK),
               cylz(0.072, 0.016, (hx, hy, oz + 0.158), segs=14, mat=DARK), cylz(0.03, 0.012, (hx, hy, oz + 0.17), segs=8, mat=BARE)]
        lr.append(hs.bolts(ring_pts((hx, hy, oz + 0.05), 0.138, 10, "z", 18), r=0.01, h=0.008, material=BARE))
        lr.append(tube([(hx - 0.05, hy, oz + 0.155), (hx - 0.12, hy - sy * 0.04, oz + 0.19), (0.37, sy * 0.45, oz + 0.16), (0.33, sy * 0.40, oz + 0.10)], 0.013, res=3))

    # --- rear pack: battery and hydraulics with fins, top fan, accumulators (its own part)
    Bbig, Bmed, Braw, Blb, Blm, Blr = big, med, raw, lb, lm, lr
    big, med, raw, lb, lm, lr = [], [], [], [], [], []
    big.append(hs.box((0.62, 0.485, 0.46), (0, FAN[1], 1.15), material=DARK))
    lid = yz([(0.37, 1.375), (0.865, 1.375), (0.865, 1.415), (0.84, LID), (0.395, LID), (0.37, 1.415)], 0.68)
    hs.cut(lid, cylz(0.19, 0.3, (0, FAN[1], 1.42), segs=28, mat=DARK))
    big.append(lid)
    med.append(hs.lathe([(0.19, 1.39), (0.19, LID + 0.022), (0.204, LID + 0.022), (0.216, LID)], (0, FAN[1], 0), segs=28, material=DARK))
    med += [cylz(0.05, 0.045, (0, FAN[1], 1.405), segs=12, mat=BARE)]
    for i in range(7):
        bl = hs.box((0.125, 0.055, 0.004), (0.11, 0, 0), rot=(24, 0, 0), material=BARE)
        xf(bl, Tr(0, FAN[1], 1.405) @ Rz(i * 360 / 7)); raw.append(bl)
    for r in (0.065, 0.13, 0.195):
        raw.append(tube(ring_pts((0, FAN[1], LID + 0.03), r, 18, "z"), 0.0055, BARE, smooth=False, closed=True, bev=0))
    for i in range(6):
        a = rad(i * 60 + 30)
        raw.append(tube([(0.028 * math.cos(a), FAN[1] + 0.028 * math.sin(a), LID + 0.038), (0.205 * math.cos(a), FAN[1] + 0.205 * math.sin(a), LID + 0.026)], 0.0055, BARE, smooth=False, bev=0))
    raw.append(cylz(0.032, 0.012, (0, FAN[1], LID + 0.04), segs=10, mat=DARK))
    lr.append(hs.bolts([(0.305, FAN[1] + k * 0.215, LID) for k in (-1, 0, 1)], r=0.009, h=0.007, material=BARE))
    # side covers with louvres
    lb.append(hs.box((0.018, 0.42, 0.34), (0.318, FAN[1], 1.165), material=YEL))
    lr += [hs.box((0.016, 0.30, 0.02), (0.33, FAN[1], 1.06 + i * 0.036), rot=(0, -24, 0), material=DARK) for i in range(6)]
    lr.append(hs.bolts([(0.327, FAN[1] + a * 0.19, 1.165 + b * 0.15) for a in (-1, 1) for b in (-1, 1)], r=0.008, h=0.006, normal=(1, 0, 0), material=BARE))
    # rear heat sink between two accumulators
    raw.append(hs.box((0.36, 0.02, 0.38), (0, 0.868, 1.15), material=DARK))
    raw += [hs.box((0.008, 0.055, 0.36), (-0.154 + i * 0.022, 0.90, 1.15), material=BARE) for i in range(15)]
    lb.append(hs.lathe([(0.0, 0.935), (0.04, 0.94), (0.058, 0.97), (0.058, 1.28), (0.04, 1.31), (0.02, 1.318), (0.02, 1.335), (0.0, 1.335)], (0.25, 0.905, 0), segs=14, material=BARE))
    lr += [hs.box((0.135, 0.085, 0.018), (0.25, 0.895, z), material=DARK) for z in (1.01, 1.24)]
    lr.append(tube([(0.25, 0.905, 1.335), (0.25, 0.90, 1.37), (0.21, 0.875, 1.385), (0.18, 0.85, 1.37)], 0.01, res=3))
    # rear bumper with tie-down rings, roll hoop, antenna
    Bbig.append(hs.box((0.78, 0.07, 0.09), (0, 0.915, 0.85), material=DARK))
    Bbig.append(hs.box((0.52, 0.012, 0.07), (0, 0.953, 0.85), material=YEL))
    Braw += hazard(Tr(0, 0.959, 0.85), 0.48, 0.05, 7)
    Blr.append(tube(ring_pts((0.32, 0.96, 0.82), 0.03, 8, "y"), 0.008, BARE, closed=True, res=1))
    raw.append(tube([(-0.30, 0.835, LID), (-0.30, 0.835, 1.55), (-0.265, 0.835, 1.585), (0.265, 0.835, 1.585), (0.30, 0.835, 1.55), (0.30, 0.835, LID)], 0.016, YEL, smooth=False, bev=1))
    lr.append(tube([(0.30, 0.835, 1.52), (0.30, 0.42, LID)], 0.012, YEL, smooth=False, bev=1))
    lr.append(cylz(0.026, 0.012, (0.30, 0.835, LID + 0.006), segs=8, mat=DARK))
    # beacon stalk and cage (the lamp itself is the 'beacon' part)
    bx, by, bz = BEACON
    raw += [cylz(0.016, 0.05, (bx, by, bz - 0.065), segs=8, mat=DARK), cylz(0.042, 0.014, (bx, by, bz - 0.042), segs=12, mat=DARK), cylz(0.042, 0.008, (bx, by, bz + 0.042), segs=12, mat=DARK)]
    for i in range(4):
        a = rad(45 + i * 90)
        raw.append(tube([(bx + 0.038 * math.cos(a), by + 0.038 * math.sin(a), bz - 0.04), (bx + 0.038 * math.cos(a), by + 0.038 * math.sin(a), bz + 0.04)], 0.004, BARE, smooth=False, bev=0))
    raw.append(tube([(-0.265, 0.835, 1.585), (-0.265, 0.835, 1.95)], 0.004, DARK, smooth=False, bev=0))
    raw.append(cylz(0.012, 0.06, (-0.265, 0.835, 1.615), segs=8, mat=DARK))

    pack = asm("pack", (big + sym(lb), 0.008, 1), (med + sym(lm), 0.003, 1), (raw + sym(lr), 0, 0))
    big, med, raw, lb, lm, lr = Bbig, Bmed, Braw, Blb, Blm, Blr
    # what the pack sits on: a cell tray the fitter sees when the pack is shot off
    med += [hs.box((0.50, 0.40, 0.03), (0, FAN[1], 0.925), material=DARK)]
    raw += [hs.box((0.085, 0.36, 0.30), (-0.165 + i * 0.11, FAN[1], 1.105), material=BARE) for i in range(4)]
    raw += [hs.box((0.46, 0.03, 0.02), (0, FAN[1] + k * 0.12, 1.262), material="paint_orange") for k in (-1, 1)]
    raw += [cylz(0.014, 0.03, (-0.165 + i * 0.11, FAN[1] + 0.13, 1.27), segs=6, mat=CHROME) for i in range(4)]
    # --- cable trunk along the deck from the rear pack to the mast
    med.append(hs.box((0.07, 0.72, 0.034), (0.0, -0.01, DECK + 0.017), material=DARK))
    raw += [hs.box((0.094, 0.024, 0.042), (0, y, DECK + 0.019), material=BARE) for y in (-0.32, -0.11, 0.11, 0.32)]
    # --- sensor mast: braced base, column, telescopic upper tube, coiled cable
    mx_, my_ = MAST
    big.append(hs.box((0.24, 0.24, 0.014), (mx_, my_, DECK + 0.007), material=DARK))
    med += [cylz(0.09, 0.022, (mx_, my_, DECK + 0.025), segs=18, mat=DARK), cylz(0.072, 0.13, (mx_, my_, DECK + 0.10), segs=16, mat=YEL),
            cylz(0.08, 0.03, (mx_, my_, DECK + 0.165), segs=16, mat=DARK), cylz(0.05, 0.04, (mx_, my_, DECK + 0.195), segs=12, mat=BARE)]
    raw += [hs.box((0.03, 0.05, 0.03), (mx_ + 0.088, my_, DECK + 0.165), material=BARE)]
    raw += [hs.bolts(ring_pts((mx_, my_, DECK + 0.036), 0.074, 8, "z"), r=0.008, h=0.006, material=BARE)]
    for s in (-1, 1):
        g = plate([(0.0, 0.0), (0.10, 0.0), (0.03, 0.12), (0.0, 0.12)], 0.014, 0, YEL)
        xf(g, Tr(mx_, my_, DECK + 0.014) @ Rz(90 + s * 40) @ Tr(0.06, 0, 0)); raw.append(g)
    raw.append(tube([(mx_, my_ + 0.14, DECK + 0.03), (mx_ + 0.02, my_ + 0.12, DECK + 0.12), (mx_ + 0.03, my_ + 0.09, DECK + 0.20)], 0.012, res=3))
    return asm("body", (big + sym(lb), 0.008, 1), (med + sym(lm), 0.003, 1), (raw + sym(lr), 0, 0)), pack

def build_head():
    """Returns (yaw mesh, pitch mesh, eye mesh), all in world space."""
    mx_, my_ = MAST
    zy, zp = HEAD_YAW_Z, HEAD_YAW_Z + 0.14
    HS = Tr(mx_, my_, zy) @ Matrix.Scale(HEAD_S, 4) @ Tr(-mx_, -my_, -zy)
    big, med, raw = [], [], []
    med += [cylz(0.062, 0.04, (mx_, my_, zy + 0.02), segs=18, mat=DARK), cylz(0.05, 0.012, (mx_, my_, zy - 0.004), segs=16, mat=BARE)]
    big.append(hs.box((0.63, 0.075, 0.032), (mx_, my_, zy + 0.056), material=YEL))
    arm = [(-0.04, zy + 0.04), (0.04, zy + 0.04)] + arc(0, zp, 0.04, -10, 190, 8)
    for s in (-1, 1):
        o = hs.prism(arm, 0.026, material=YEL)
        xf(o, Tr(mx_ + s * 0.30, my_, 0) @ Rz(90)); big.append(o)
        med += cap((mx_ + s * 0.313, my_, zp), 0.028, s, axis="x", n=5, bolt=0.004, h=0.012)
    med += [hs.box((0.10, 0.06, 0.05), (mx_ + 0.12, my_ + 0.06, zy + 0.05), material=DARK)]
    raw.append(tube([(mx_ + 0.12, my_ + 0.09, zy + 0.05), (mx_ + 0.10, my_ + 0.12, zy), (mx_ + 0.04, my_ + 0.06, zy - 0.05)], 0.007))
    yaw = xf(asm("yaw", (big, 0.004, 1), (med, 0.002, 1), (raw, 0, 0)), HS)

    big, med, raw = [], [], []
    W = 0.56
    sec = [(0.075, -0.05), (0.09, 0.0), (0.075, 0.05), (-0.05, 0.056), (-0.092, 0.034), (-0.092, -0.034), (-0.05, -0.056)]
    bar = yz(sec, W)
    xf(bar, Tr(mx_, my_, zp))
    fy = my_ - 0.092
    cutmany(bar, [hs.box((0.335, 0.024, 0.036), (mx_ - 0.085, fy, zp), material=DARK),
                  hs.box((0.006, 0.4, 0.2), (mx_ + 0.10, my_, zp), material=DARK),
                  hs.box((0.2, 0.012, 0.008), (mx_ + 0.19, my_ + 0.09, zp), material=DARK)] +
                 [hs.box((0.012, 0.016, 0.06), (mx_ - 0.20 + i * 0.03, my_ + 0.085, zp), material=DARK) for i in range(8)])
    big.append(bar)
    for s in (-1, 1):
        med += [cylx(0.045, 0.014, (mx_ + s * (W / 2 + 0.006), my_, zp), segs=16, mat=DARK)]
    # brow over the sensor face
    big.append(hs.box((W + 0.01, 0.07, 0.01), (mx_, my_ - 0.075, zp + 0.058), rot=(8, 0, 0), material=YEL))
    # lens cluster on a dark faceplate
    med.append(hs.box((0.16, 0.014, 0.078), (mx_ + 0.185, fy - 0.004, zp), material=DARK))
    for dx, dz, r in ((0.155, 0.0, 0.028), (0.215, 0.018, 0.016), (0.215, -0.02, 0.013), (0.245, 0.0, 0.009)):
        raw += [cyly(r, 0.03, (mx_ + dx, fy - 0.014, zp + dz), segs=12, mat=BARE), cyly(r * 0.78, 0.034, (mx_ + dx, fy - 0.015, zp + dz), segs=10, mat=GLASS)]
    # scanning drum, antenna puck, service cover
    med += [cylz(0.062, 0.012, (mx_ - 0.12, my_, zp + 0.062), segs=18, mat=DARK), cylz(0.05, 0.022, (mx_ - 0.12, my_, zp + 0.079), segs=18, mat=BARE),
            cylz(0.052, 0.03, (mx_ - 0.12, my_, zp + 0.105), segs=18, mat=GLASS), cylz(0.054, 0.014, (mx_ - 0.12, my_, zp + 0.127), segs=18, mat=DARK)]
    raw += [cylz(0.02, 0.006, (mx_ - 0.12, my_, zp + 0.137), segs=8, mat=BARE)]
    med += [cylz(0.035, 0.018, (mx_ + 0.15, my_ + 0.01, zp + 0.065), segs=14, mat=DARK), hs.box((0.11, 0.07, 0.008), (mx_ + 0.03, my_ + 0.01, zp + 0.06), material=DARK)]
    raw += [hs.bolts(hs.grid(2, 2, 0.09, 0.05, (mx_ + 0.03, my_ + 0.01, zp + 0.064)), r=0.005, h=0.004, material=BARE)]
    raw.append(tube([(mx_ + 0.22, my_ + 0.03, zp + 0.056), (mx_ + 0.22, my_ + 0.03, zp + 0.20)], 0.003, DARK, smooth=False))
    raw.append(tube([(mx_ - 0.03, my_ + 0.09, zp - 0.02), (mx_ - 0.03, my_ + 0.14, zp - 0.06), (mx_ - 0.02, my_ + 0.10, zp - 0.13)], 0.008))
    pitch = xf(asm("pitch", (big, 0.004, 1), (med, 0.002, 1), (raw, 0, 0)), HS)
    eye = hs.box((0.325, 0.012, 0.022), (mx_ - 0.085, fy + 0.008, zp), material=AMBER)
    xf(eye, HS)
    return yaw, pitch, eye, tuple(HS @ Vector((mx_ - 0.085, fy + 0.002, zp)))

# ------------------------------------------------------------------ assemble

UP = (0, 0, 1)
body_mesh, pack_mesh = build_body()
PACK_M = Tr(0, FAN[1], 0.92) @ Matrix.Diagonal((1.2, 1.0, 1.3, 1.0)) @ Tr(0, -FAN[1], -0.92)
xf(pack_mesh, PACK_M)
BEACON = tuple(PACK_M @ Vector(BEACON))
body = part("body", body_mesh, (0, 0, 0), group="body")
pack = part("pack", pack_mesh, (0, FAN[1], 0.92), body, group="pack")

yaw, pitch, eye, eye_c = build_head()
p_yaw = part("head_yaw", yaw, (MAST[0], MAST[1], HEAD_YAW_Z), body, axis=UP, limits=(-150, 150), group="head")
p_pitch = part("head_pitch", pitch, (MAST[0], MAST[1], HEAD_PITCH_Z), p_yaw, axis=(1, 0, 0), limits=(-40, 35), group="head")
part("lamp_eye", eye, eye_c, p_pitch, group="head")
mark("eye_socket", (eye_c[0], eye_c[1] - 0.01, eye_c[2]), p_pitch)
lamp = hs.lathe([(0.0, -0.035), (0.03, -0.035), (0.03, 0.02), (0.02, 0.035), (0.0, 0.035)], BEACON, segs=12, material=AMBER)
part("lamp_beacon", lamp, BEACON, pack, group="pack")
mark("beacon_socket", BEACON, pack)
RIG["head"] = {"yaw": "head_yaw", "pitch": "head_pitch", "eye": "eye_socket"}

leg_meshes = [build_hip(), build_upper(), build_lower(), build_foot()]
# seen from the game camera a limb is its width across the pin: the frames are built broad so that each leg
# reads as one bold stroke at playing size (pins and rams lie on the centre plane, so nothing moves)
xf(leg_meshes[0], Matrix.Diagonal((1.0, 1.3, 1.0, 1.0)))
xf(leg_meshes[1], Matrix.Diagonal((1.0, 1.6, 1.0, 1.0)))
xf(leg_meshes[2], Matrix.Diagonal((1.0, 1.6, 1.0, 1.0)))
xf(leg_meshes[3], Matrix.Diagonal((1.0, 1.35, 1.0, 1.0)))
k_cyl, k_rod, k_info, k_a, k_b = knee_ram()
SOLE = Vector((ANK.x, 0, GROUND))
for key, ((hx, hy), ang) in HIPS.items():
    M = Tr(hx, hy, HIP_Z) @ Rz(ang)
    for side, mir in ((key, False), (key[0] + "r", True)):
        MM = MIR @ M if mir else M
        fx = (lambda p, MM=MM: tp(MM, p))
        ax = tuple((MM.to_3x3() @ Vector((0, 1, 0))))
        g = f"leg_{side}"
        hip = part(f"{g}_hip", copy(leg_meshes[0], MM), fx((0, 0, 0)), body, axis=UP, limits=(-55, 55), group=g)
        up = part(f"{g}_upper", copy(leg_meshes[1], MM), fx(P1), hip, axis=ax, limits=(-60, 60), group=g)
        lo = part(f"{g}_lower", copy(leg_meshes[2], MM), fx(KNEE), up, axis=ax, limits=KNEE_LIM, group=g)
        ft = part(f"{g}_foot", copy(leg_meshes[3], MM), fx(ANK), lo, axis=ax, group=g)
        part(f"{g}_ram_cyl", copy(k_cyl, MM), fx(k_a), up, axis=ax, group=g)
        part(f"{g}_ram_rod", copy(k_rod, MM), fx(k_b), lo, axis=ax, group=g)
        mark(f"foot_{side}_tip", fx(SOLE), ft)
        RIG["legs"].append({"id": side, "hip": f"{g}_hip", "upper": f"{g}_upper", "lower": f"{g}_lower", "foot": f"{g}_foot",
                            "sole": g3(fx(SOLE)), "group": g})
        RIG["rams"].append(dict(k_info, cyl=f"{g}_ram_cyl", rod=f"{g}_ram_rod", group=g))
        RIG["detach"][g] = [f"{g}_lower", f"{g}_foot", f"{g}_ram_rod"]
for m in leg_meshes + [k_cyl, k_rod]: bpy.data.objects.remove(m)

arm_common = [build_shoulder(), build_upper_arm(), build_forearm()]
e_cyl, e_rod, e_info, e_a, e_b = elbow_ram()
e_info = {k: (round(v * ARM_S, 5) if isinstance(v, float) else v) for k, v in e_info.items()}
tools = {"l": build_driver(), "r": build_lance()}
xf(arm_common[1], Matrix.Diagonal((1.0, 1.55, 1.0, 1.0)))
xf(arm_common[2], Matrix.Diagonal((1.0, 1.42, 1.0, 1.0)))
for _t in tools.values(): xf(_t, Matrix.Diagonal((1.0, 1.5, 1.0, 1.0)))
pilot = xf(cylx(0.027, 0.016, (0.495, 0, 0), segs=10, mat=AMBER), M_AT)
MA = Tr(SHO[0], SHO[1], SH_Z) @ Rz(-90) @ Matrix.Scale(ARM_S, 4)
TIPDIR = Vector((math.cos(rad(AF)), 0, -math.sin(rad(AF))))
for side, mir, tip in (("l", False, TIP_L), ("r", True, TIP_R)):
    MM = MIR @ MA if mir else MA
    fx = (lambda p, MM=MM: tp(MM, p))
    ax = (1, 0, 0)
    g = f"arm_{side}"
    sh = part(f"{g}_shoulder", copy(arm_common[0], MM), fx((0, 0, -0.135)), body, axis=UP, limits=(-70, 70), group=g)
    ua = part(f"{g}_upper", copy(arm_common[1], MM), fx((0, 0, 0)), sh, axis=ax, limits=(-70, 60), group=g)
    fa = part(f"{g}_fore", copy(arm_common[2], MM), fx(ELB), ua, axis=ax, limits=ELB_LIM, group=g)
    t = tools[side]; xf(t, MM)
    tl = part(f"{g}_tool", t, fx(WRI), fa, axis=ax, limits=(-60, 60), group=g)
    part(f"{g}_ram_cyl", copy(e_cyl, MM), fx(e_a), ua, axis=ax, group=g)
    part(f"{g}_ram_rod", copy(e_rod, MM), fx(e_b), fa, axis=ax, group=g)
    mark(f"tool_{side}_tip", fx(WRI + tip * TIPDIR), tl)
    RIG["arms"].append({"id": side, "shoulder": f"{g}_shoulder", "upper": f"{g}_upper", "fore": f"{g}_fore", "tool": f"{g}_tool",
                        "tip": g3(fx(WRI + tip * TIPDIR)), "group": g})
    RIG["rams"].append(dict(e_info, cyl=f"{g}_ram_cyl", rod=f"{g}_ram_rod", group=g))
    RIG["detach"][g] = [f"{g}_fore", f"{g}_tool", f"{g}_ram_rod"]
    if side == "r":
        part("lamp_lance", copy(pilot, MM), fx(M_AT @ Vector((0.495, 0, 0))), tl, group=g)
        RIG["detach"][g].append("lamp_lance")
for m in arm_common + [e_cyl, e_rod, pilot]: bpy.data.objects.remove(m)
RIG["detach"]["head"] = ["head_pitch", "lamp_eye"]
RIG["detach"]["pack"] = ["pack", "lamp_beacon"]

# ------------------------------------------------------------------ checks and export

for n, p in PIVOTS: print(f"PIVOT {n:18s} {p}")
dmg = {g: {"hits": 3, "radius": 0.075, "depth": 0.016} for g in RIG["groups"]}
dmg["body"] = {"hits": 9, "radius": 0.10, "depth": 0.022}
dmg["pack"] = {"hits": 5, "radius": 0.10, "depth": 0.025}
LEGSHAPE = lambda g: {"hp": 140, "armour": 0.35, "weak": False, "shape": "capsule", "shape_from": [g + "_lower", g + "_foot"]}
BODY = {
    "radius": 1.25, "height": 1.95, "mass": 900.0, "max_speed": 2.4, "turn_rate": 1.1,
    "degraded": {"leg_lost": {"max_speed": 0.35, "turn_rate": 0.45}},
    # what the legs can do without a foot sliding; a fight picks its speeds inside one of these
    "gaits": {"walk": {"max_speed": 2.4, "turn_rate": 1.1},
              "bound": {"max_speed": 12.0, "turn_rate": 0.0, "min_distance": 2.4, "windup_ticks": 50, "action": "ram"}},
    "parts": {
        "body": {"hp": 420, "armour": 0.6, "weak": False},
        "pack": {"hp": 110, "armour": 0.15, "weak": True},
        "head": {"hp": 70, "armour": 0.0, "weak": True},
        "leg_fl": LEGSHAPE("leg_fl"), "leg_fr": LEGSHAPE("leg_fr"), "leg_rl": LEGSHAPE("leg_rl"), "leg_rr": LEGSHAPE("leg_rr"),
        "arm_l": {"hp": 90, "armour": 0.2, "weak": False, "shape_from": ["arm_l_fore", "arm_l_tool"]},
        "arm_r": {"hp": 90, "armour": 0.2, "weak": False, "shape_from": ["arm_r_fore", "arm_r_tool"]},
    },
    "actions": {
        "lance": {"windup_ticks": 38, "active_ticks": 10, "recover_ticks": 44, "reach": 3.1, "arc_deg": 36},
        "slam": {"windup_ticks": 54, "active_ticks": 10, "recover_ticks": 64, "reach": 2.6, "arc_deg": 130},
        "ram": {"windup_ticks": 50, "active_ticks": 16, "recover_ticks": 50, "reach": 2.2, "arc_deg": 40, "lunge_speed": 12.0},
        # one-phase actions: the phase is "active" and its progress runs from 0 to 1 once
        "stagger": {"windup_ticks": 0, "active_ticks": 50, "recover_ticks": 0, "reach": 0.0, "arc_deg": 0},
        "spawn": {"windup_ticks": 0, "active_ticks": 64, "recover_ticks": 0, "reach": 0.0, "arc_deg": 0},
        "shutdown": {"windup_ticks": 0, "active_ticks": 100, "recover_ticks": 0, "reach": 0.0, "arc_deg": 0},
    },
    "sockets": ["eye_socket", "beacon_socket", "tool_l_tip", "tool_r_tip"],
}
finalize("lasher", budget={"triangles": 110000, "parts": 48, "surfaces": 190}, damage_groups=dmg, body=BODY)
print(f"TIME {time.time() - T0:.1f}s")
