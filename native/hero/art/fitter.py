"""The fitter: player character. A maintenance fitter in sealed industrial work armour.

Rigid part tree (origins are joint pivots, all parts at identity rotation in the rest pose):
  pelvis
    torso -> head, arm_?_upper -> arm_?_fore -> hand_? (-> weapon on the right), backpack
    leg_?_upper -> leg_?_lower -> foot_?
Front is Blender -Y, so the character's LEFT is +X and RIGHT is -X.

Method: every limb is a lofted "Form" (superellipse cross-sections interpolated along an axis),
and every armour plate is a thick shell lifted off that form, so plates follow the anatomy.
Limbs are built once in a canonical upright frame on the left, then posed and mirrored.
"""
import sys, os, math, time
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "..", "..", "art", "lib"))   # the shared hard-surface library (imported, never edited here)
import hs, bpy, bmesh
from mathutils import Vector, Matrix

T0 = time.time()
hs.reset()

ORANGE, GREY, CLOTH, DARK, BARE = "paint_fitter", "paint_grey", "armour_cloth", "steel_dark", "steel_bare"
RUB, GLASS, CYAN, AMBER = "rubber_black", "glass_dark", "emit_cyan", "emit_amber"
rad = math.radians

# ------------------------------------------------------------------ small helpers

def flat(x):
    out = []
    for i in x if isinstance(x, (list, tuple)) else [x]:
        if isinstance(i, (list, tuple)):
            out += flat(i)
        elif i is not None:
            out.append(i)
    return out

INNER = "__inner"   # marker slot for the hidden inside faces of plates; they are deleted before the part is finished

def new(bm, material, name="m", inner=None):
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    for f in inner or []:
        f.material_index = 1
    o = hs._new(name, bm, material)
    if inner:
        o.data.materials.append(hs.mat(INNER))
    return o

def strip_inner(o):
    """Remove the marked inside faces (kept until now so the boolean cuts had closed solids to work on)."""
    names = [m.name for m in o.data.materials]
    if INNER not in names:
        return o
    k = names.index(INNER)
    bm = bmesh.new()
    bm.from_mesh(o.data)
    bmesh.ops.delete(bm, geom=[f for f in bm.faces if f.material_index == k], context="FACES")
    bm.to_mesh(o.data)
    bm.free()
    o.data.materials.pop(index=k)   # pop() itself shifts the higher face indices down
    return o

def xf(objs, M):
    """Transform mesh data of objs in place (handles mirroring)."""
    for o in flat(objs):
        o.data.transform(M)
        if M.determinant() < 0:
            o.data.flip_normals()
    return objs

def cp(objs):
    return [hs.dup(o) for o in flat(objs)]

def Rot(axis, deg, about=(0, 0, 0)):
    a = Vector(about)
    return Matrix.Translation(a) @ Matrix.Rotation(rad(deg), 4, axis) @ Matrix.Translation(-a)

MIRROR = Matrix.Scale(-1, 4, (1, 0, 0))

def _herm(xs, ys, x):
    n = len(xs)
    if x <= xs[0]: return ys[0]
    if x >= xs[-1]: return ys[-1]
    i = 0
    while xs[i + 1] < x: i += 1
    def m(k):
        if k == 0: return (ys[1] - ys[0]) / (xs[1] - xs[0])
        if k == n - 1: return (ys[-1] - ys[-2]) / (xs[-1] - xs[-2])
        return (ys[k + 1] - ys[k - 1]) / (xs[k + 1] - xs[k - 1])
    h = xs[i + 1] - xs[i]
    t = (x - xs[i]) / h
    t2, t3 = t * t, t * t * t
    return (2 * t3 - 3 * t2 + 1) * ys[i] + (t3 - 2 * t2 + t) * h * m(i) + (-2 * t3 + 3 * t2) * ys[i + 1] + (t3 - t2) * h * m(i + 1)

def safe_cut(target, make_cutter, tries=4):
    """hs.cut with a guard: the exact solver occasionally returns an empty mesh. make_cutter(k) builds the cutter,
    nudged a little differently for each retry k; if every try fails the plate is left uncut."""
    for k in range(tries):
        keep = target.data.copy()
        n0 = len(target.data.polygons)
        hs.cut(target, make_cutter(k))
        if len(target.data.polygons) >= n0:
            bpy.data.meshes.remove(keep)
            return target
        bad = target.data
        target.data = keep
        bpy.data.meshes.remove(bad)
    print("  WARNING: a panel-line cut failed and was skipped")
    return target

def groove(target, size, loc, rot=(0, 0, 0), material=DARK):
    return safe_cut(target, lambda k: hs.box(size, (loc[0] + k * 0.0007, loc[1] + k * 0.0005, loc[2] + k * 0.0003), rot, material=material))

def S(z, rx, rf, rb=None, n=None, cx=None, cy=None):
    """One cross-section: height, half width, front depth, back depth, squareness, centre."""
    return (z, rx, rf, rb, n, cx, cy)

class Form:
    """A lofted volume. Angles in degrees: 0 = +X, -90 = front (-Y), 90 = back, 180 = -X."""
    def __init__(s, secs, cx=0.0, cy=0.0, n=2.3, M=None):
        g = lambda q, i, d: q[i] if q[i] is not None else d
        s.zs = [q[0] for q in secs]
        s.rx = [q[1] for q in secs]
        s.rf = [q[2] for q in secs]
        s.rb = [g(q, 3, q[2]) for q in secs]
        s.n = [g(q, 4, n) for q in secs]
        s.cx = [g(q, 5, cx) for q in secs]
        s.cy = [g(q, 6, cy) for q in secs]
        s.M, s.z0, s.z1, s._c = M, s.zs[0], s.zs[-1], {}

    def par(s, z):
        z = min(max(z, s.z0), s.z1)
        k = round(z, 5)
        if k not in s._c:
            s._c[k] = tuple(_herm(s.zs, a, z) for a in (s.rx, s.rf, s.rb, s.n, s.cx, s.cy))
        return s._c[k]

    def pt(s, z, a, off=0.0):
        rx, rf, rb, n, cx, cy = s.par(z)
        t = rad(a)
        c, sn, e = math.cos(t), math.sin(t), 2.0 / n
        x = max(rx + off, 1e-4) * math.copysign(abs(c) ** e, c)
        y = max((rb if sn > 0 else rf) + off, 1e-4) * math.copysign(abs(sn) ** e, sn)
        p = Vector((cx + x, cy + y, z))
        return s.M @ p if s.M else p

    def nrm(s, z, a):
        dz = 0.004
        da = s.pt(z, a + 2) - s.pt(z, a - 2)
        dv = s.pt(min(z + dz, s.z1), a) - s.pt(max(z - dz, s.z0), a)
        n = da.cross(dv).normalized()
        if n.dot(s.pt(z, a, 0.01) - s.pt(z, a)) < 0:
            n = -n
        return n

    def top(s, x, y, zlo):
        """Height of the upper surface above (x, y), searched upward from zlo."""
        lo, hi = zlo, s.z1
        for _ in range(26):
            mid = (lo + hi) / 2
            rx, rf, rb, n, cx, cy = s.par(mid)
            dy = y - cy
            if (abs(x - cx) / rx) ** n + (abs(dy) / (rb if dy > 0 else rf)) ** n < 1: lo = mid
            else: hi = mid
        return lo

    def mesh(s, material, segs=20, nz=10, z0=None, z1=None, off=0.0, zs=None, name="form"):
        z0 = s.z0 if z0 is None else z0
        z1 = s.z1 if z1 is None else z1
        zs = zs or [z0 + (z1 - z0) * j / nz for j in range(nz + 1)]
        bm = bmesh.new()
        rings = [[bm.verts.new(s.pt(z, -180 + 360 * i / segs, off)) for i in range(segs)] for z in zs]
        for a, b in zip(rings, rings[1:]):
            for i in range(segs):
                j = (i + 1) % segs
                bm.faces.new((a[i], a[j], b[j], b[i]))
        bm.faces.new(rings[0])
        bm.faces.new(rings[-1])
        return new(bm, material, name)

    def shell(s, z0, z1, a0, a1, off, thick, material, nu=10, nv=5, closed=False, prof=None, ch=0.0, name="shell", keep_inner=False):
        """A plate with real thickness standing 'off' proud of the form. a0/a1 may be functions of t (0..1 along z).
        prof(u, t) adds extra outward relief; ch chamfers the four corners by that many degrees."""
        f0 = a0 if callable(a0) else (lambda t: a0)
        f1 = a1 if callable(a1) else (lambda t: a1)
        bm = bmesh.new()
        O, I = [], []
        cols = nu if closed else nu + 1
        for j in range(nv + 1):
            t = j / nv
            z = z0 + (z1 - z0) * t
            A0, A1 = f0(t), f1(t)
            if ch and j in (0, nv):
                A0, A1 = A0 + ch, A1 - ch
            ro, ri = [], []
            for i in range(cols):
                u = i / nu
                a = A0 + (A1 - A0) * u
                e = prof(u, t) if prof else 0.0
                ro.append(bm.verts.new(s.pt(z, a, off + thick + e)))
                ri.append(bm.verts.new(s.pt(z, a, off)))
            O.append(ro)
            I.append(ri)
        rng = range(cols) if closed else range(cols - 1)
        inner = []
        for j in range(nv):
            for i in rng:
                k = (i + 1) % cols
                bm.faces.new((O[j][i], O[j][k], O[j + 1][k], O[j + 1][i]))
                inner.append(bm.faces.new((I[j][i], I[j + 1][i], I[j + 1][k], I[j][k])))
        for i in rng:
            k = (i + 1) % cols
            bm.faces.new((O[0][i], I[0][i], I[0][k], O[0][k]))
            bm.faces.new((O[nv][i], O[nv][k], I[nv][k], I[nv][i]))
        if not closed:
            for j in range(nv):
                bm.faces.new((O[j][0], O[j + 1][0], I[j + 1][0], I[j][0]))
                bm.faces.new((O[j][-1], I[j][-1], I[j + 1][-1], O[j + 1][-1]))
        return new(bm, material, name, inner=inner if keep_inner is False else None)

    def band(s, z0, z1, off, thick, material, nu=24, nv=1, prof=None):
        return s.shell(z0, z1, -180, 180, off, thick, material, nu=nu, nv=nv, closed=True, prof=prof)

    def hline(s, plate, z, a0, a1, top, w=0.004, d=0.004, nu=12):
        """Panel line around the form at height z, cut into a plate whose outer face is 'top' proud."""
        return safe_cut(plate, lambda k: s.shell(z - w / 2 + k * 0.0007, z + w / 2 + k * 0.0007, a0 - k * 0.3, a1 + k * 0.3, top - d, 0.03, DARK, nu=nu, nv=1, keep_inner=True))

    def vline(s, plate, a, z0, z1, top, wd=1.6, d=0.004, nv=6):
        return safe_cut(plate, lambda k: s.shell(z0 - k * 0.0013, z1 + k * 0.0011, a - wd / 2 + k * 0.23, a + wd / 2 + k * 0.23, top - d, 0.03, DARK, nu=1, nv=nv, keep_inner=True))

    def path(s, zas, off):
        """Points and outward normals along [(z, angle), ...]."""
        return [s.pt(z, a, off) for z, a in zas], [s.nrm(z, a) for z, a in zas]

def smooth(pts, n=6):
    """Catmull-Rom resample of a polyline."""
    P = [Vector(p) for p in pts]
    out = []
    for i in range(len(P) - 1):
        p0, p1, p2, p3 = P[max(i - 1, 0)], P[i], P[i + 1], P[min(i + 2, len(P) - 1)]
        for k in range(n):
            t = k / n
            out.append(0.5 * ((2 * p1) + (-p0 + p2) * t + (2 * p0 - 5 * p1 + 4 * p2 - p3) * t * t + (-p0 + 3 * p1 - 3 * p2 + p3) * t ** 3))
    out.append(P[-1])
    return out

def circ(r, k=12):
    return [(r * math.cos(2 * math.pi * i / k), r * math.sin(2 * math.pi * i / k)) for i in range(k)]

def rect(w, t, mid=3):
    """Strap profile: width w across, thickness t rising along the normal. The extra points across the top
    keep the middle of the face off the baked edge-wear mask, so a narrow painted strap is not all bare metal."""
    top = [(w / 2 - w * (i + 1) / (mid + 1), t) for i in range(mid)]
    return [(-w / 2, 0), (w / 2, 0), (w / 2, t)] + top + [(-w / 2, t)]

def sweep(pts, prof, material, normals=None, scales=None, up=(0, 0, 1), name="sweep"):
    """Sweep a closed 2D profile along a path. u runs across (tangent x normal), v along the normal."""
    P = [Vector(p) for p in pts]
    n = len(P)
    bm = bmesh.new()
    rings = []
    prev = None
    for i in range(n):
        t = (P[min(i + 1, n - 1)] - P[max(i - 1, 0)]).normalized()
        if normals is not None:
            nn = Vector(normals[i])
        elif prev is None:
            nn = Vector(up)
            if abs(nn.dot(t)) > 0.9:
                nn = Vector((1, 0, 0))
        else:
            nn = prev
        nn = (nn - t * nn.dot(t)).normalized()
        prev = nn
        b = t.cross(nn)
        sc = scales[i] if scales else 1.0
        rings.append([bm.verts.new(P[i] + b * (u * sc) + nn * (v * sc)) for u, v in prof])
    k = len(prof)
    for a, c in zip(rings, rings[1:]):
        for j in range(k):
            bm.faces.new((a[j], a[(j + 1) % k], c[(j + 1) % k], c[j]))
    bm.faces.new(rings[0])
    bm.faces.new(rings[-1])
    return new(bm, material, name)

def hose(pts, r, material, k=10, rib=0.0):
    """Round tube; rib > 0 makes it corrugated."""
    sc = [1.0 - rib * (i % 2) for i in range(len(pts))] if rib else None
    return sweep(pts, circ(r, k), material, scales=sc)

def rod(p0, p1, r, material, k=12, r2=None):
    p0, p1 = Vector(p0), Vector(p1)
    o = hs.cyl(r, (p1 - p0).length, segs=k, material=material, r2=r2)
    q = Vector((0, 0, 1)).rotation_difference((p1 - p0).normalized())
    o.data.transform(Matrix.Translation((p0 + p1) / 2) @ q.to_matrix().to_4x4())
    return o

def aim(objs, loc, d):
    """Move things built along +Z at the origin so that +Z points along d at loc."""
    q = Vector((0, 0, 1)).rotation_difference(Vector(d).normalized())
    return xf(objs, Matrix.Translation(Vector(loc)) @ q.to_matrix().to_4x4())

def place(objs, p, n, up=(0, 0, 1)):
    """Sit a prefab (built at the origin, its outside face towards -Y, +Z up) on a surface point with normal n."""
    n = Vector(n).normalized()
    u = Vector(up)
    u = (u - n * u.dot(n)).normalized()
    x = (-n).cross(u)
    M = Matrix(((x.x, -n.x, u.x, p[0]), (x.y, -n.y, u.y, p[1]), (x.z, -n.z, u.z, p[2]), (0, 0, 0, 1)))
    return xf(objs, M)

def bolt(p, n, r=0.006, h=0.004, material=BARE):
    return hs.bolts([tuple(p)], r=r, h=h, normal=tuple(n), material=material)

def _frame(pole):
    w = Vector(pole).normalized()
    v = Vector((0, 1, 0))
    if abs(w.dot(v)) > 0.95:
        v = Vector((0, 0, 1))
    v = (v - w * v.dot(w)).normalized()
    return v.cross(w), v, w

def dome_pt(c, radii, pole, th, ph, extra=0.0):
    """Point and normal on an ellipsoid, th degrees away from the pole direction, at azimuth ph."""
    u, v, w = _frame(pole)
    th, ph = rad(th), rad(ph)
    d = w * math.cos(th) + (u * math.cos(ph) + v * math.sin(ph)) * math.sin(th)
    p = Vector(c) + Vector((d.x * (radii[0] + extra), d.y * (radii[1] + extra), d.z * (radii[2] + extra)))
    return p, Vector((d.x / radii[0], d.y / radii[1], d.z / radii[2])).normalized()

def dome(c, radii, pole, spread, thick, material, nphi=24, nth=5, th0=None, name="dome"):
    """A cap of an ellipsoid shell around 'pole'. spread (and th0, for a ring) may be functions of azimuth."""
    sp = spread if callable(spread) else (lambda ph: spread)
    t0 = (th0 if callable(th0) else (lambda ph: th0)) if th0 is not None else None
    bm = bmesh.new()
    O, I = [], []
    for j in range(0 if t0 else 1, nth + 1):
        ro, ri = [], []
        for i in range(nphi):
            ph = 360 * i / nphi
            a = t0(ph) if t0 else 0.0
            th = a + (sp(ph) - a) * j / nth
            ro.append(bm.verts.new(dome_pt(c, radii, pole, th, ph)[0]))
            ri.append(bm.verts.new(dome_pt(c, radii, pole, th, ph, -thick)[0]))
        O.append(ro)
        I.append(ri)
    inner = []
    for R, flip in ((O, False), (I, True)):
        for a, b in zip(R, R[1:]):
            for i in range(nphi):
                k = (i + 1) % nphi
                f = bm.faces.new((a[i], a[k], b[k], b[i]))
                if flip:
                    inner.append(f)
    for i in range(nphi):
        k = (i + 1) % nphi
        bm.faces.new((O[-1][i], O[-1][k], I[-1][k], I[-1][i]))
    if t0:
        for i in range(nphi):
            k = (i + 1) % nphi
            bm.faces.new((O[0][i], I[0][i], I[0][k], O[0][k]))
    else:
        po = bm.verts.new(dome_pt(c, radii, pole, 0, 0)[0])
        pi = bm.verts.new(dome_pt(c, radii, pole, 0, 0, -thick)[0])
        for i in range(nphi):
            k = (i + 1) % nphi
            bm.faces.new((po, O[0][i], O[0][k]))
            inner.append(bm.faces.new((pi, I[0][k], I[0][i])))
    return new(bm, material, name, inner=inner)

def squarish(s, aspect=1.0):
    """Spread function giving a rounded-rectangle outline of half-angle s."""
    return lambda ph: s / max(abs(math.cos(rad(ph))), abs(math.sin(rad(ph))) / aspect, 1e-3) ** 0.8

def mkpart(name, hard, soft, pivot, parent=None, bevel=0.003):
    """Hard pieces are bevelled, soft pieces (cloth, hoses, bolts) are not; then one rigid part."""
    objs = []
    hard, soft = flat(hard), flat(soft)
    if hard:
        H = strip_inner(hs.join(hard, name + "_h"))
        hs.finish(H, bevel=bevel, segs=1)
        objs.append(H)
    if soft:
        objs.append(hs.join(soft, name + "_s"))
    nh = sum(len(p.vertices) - 2 for p in objs[0].data.polygons) if hard else 0
    o = hs.part(name, objs, pivot=tuple(pivot), parent=parent, bevel=0)
    tris = sum(len(p.vertices) - 2 for p in o.data.polygons)
    print(f"  part {name:12s} tris={tris:6d} (hard {nh:5d}) pivot=({pivot[0]:+.3f}, {pivot[1]:+.3f}, {pivot[2]:+.3f})")
    return o

def pouch(w, h, d, body=CLOTH, flap=GREY):
    """Belt/rig pouch prefab at the origin: back at y=0, front towards -Y."""
    return [hs.box((w, d, h), (0, -d / 2, 0), material=body),
            hs.box((w + 0.006, d + 0.006, h * 0.42), (0, -d / 2 - 0.002, h * 0.33), rot=(-6, 0, 0), material=flap),
            hs.box((0.012, 0.006, h * 0.5), (0, -d - 0.004, h * 0.12), material=RUB),
            hs.box((0.016, 0.006, 0.012), (0, -d - 0.006, -h * 0.08), material=BARE)]

def disc(r, w, material=DARK, hub=BARE, nb=6, segs=20):
    """Exo joint actuator prefab along +Z from z=0: housing, hub cap and a bolt circle."""
    hard = [hs.lathe([(0, 0), (r * 0.86, 0), (r, w * 0.18), (r, w * 0.72), (r * 0.82, w * 0.9), (r * 0.5, w * 0.9), (r * 0.5, w), (0, w)], segs=segs, material=material),
            hs.cyl(r * 0.36, w * 0.2, (0, 0, w * 1.02), segs=12, material=hub)]
    soft = [hs.bolts([(r * 0.68 * math.cos(2 * math.pi * i / nb), r * 0.68 * math.sin(2 * math.pi * i / nb), w * 0.88) for i in range(nb)], r=r * 0.1, h=0.004)]
    return hard, soft

# ------------------------------------------------------------------ landmarks (canonical, metres)

HIPC = Vector((0, 0, 0.98))
WAIST = Vector((0, 0, 1.12))
NECK = Vector((0, 0, 1.545))
SH = Vector((0.2, 0, 1.47))      # shoulder joint (left)
EL = Vector((0.2, 0, 1.17))
WR = Vector((0.2, 0, 0.91))
HIPJ = Vector((0.105, 0, 0.96))
KNEE = Vector((0.105, 0, 0.525))
ANK = Vector((0.105, 0, 0.105))
A_POSE = 12.0                      # arm abduction, degrees
LEG_OUT = 1.35                     # leg splay so the feet sit 0.25 m apart
TOE_OUT = 8.0

M_ARM = {"l": Rot("Y", -A_POSE, SH)}
M_ARM["r"] = MIRROR @ M_ARM["l"]
M_LEG = {"l": Rot("Y", -LEG_OUT, HIPJ)}
M_LEG["r"] = MIRROR @ M_LEG["l"]
_ank = M_LEG["l"] @ ANK
M_FOOT = {"l": Matrix.Translation(_ank - ANK) @ Rot("Z", TOE_OUT, ANK)}
M_FOOT["r"] = MIRROR @ M_FOOT["l"]

# ------------------------------------------------------------------ pelvis

def build_pelvis():
    hard, soft = [], []
    P = Form([S(0.855, 0.05, 0.05), S(0.89, 0.125, 0.09), S(0.955, 0.162, 0.108, 0.116), S(1.04, 0.156, 0.104, 0.108),
              S(1.10, 0.144, 0.1), S(1.15, 0.138, 0.097)], n=2.4)
    soft.append(P.mesh(CLOTH, segs=24, nz=10))
    for sx in (1, -1):
        soft.append(hs.sphere(0.088, (sx * HIPJ.x, 0, 0.96), scale=(1, 1.08, 1), segs=16, rings=10, material=CLOTH))
    # rig belt with buckle
    hard.append(P.band(1.043, 1.09, 0.004, 0.011, RUB, nu=32))
    hard += place([hs.box((0.064, 0.012, 0.05), (0, -0.006, 0), material=GREY), hs.box((0.04, 0.008, 0.03), (0, -0.014, 0), material=BARE)],
                  P.pt(1.066, -90, 0.014), P.nrm(1.066, -90))
    # fauld lame under the belt, small codpiece, front tassets over the thigh tops, rear guard
    fl = P.shell(0.975, 1.046, -90 - 64, -90 + 64, 0.01, 0.012, GREY, nu=12, nv=2, ch=5)
    P.vline(fl, -90, 0.96, 1.06, 0.022)
    hard.append(fl)
    hard.append(P.shell(0.9, 0.99, lambda t: -90 - (11 + 9 * t), lambda t: -90 + (11 + 9 * t), 0.006, 0.013, DARK, nu=4, nv=4, ch=3))
    for sx in (1, -1):
        c = -90 + sx * 55
        t_ = P.shell(0.868, 0.992, c - 19, c + 19, 0.022, 0.013, ORANGE, nu=6, nv=4, ch=4)
        hard.append(t_)
        for a in (c - 13, c + 13):
            soft.append(bolt(P.pt(0.972, a, 0.033), P.nrm(0.978, a)))
    r = P.shell(0.925, 1.04, 90 - 46, 90 + 46, 0.008, 0.013, GREY, nu=10, nv=4, ch=6)
    P.hline(r, 0.975, 40, 140, 0.021)
    hard.append(r)
    # exo hip yoke around the back, with drop brackets to the hip actuators
    pts, nrm = P.path([(1.0, a) for a in range(8, 173, 9)], 0.022)
    hard.append(sweep(pts, rect(0.04, 0.012), DARK, normals=nrm))
    for sx in (1, -1):
        hard.append(hs.box((0.026, 0.06, 0.085), (sx * 0.2, 0.004, 0.992), material=DARK))
        soft.append(hs.bolts([(sx * 0.213, -0.014, 1.015), (sx * 0.213, 0.022, 1.015)], r=0.006, h=0.004, normal=(sx, 0, 0)))
    # belt kit: hard case (left rear), tool roll (right rear), small pouch (front right)
    hard += place(pouch(0.075, 0.085, 0.04, body=GREY, flap=GREY), P.pt(1.03, 52, 0.036), P.nrm(1.03, 52))
    roll = [hs.cyl(0.03, 0.1, rot=(0, 90, 0), segs=14, material=CLOTH, loc=(0, -0.03, 0))]
    roll += [hs.box((0.014, 0.066, 0.066), (x, -0.03, 0), material=RUB) for x in (-0.028, 0.028)]
    hard += place(roll, P.pt(1.035, 128, 0.036), P.nrm(1.035, 128))
    hard += place(pouch(0.05, 0.06, 0.03), P.pt(1.05, -150, 0.016), P.nrm(1.05, -150))
    torch = [hs.cyl(0.015, 0.085, (0, -0.02, -0.045), segs=12, material=GREY), hs.cyl(0.02, 0.022, (0, -0.02, -0.098), segs=12, material=BARE),
             hs.cyl(0.016, 0.004, (0, -0.02, -0.111), segs=12, material=GLASS), hs.box((0.04, 0.012, 0.018), (0, -0.014, -0.012), material=RUB)]
    hard += place(torch, P.pt(1.05, -24, 0.02), P.nrm(1.05, -24))
    return mkpart("pelvis", hard, soft, HIPC)

# ------------------------------------------------------------------ torso

TOR = Form([S(1.05, 0.138, 0.097), S(1.12, 0.139, 0.098), S(1.20, 0.147, 0.105, 0.1, cy=-0.003), S(1.30, 0.16, 0.118, 0.108, 2.5, cy=-0.008),
            S(1.40, 0.172, 0.126, 0.114, 2.6, cy=-0.01), S(1.46, 0.169, 0.114, 0.11, 2.6, cy=-0.006), S(1.50, 0.146, 0.095, 0.095, 2.5, cy=-0.003),
            S(1.535, 0.085, 0.075, 0.075, 2.3), S(1.56, 0.06, 0.06), S(1.61, 0.055, 0.057)], n=2.3)

def build_torso(parent):
    hard, soft = [], []
    T = TOR
    soft.append(T.mesh(CLOTH, segs=28, nz=18))
    for sx in (1, -1):
        soft.append(hs.sphere(0.068, (sx * SH.x, 0, SH.z), segs=16, rings=10, material=CLOTH))
    # ribbed abdomen of the undersuit
    for z in (1.128, 1.158, 1.188, 1.218):
        hard.append(T.band(z - 0.011, z + 0.011, 0.001, 0.007, RUB, nu=22))
    ab = T.shell(1.168, 1.25, -90 - 46, -90 + 46, 0.004, 0.01, GREY, nu=12, nv=5, ch=6)
    T.vline(ab, -90, 1.15, 1.26, 0.014)
    hard.append(ab)
    # lower chest (grey) under the upper chest (orange)
    lo = T.shell(1.244, 1.378, -90 - 70, -90 + 70, 0.008, 0.012, GREY, nu=20, nv=6, ch=5)
    T.vline(lo, -90, 1.23, 1.39, 0.02)
    hard.append(lo)
    wid = lambda t: 74 - 24 * t * t
    up = T.shell(1.352, 1.494, lambda t: -90 - wid(t), lambda t: -90 + wid(t), 0.012, 0.016, ORANGE, nu=22, nv=8, ch=6,
                 prof=lambda u, t: 0.007 * math.sin(math.pi * t) * (0.6 + 0.4 * abs(2 * u - 1)))
    T.hline(up, 1.452, -175, -5, 0.028, nu=16)
    T.vline(up, -90, 1.34, 1.446, 0.034, d=0.009)   # stops short of the yoke line: a cutter ending inside another groove breaks the solver
    hard.append(up)
    # back plates
    bw = lambda t: 72 - 22 * t * t
    bk = T.shell(1.25, 1.492, lambda t: 90 - bw(t), lambda t: 90 + bw(t), 0.008, 0.014, ORANGE, nu=14, nv=6, ch=6)
    T.hline(bk, 1.42, 5, 175, 0.022, nu=14)
    hard.append(bk)
    hard.append(T.shell(1.15, 1.262, 90 - 48, 90 + 48, 0.004, 0.011, GREY, nu=10, nv=3, ch=6))
    # flank plates under the arms
    for c in (0, 180):
        hard.append(T.shell(1.245, 1.365, c - 17, c + 17, 0.004, 0.01, GREY, nu=4, nv=3, ch=3))
    # collar ring
    C = Form([S(1.492, 0.108, 0.1), S(1.52, 0.092, 0.09), S(1.56, 0.08, 0.083)], n=2.2)
    col = C.band(1.497, 1.556, 0.0, 0.012, GREY, nu=24, nv=3)
    hard.append(col)
    for a in (-90, -30, -150, 90):
        soft.append(bolt(C.pt(1.525, a, 0.012), C.nrm(1.525, a), r=0.007))
    # shoulder yokes joining chest and back plates (what the high camera sees between helmet and pauldrons)
    for sx in (1, -1):
        pts = smooth([(sx * 0.118, -0.112, 1.476), (sx * 0.132, -0.06, 1.51), (sx * 0.136, 0.0, 1.522), (sx * 0.132, 0.058, 1.512), (sx * 0.118, 0.106, 1.48)], 4)
        hard.append(sweep(pts, rect(0.06, 0.013), ORANGE, normals=[(0, p.y * 4.5, 1) for p in pts]))
        soft.append(hs.bolts([(sx * 0.134, -0.05, 1.529), (sx * 0.134, 0.05, 1.529)], r=0.007, h=0.004))
    # chest rig: two harness straps, buckles, pouch row
    for sx in (1, -1):
        a = -90 + sx * 33
        zas = [(1.262, a), (1.345, a), (1.356, a), (1.40, a), (1.44, a), (1.482, a - sx * 4)]
        offs = [0.0245, 0.0245, 0.034, 0.036, 0.036, 0.03]
        pts = [T.pt(z, aa, o) for (z, aa), o in zip(zas, offs)]
        hard.append(sweep(pts, rect(0.032, 0.005), RUB, normals=[T.nrm(z, aa) for z, aa in zas]))
        hard += place([hs.box((0.042, 0.007, 0.026), (0, -0.0035, 0), material=BARE), hs.box((0.026, 0.008, 0.012), (0, -0.005, 0), material=DARK)],
                      T.pt(1.412, a, 0.041), T.nrm(1.412, a))
    hard.append(T.shell(1.262, 1.352, -90 - 80, -90 + 80, 0.0202, 0.004, CLOTH, nu=16, nv=2, ch=3))
    hard += place(pouch(0.07, 0.08, 0.036), T.pt(1.305, -90 - 33, 0.024), T.nrm(1.305, -90 - 33))
    hard += place(pouch(0.07, 0.08, 0.036), T.pt(1.305, -90 + 33, 0.024), T.nrm(1.305, -90 + 33))
    hard += place(pouch(0.05, 0.07, 0.03, body=GREY, flap=DARK), T.pt(1.30, -90, 0.024), T.nrm(1.30, -90))
    hard += place(pouch(0.055, 0.09, 0.03), T.pt(1.30, -90 + 66, 0.024), T.nrm(1.30, -90 + 66))
    # right chest: raised service hatch. left chest: gauge and a small indicator
    hard.append(T.shell(1.385, 1.44, -90 - 27, -90 - 7, 0.034, 0.005, GREY, nu=3, nv=2))
    for z, a in ((1.392, -90 - 24), (1.433, -90 - 24), (1.392, -90 - 10), (1.433, -90 - 10)):
        soft.append(bolt(T.pt(z, a, 0.039), T.nrm(z, a), r=0.004, h=0.003))
    g = [hs.cyl(0.017, 0.012, (0, -0.006, 0), rot=(90, 0, 0), segs=14, material=BARE), hs.cyl(0.013, 0.004, (0, -0.012, 0), rot=(90, 0, 0), segs=14, material=GLASS)]
    hard += place(g, T.pt(1.418, -90 + 14, 0.034), T.nrm(1.418, -90 + 14))
    hard.append(T.shell(1.463, 1.474, -90 + 8, -90 + 26, 0.0295, 0.004, CYAN, nu=3, nv=1))
    soft.append(hose(smooth([T.pt(1.43, -90 + 17, 0.036), T.pt(1.452, -90 + 24, 0.04), T.pt(1.478, -90 + 22, 0.036), T.pt(1.497, -90 + 14, 0.02)], 4), 0.004, RUB, k=6))
    return mkpart("torso", hard, soft, WAIST, parent)

# ------------------------------------------------------------------ head

def build_head(parent):
    hard, soft = [], []
    H = Form([S(1.588, 0.074, 0.092, 0.08), S(1.615, 0.09, 0.112, 0.098, 2.5), S(1.66, 0.103, 0.124, 0.114, 2.5),
              S(1.71, 0.109, 0.126, 0.122, 2.4), S(1.76, 0.11, 0.124, 0.124, 2.3), S(1.805, 0.102, 0.114, 0.116, 2.2),
              S(1.84, 0.082, 0.092, 0.094, 2.1), S(1.858, 0.052, 0.058, 0.06, 2.0), S(1.866, 0.02, 0.022, 0.024, 2.0)], cy=-0.004, n=2.4)
    soft.append(H.mesh(DARK, segs=24, nz=6, z0=1.60, z1=1.77, off=-0.014))
    soft.append(H.mesh(ORANGE, segs=28, zs=[1.752, 1.772, 1.792, 1.81, 1.826, 1.84, 1.851, 1.859, 1.864, 1.866]))
    hard.append(H.shell(1.683, 1.756, -4, 184, -0.012, 0.012, ORANGE, nu=16, nv=3))
    jaw = H.band(1.59, 1.687, -0.012, 0.012, GREY, nu=28, nv=4)
    H.hline(jaw, 1.648, -178, -2, 0.0, nu=16)
    hard.append(jaw)
    hard.append(H.shell(1.68, 1.758, -186, 6, -0.012, 0.005, GLASS, nu=18, nv=3))
    # brow peak over the visor and the emissive brow strip
    hard.append(H.shell(1.75, 1.768, -90 - 84, -90 + 84, -0.002, 0.014, GREY, nu=16, nv=1))
    hard.append(H.shell(1.772, 1.784, -90 - 58, -90 + 58, 0.0, 0.0045, CYAN, nu=14, nv=1))
    # crest and ribs running front to back over the dome
    def over(x, y0, y1, w, t, material, n=14, lift=-0.001):
        pts, nr = [], []
        for i in range(n + 1):
            y = y0 + (y1 - y0) * i / n
            z = H.top(x, y, 1.76)
            d = 0.004
            nx = (H.top(x - d, y, 1.76) - H.top(x + d, y, 1.76)) / (2 * d)
            ny = (H.top(x, y - d, 1.76) - H.top(x, y + d, 1.76)) / (2 * d)
            pts.append((x, y, z + lift))
            nr.append(Vector((nx, ny, 1)).normalized())
        return sweep(pts, rect(w, t), material, normals=nr)
    hard.append(over(0, -0.112, 0.114, 0.038, 0.008, GREY))
    for sx in (1, -1):
        hard.append(over(sx * 0.056, -0.08, 0.088, 0.016, 0.005, ORANGE, n=10, lift=0.0015))
    # ear pods
    for sx in (1, -1):
        h_, s_ = disc(0.038, 0.024, material=GREY, hub=DARK, nb=5, segs=14)
        aim([h_, s_], (sx * 0.1, 0.012, 1.705), (sx, 0, 0))
        hard += h_
        soft += s_
    # respirator snout and the two side filter canisters
    sn = hs.box((0.07, 0.05, 0.05), (0, -0.116, 1.63), material=GREY)
    for z in (1.618, 1.63, 1.642):
        groove(sn, (0.05, 0.012, 0.005), (0, -0.141, z))
    hard.append(sn)
    hard.append(hs.box((0.05, 0.03, 0.02), (0, -0.108, 1.598), material=DARK))
    for sx in (1, -1):
        can = [hs.lathe([(0, 0), (0.025, 0), (0.028, 0.004), (0.028, 0.012), (0.025, 0.014), (0.025, 0.019), (0.028, 0.021), (0.028, 0.03),
                         (0.025, 0.032), (0.025, 0.037), (0.028, 0.039), (0.028, 0.048)], segs=12, material=GREY),
               hs.lathe([(0.024, 0.048), (0.024, 0.054), (0.016, 0.058), (0, 0.058)], segs=12, material=DARK)]
        hard += aim(can, (sx * 0.058, -0.092, 1.628), (sx * 0.8, -0.55, -0.22))
        soft.append(hose(smooth([(sx * 0.034, -0.13, 1.612), (sx * 0.052, -0.132, 1.606), (sx * 0.074, -0.116, 1.61)], 3), 0.006, RUB, k=6))
    # headlamp on the right of the brow
    lx, ly, lz = -0.064, -0.086, 1.812
    hard.append(hs.box((0.04, 0.052, 0.032), (lx, ly, lz), rot=(-8, 0, 0), material=DARK))
    hard.append(hs.cyl(0.015, 0.012, (lx, ly - 0.03, lz - 0.004), rot=(90, 0, 0), segs=14, material=BARE))
    hard.append(hs.cyl(0.011, 0.004, (lx, ly - 0.036, lz - 0.004), rot=(90, 0, 0), segs=14, material=GLASS))
    hard.append(hs.box((0.05, 0.012, 0.006), (lx, ly + 0.008, lz + 0.016), rot=(-8, 0, 0), material=GREY))
    # comms stub antenna, left rear
    hard.append(hs.cyl(0.012, 0.03, (0.086, 0.052, 1.812), segs=12, material=DARK))
    soft.append(rod((0.086, 0.052, 1.82), (0.09, 0.07, 1.925), 0.0045, RUB, k=8))
    soft.append(hs.sphere(0.007, (0.09, 0.07, 1.927), segs=8, rings=6, material=BARE))
    # hose port at the back of the jaw
    hard.append(hs.cyl(0.021, 0.03, (0.04, 0.106, 1.636), rot=(90, 0, 0), segs=14, material=DARK))
    # neck seal
    soft.append(hs.lathe([(0.06, 0), (0.066, 0.008), (0.061, 0.016), (0.066, 0.024), (0.061, 0.032), (0.066, 0.04), (0.061, 0.05), (0.058, 0.07)],
                         loc=(0, 0, 1.535), segs=20, material=RUB))
    # nape guard with vent slots, cheek bolts
    ng = H.shell(1.6, 1.7, 90 - 52, 90 + 52, 0.0, 0.007, GREY, nu=10, nv=3, ch=6)
    for z in (1.64, 1.662):
        H.hline(ng, z, 60, 120, 0.007, w=0.007, d=0.005, nu=6)
    hard.append(ng)
    for a in (-28, -152):
        for z in (1.61, 1.668):
            soft.append(bolt(H.pt(z, a, 0.0), H.nrm(z, a), r=0.005, h=0.003))
    seat = Vector((0, -0.01, -0.02))
    xf([hard, soft], Matrix.Translation(seat))
    o = mkpart("head", hard, soft, NECK, parent)
    hs.marker("head_lamp", Vector((lx, ly - 0.04, lz - 0.004)) + seat, parent=o)
    return o

# ------------------------------------------------------------------ arms (canonical left, upright)

UA = Form([S(1.16, 0.047, 0.049), S(1.24, 0.053, 0.056), S(1.34, 0.061, 0.065), S(1.43, 0.062, 0.066), S(1.50, 0.054, 0.058)], cx=SH.x, n=2.1)
FA = Form([S(0.895, 0.035, 0.04), S(0.93, 0.038, 0.043), S(1.02, 0.049, 0.051), S(1.11, 0.055, 0.057), S(1.185, 0.047, 0.049)], cx=SH.x, n=2.1)

def arm_upper_common():
    hard, soft = [], []
    soft.append(UA.mesh(CLOTH, segs=16, nz=8))
    soft.append(hs.sphere(0.052, tuple(EL), scale=(1, 1.05, 1.05), segs=14, rings=8, material=RUB))
    ridge = lambda u, t: 0.005 * max(0.0, 1 - abs(u - 0.5) * 4)
    g = UA.shell(1.205, 1.378, lambda t: -(60 + 32 * t), lambda t: 60 + 32 * t, 0.006, 0.012, GREY, nu=10, nv=5, ch=10, prof=ridge)
    UA.hline(g, 1.258, -110, 110, 0.018)
    hard.append(g)
    hard.append(UA.shell(1.282, 1.316, -56, 56, 0.0185, 0.004, ORANGE, nu=8, nv=2, prof=ridge))
    for a in (-62, 62):
        soft.append(bolt(UA.pt(1.345, a, 0.018), UA.nrm(1.345, a)))
    hard.append(UA.band(1.222, 1.246, 0.001, 0.006, RUB, nu=16))
    return hard, soft

def pauldron(side):
    """Left: large two-lame pauldron with a raised unit plate. Right: a smaller single cap."""
    hard, soft = [], []
    pole = (0.72, 0, 0.69)
    if side == "l":
        c, r = (0.21, 0, 1.478), (0.104, 0.108, 0.098)
        f = lambda ph: 72 + 21 * math.cos(rad(ph))
        hard.append(dome(c, r, pole, f, 0.014, (ORANGE if side == "l" else GREY), nphi=24, nth=6))
        hard.append(dome(c, [x + 0.004 for x in r], pole, f, 0.01, GREY, nphi=24, nth=1, th0=lambda ph: f(ph) - 9))
        hard.append(dome((0.207, 0, 1.452), (0.096, 0.102, 0.104), (0.95, 0, -0.3), lambda ph: 50 + 4 * math.cos(rad(ph)), 0.012, (ORANGE if side == "l" else GREY), nphi=24, nth=7))
        # raised plate for the stencilled unit number
        r2, p2 = [x + 0.005 for x in r], (0.8, -0.1, 0.56)
        hard.append(dome(c, r2, p2, squarish(19, 1.5), 0.007, GREY, nphi=24, nth=2))
        for ph in (37, 143, 217, 323):
            p, n = dome_pt(c, r2, p2, 17, ph)
            soft.append(bolt(p, n, r=0.005, h=0.003))
    else:
        c, r = (0.207, 0, 1.476), (0.092, 0.096, 0.088)
        f = lambda ph: 62 + 16 * math.cos(rad(ph))
        hard.append(dome(c, r, pole, f, 0.013, (ORANGE if side == "l" else GREY), nphi=24, nth=5))
        hard.append(dome(c, [x + 0.004 for x in r], pole, f, 0.01, GREY, nphi=24, nth=1, th0=lambda ph: f(ph) - 8))
        hard.append(dome((0.205, 0, 1.45), (0.086, 0.092, 0.09), (0.95, 0, -0.3), 44, 0.011, GREY, nphi=24, nth=6))
        p, n = dome_pt(c, r, pole, 0, 0)
        hard.append(hs.cyl(0.016, 0.008, tuple(p + n * 0.002), segs=12, material=DARK))
    for ph in (90, 270):
        p, n = dome_pt(c, r, pole, 48, ph)
        soft.append(bolt(p, n, r=0.007, h=0.004))
    return hard, soft

def arm_fore_common():
    hard, soft = [], []
    soft.append(FA.mesh(CLOTH, segs=16, nz=8))
    hard.append(FA.shell(0.947, 1.118, -152, 152, 0.004, 0.008, GREY, nu=16, nv=4, ch=6, prof=lambda u, t: 0.006 * t ** 3))
    for a in (120, -130):
        soft.append(bolt(FA.pt(1.09, a, 0.016), FA.nrm(1.09, a), r=0.005, h=0.003))
    pl = FA.shell(0.956, 1.128, lambda t: -15 - (58 + 14 * t), lambda t: -15 + (58 + 14 * t), 0.012, 0.011, GREY, nu=14, nv=8, ch=7)
    FA.hline(pl, 0.992, -110, 80, 0.023)
    hard.append(pl)
    hard.append(dome((EL.x, 0.012, EL.z), (0.062, 0.064, 0.068), (0.25, 1, 0), 56, 0.012, GREY, nphi=16, nth=3))
    hard.append(FA.band(0.903, 0.946, 0.005, 0.011, GREY, nu=20, nv=2, prof=lambda u, t: 0.005 * t))
    for a in (-70, 30):
        soft.append(bolt(FA.pt(1.1, a, 0.023), FA.nrm(1.1, a)))
    return hard, soft

def fore_extra(side):
    hard, soft = [], []
    if side == "l":
        # diagnostic slab with a small live screen
        slab = [hs.box((0.066, 0.022, 0.118), (0, -0.011, 0), material=GREY),
                hs.box((0.054, 0.004, 0.064), (0, -0.0235, 0.02), material=DARK),
                hs.box((0.042, 0.003, 0.034), (0, -0.026, 0.026), material=CYAN),
                hs.box((0.042, 0.003, 0.012), (0, -0.026, 0.0), material=GLASS),
                hs.box((0.012, 0.01, 0.022), (-0.036, -0.012, -0.03), material=DARK)]
        slab += [hs.box((0.011, 0.005, 0.011), (x, -0.024, -0.036), material=BARE) for x in (-0.017, 0, 0.017)]
        p, n = FA.pt(1.042, -15, 0.022), FA.nrm(1.042, -15)
        hard += place(slab, p, n)
        soft.append(hose(smooth([FA.pt(1.1, -15, 0.03), FA.pt(1.135, -5, 0.036), FA.pt(1.16, 30, 0.03), FA.pt(1.15, 60, 0.012)], 4), 0.005, RUB, k=8))
    else:
        for a in (-38, 8):
            hard.append(FA.shell(0.975, 1.1, a - 5, a + 5, 0.022, 0.005, GREY, nu=2, nv=3))
    return hard, soft

PALM = Form([S(0.795, 0.021, 0.05), S(0.82, 0.024, 0.054), S(0.87, 0.027, 0.05), S(0.908, 0.03, 0.04)], cx=WR.x, n=3.2)
GRIP = Vector((0.1765, 0, 0.784))   # centre of a bar held in the closed fist (canonical left)

def hand(fist):
    """Heavy glove. fist=True closes the fingers round a bar running front to back (carry-handle grip)."""
    hard, soft = [], []
    soft.append(hs.sphere(0.037, (WR.x, 0, 0.906), scale=(1, 1.12, 1), segs=12, rings=8, material=RUB))
    soft.append(PALM.mesh(RUB, segs=16, nz=5))
    hard.append(PALM.shell(0.814, 0.888, -64, 64, 0.003, 0.008, GREY, nu=6, nv=3, ch=8))
    hard.append(PALM.shell(0.796, 0.816, -72, 72, 0.004, 0.011, GREY, nu=6, nv=1))
    lens, angs = ((0.046, 0.04, 0.03), (5, 95, 185)) if fist else ((0.04, 0.03, 0.025), (8, 30, 55))
    for i, y in enumerate((-0.039, -0.013, 0.013, 0.039)):
        r = 0.0135 if i < 3 else 0.012
        k = 1.0 if i in (1, 2) else 0.9
        p = Vector((WR.x + 0.002, y, 0.803))
        pts = [p.copy()]
        for L, a in zip(lens, angs):
            a += (i - 1.5) * (0 if fist else 4)
            p = p + Vector((-math.sin(rad(a)), 0, -math.cos(rad(a)))) * L * k
            pts.append(p.copy())
        pts = smooth(pts, 3)
        soft.append(sweep(pts, circ(r, 8), RUB, scales=[1 - 0.22 * j / (len(pts) - 1) for j in range(len(pts))], up=(0, 1, 0)))
        soft.append(hs.sphere(r * 0.78, tuple(pts[-1]), segs=8, rings=4, material=RUB))
        # knuckle pad
        d = (pts[2] - pts[0]).normalized()
        nrm_ = Vector((d.z, 0, -d.x)) * -1
        hard.append(place([hs.box((0.02, 0.007, 0.022), (0, -0.0035, 0), material=GREY)], pts[1] + nrm_ * (r - 0.002), nrm_, up=-d)[0])
    th = [(WR.x - 0.008, -0.04, 0.872), (WR.x - 0.022, -0.058, 0.845), (WR.x - 0.03, -0.058, 0.812)] if not fist else \
         [(WR.x - 0.008, -0.04, 0.872), (WR.x - 0.026, -0.056, 0.842), (WR.x - 0.04, -0.04, 0.812)]
    pts = smooth(th, 4)
    soft.append(sweep(pts, circ(0.014, 10), RUB, scales=[1 - 0.2 * j / (len(pts) - 1) for j in range(len(pts))], up=(0, 1, 0)))
    soft.append(hs.sphere(0.0112, tuple(pts[-1]), segs=10, rings=6, material=RUB))
    return hard, soft

# ------------------------------------------------------------------ legs (canonical left, upright)

TH = Form([S(0.50, 0.058, 0.061), S(0.545, 0.063, 0.066), S(0.62, 0.071, 0.075, 0.077), S(0.74, 0.086, 0.092, 0.094),
           S(0.86, 0.096, 0.101, 0.105), S(0.94, 0.093, 0.099, 0.105), S(1.0, 0.08, 0.09, 0.095)], cx=HIPJ.x, n=2.2)
SHN = Form([S(0.09, 0.043, 0.048, 0.05), S(0.17, 0.045, 0.049, 0.052), S(0.28, 0.052, 0.054, 0.062), S(0.39, 0.061, 0.059, 0.076),
            S(0.48, 0.059, 0.06, 0.066), S(0.56, 0.055, 0.057, 0.059)], cx=HIPJ.x, n=2.2)

def leg_upper():
    hard, soft = [], []
    soft.append(TH.mesh(CLOTH, segs=20, nz=12))
    soft.append(hs.sphere(0.064, tuple(KNEE), scale=(1, 1.06, 1.05), segs=16, rings=10, material=RUB))
    for z0, z1 in ((0.846, 0.876), (0.612, 0.638)):
        hard.append(TH.band(z0, z1, 0.001, 0.006, RUB, nu=16))
    c = -72
    pl = TH.shell(0.6, 0.878, lambda t: c - (36 + 26 * t), lambda t: c + (36 + 24 * t), 0.007, 0.014, GREY, nu=10, nv=7, ch=7,
                  prof=lambda u, t: 0.004 * max(0.0, 1 - abs(u - 0.5) * 4))
    TH.hline(pl, 0.81, c - 70, c + 70, 0.021)
    hard.append(pl)
    for z, a in ((0.845, c - 50), (0.845, c + 48), (0.63, c - 30), (0.63, c + 30)):
        soft.append(bolt(TH.pt(z, a, 0.021), TH.nrm(z, a)))
    hard.append(TH.shell(0.552, 0.626, c - 40, c + 40, 0.003, 0.011, GREY, nu=8, nv=2, ch=6))
    hard.append(TH.shell(0.86, 0.888, c - 61, c + 59, 0.009, 0.016, GREY, nu=10, nv=1, ch=3))
    rp = TH.shell(0.63, 0.86, 38, 128, 0.006, 0.012, GREY, nu=8, nv=5, ch=8)
    TH.hline(rp, 0.75, 30, 136, 0.018)
    hard.append(rp)
    # exo: hip actuator, strut down the outside, ram, knee actuator
    h_, s_ = disc(0.052, 0.04, segs=16)
    aim([h_, s_], (0.198, 0, HIPJ.z), (1, 0, 0))
    hard += h_
    soft += s_
    pts = smooth([(0.226, 0, 0.935), (0.224, 0, 0.8), (0.21, 0, 0.65), (0.202, 0, 0.555)], 3)
    hard.append(sweep(pts, rect(0.036, 0.012), GREY, normals=[(1, 0, 0)] * len(pts)))
    hard.append(sweep([p + Vector((0.012, 0, 0)) for p in pts[1:-1]], rect(0.012, 0.004), DARK, normals=[(1, 0, 0)] * (len(pts) - 2)))
    hard.append(rod((0.222, 0.034, 0.9), (0.217, 0.034, 0.73), 0.013, BARE, k=12))
    hard.append(rod((0.217, 0.034, 0.74), (0.204, 0.03, 0.585), 0.0065, BARE, k=12))
    soft.append(hose(smooth([(0.232, -0.024, 0.93), (0.236, -0.026, 0.8), (0.222, -0.026, 0.65), (0.212, -0.022, 0.57)], 4), 0.005, RUB, k=6))
    for z, x in ((0.87, 0.234), (0.72, 0.229), (0.6, 0.216)):
        soft.append(hs.box((0.008, 0.016, 0.012), (x, -0.025, z), material=BARE))
    hard.append(hs.box((0.02, 0.03, 0.03), (0.214, 0.026, 0.905), material=DARK))
    hard.append(hs.box((0.02, 0.03, 0.026), (0.2, 0.022, 0.58), material=DARK))
    hard.append(hs.box((0.034, 0.05, 0.034), (0.21, 0, 0.861), material=DARK))
    hard.append(hs.box((0.03, 0.05, 0.03), (0.192, 0, 0.626), material=DARK))
    h_, s_ = disc(0.044, 0.034, nb=5, segs=16)
    aim([h_, s_], (0.172, 0, KNEE.z), (1, 0, 0))
    hard += h_
    soft += s_
    return hard, soft

def leg_lower():
    hard, soft = [], []
    soft.append(SHN.mesh(CLOTH, segs=18, nz=10))
    sg = SHN.shell(0.165, 0.458, lambda t: -90 - (62 + 24 * t), lambda t: -90 + (62 + 24 * t), 0.007, 0.014, GREY, nu=12, nv=7, ch=8,
                   prof=lambda u, t: 0.007 * max(0.0, 1 - abs(u - 0.5) * 5))
    SHN.hline(sg, 0.405, -185, 5, 0.021)
    hard.append(sg)
    hard.append(SHN.shell(0.438, 0.464, -90 - 87, -90 + 87, 0.009, 0.016, GREY, nu=12, nv=1, ch=3))
    hard.append(dome((KNEE.x, -0.014, KNEE.z + 0.006), (0.073, 0.081, 0.084), (0, -1, 0.12), squarish(50, 1.15), 0.013, GREY, nphi=24, nth=4))
    hard.append(SHN.band(0.468, 0.494, 0.001, 0.006, RUB, nu=18))
    cp_ = SHN.shell(0.215, 0.445, 90 - 56, 90 + 56, 0.005, 0.011, GREY, nu=8, nv=5, ch=8)
    SHN.hline(cp_, 0.33, 25, 155, 0.016)
    hard.append(cp_)
    for z, a in ((0.43, -90 - 70), (0.43, -90 + 70), (0.19, -90 - 50), (0.19, -90 + 50)):
        soft.append(bolt(SHN.pt(z, a, 0.021), SHN.nrm(z, a)))
    # exo: lower strut from the knee actuator to the ankle
    hard.append(hs.cyl(0.032, 0.012, (0.212, 0, KNEE.z), rot=(0, 90, 0), segs=16, material=GREY))
    pts = smooth([(0.206, 0, 0.5), (0.198, 0, 0.4), (0.178, 0, 0.23), (0.172, 0, 0.125)], 3)
    hard.append(sweep(pts, rect(0.03, 0.011), GREY, normals=[(1, 0, 0)] * len(pts)))
    hard.append(hs.box((0.036, 0.044, 0.028), (0.182, 0, 0.4), material=DARK))
    hard.append(hs.box((0.03, 0.04, 0.026), (0.164, 0, 0.225), material=DARK))
    return hard, soft

def foot():
    hard, soft = [], []
    MB = Matrix.Translation((ANK.x, 0, 0)) @ Matrix.Rotation(rad(90), 4, "X")   # form axis runs heel to toe
    secs = [(-0.095, 0.03, 0.035, 3.0), (-0.072, 0.046, 0.08, 3.0), (-0.025, 0.05, 0.105, 3.0), (0.03, 0.052, 0.09, 3.0), (0.09, 0.056, 0.064, 3.4),
            (0.15, 0.056, 0.056, 4.0), (0.195, 0.052, 0.052, 4.2), (0.214, 0.042, 0.044, 4.2), (0.222, 0.026, 0.03, 4.0), (0.2262, 0.004, 0.004, 3.0)]
    B = Form([S(s, w, min(0.02, u), u, n) for s, w, u, n in secs], cy=0.056, M=MB)
    soft.append(B.mesh(RUB, segs=18, nz=12))
    # flat lugged sole: plan outline extruded, then tread notches and the arch cut out
    bm = bmesh.new()
    left = [(ANK.x - w - 0.007, -s_) for s_, w, u, n in secs[:-1]]
    right = [(ANK.x + w + 0.007, -s_) for s_, w, u, n in secs[:-1]]
    outline = [(ANK.x - 0.02, 0.101), (ANK.x + 0.02, 0.101)] + right + [(ANK.x + 0.016, -0.232), (ANK.x - 0.016, -0.232)] + left[::-1]
    f = bm.faces.new([bm.verts.new((x, y, 0.0)) for x, y in outline])
    r_ = bmesh.ops.extrude_face_region(bm, geom=[f])
    bmesh.ops.translate(bm, vec=(0, 0, 0.042), verts=[v for v in r_["geom"] if isinstance(v, bmesh.types.BMVert)])
    sole = new(bm, RUB, "sole")
    for y in (-0.185, -0.15, -0.115, -0.08, 0.06):
        groove(sole, (0.17, 0.01, 0.02), (ANK.x, y, 0.004), material=RUB)
    groove(sole, (0.17, 0.05, 0.022), (ANK.x, 0.002, 0.004), material=RUB)
    hard.append(sole)
    # steel toe cap with a bare scuff rim, heel counter, instep straps with buckles
    hard.append(B.shell(0.146, 0.2262, -42, 222, 0.002, 0.009, GREY, nu=14, nv=6))
    for a0, a1 in ((-46, -8), (188, 226)):
        hard.append(B.shell(-0.06, 0.2262, a0, a1, 0.006, 0.008, RUB, nu=2, nv=10))
    hard.append(B.shell(0.134, 0.152, -10, 190, 0.004, 0.01, BARE, nu=12, nv=1))
    hard.append(B.shell(-0.094, -0.04, -8, 188, 0.002, 0.008, GREY, nu=12, nv=3))
    for s0 in (0.016, 0.076):
        hard.append(B.shell(s0, s0 + 0.028, -8, 188, 0.002, 0.007, GREY, nu=10, nv=1))
        hard += place([hs.box((0.024, 0.009, 0.022), (0, -0.0045, 0), material=BARE)], B.pt(s0 + 0.014, 28, 0.009), B.nrm(s0 + 0.014, 28), up=(0, -1, 0))
    # boot shaft and cuff
    A = Form([S(0.06, 0.052, 0.055, 0.059), S(0.12, 0.05, 0.054, 0.056), S(0.17, 0.052, 0.056, 0.058)], cx=ANK.x, cy=0.004)
    soft.append(A.mesh(RUB, segs=16, nz=4))
    hard.append(A.band(0.128, 0.158, 0.002, 0.008, GREY, nu=18))
    # exo ankle pivot and stirrup
    h_, s_ = disc(0.03, 0.022, nb=4, segs=16)
    aim([h_, s_], (0.156, 0, ANK.z), (1, 0, 0))
    hard += h_
    soft += s_
    hard.append(hs.box((0.012, 0.034, 0.07), (0.168, 0, 0.066), material=GREY))
    return hard, soft

# ------------------------------------------------------------------ backpack power unit

def build_backpack(parent):
    hard, soft = [], []
    PK = Form([S(1.2, 0.104, 0.045), S(1.232, 0.122, 0.052), S(1.4, 0.125, 0.054), S(1.47, 0.118, 0.052), S(1.506, 0.1, 0.045)], cy=0.189, n=5.0)
    body = PK.mesh(GREY, segs=28, nz=8)
    for z in (1.39, 1.41, 1.43):
        groove(body, (0.3, 0.05, 0.007), (0, 0.189, z))
    hard.append(body)
    hard.append(PK.band(1.452, 1.5, 0.002, 0.007, ORANGE, nu=28, nv=2))
    hard.append(hs.box((0.176, 0.07, 0.012), (0, 0.189, 1.508), material=ORANGE))
    hard.append(PK.band(1.236, 1.262, 0.002, 0.006, DARK, nu=28))
    # cooling fins in a rear frame
    hard.append(hs.box((0.176, 0.014, 0.15), (0, 0.244, 1.335), material=DARK))
    for i in range(8):
        hard.append(hs.box((0.16, 0.026, 0.005), (0, 0.256, 1.272 + i * 0.018), rot=(-18, 0, 0), material=DARK))
    for sx in (1, -1):
        hard.append(hs.box((0.012, 0.032, 0.166), (sx * 0.088, 0.254, 1.335), material=GREY))
    soft.append(hs.bolts([(sx * 0.088, 0.27, z) for sx in (1, -1) for z in (1.268, 1.402)], r=0.006, h=0.004, normal=(0, 1, 0)))
    # rear read for the high camera: a yellow band and two amber marker lights, so the back never looks like the front
    hard.append(hs.box((0.2, 0.006, 0.024), (0, 0.2445, 1.44), material="paint_yellow"))
    for sx in (1, -1):
        hard.append(hs.box((0.05, 0.012, 0.018), (sx * 0.07, 0.243, 1.478), material=DARK))
        hard.append(hs.box((0.042, 0.006, 0.012), (sx * 0.07, 0.2495, 1.478), material=AMBER))
    # power cell slung underneath
    L = 0.25
    cell = hs.lathe([(0, 0), (0.03, 0), (0.044, 0.012), (0.044, 0.04), (0.048, 0.042), (0.048, 0.054), (0.044, 0.056), (0.044, L - 0.056),
                     (0.048, L - 0.054), (0.048, L - 0.042), (0.044, L - 0.04), (0.044, L - 0.012), (0.03, L), (0, L)], segs=18, material=BARE)
    hard += aim([cell], (-L / 2, 0.2, 1.185), (1, 0, 0))
    hard.append(hs.box((0.03, 0.05, 0.03), (0.07, 0.2, 1.218), material=DARK))
    hard.append(hs.box((0.03, 0.05, 0.03), (-0.07, 0.2, 1.218), material=DARK))
    # mounting rails to the back plate
    for sx in (1, -1):
        hard.append(hs.box((0.03, 0.03, 0.2), (sx * 0.07, 0.132, 1.36), material=DARK))
    # corrugated hose to the helmet
    hard.append(hs.cyl(0.021, 0.022, (0.06, 0.178, 1.516), segs=14, material=DARK))
    soft.append(hose(smooth([(0.06, 0.178, 1.515), (0.072, 0.172, 1.565), (0.066, 0.146, 1.596), (0.042, 0.108, 1.616)], 7), 0.015, RUB, k=10, rib=0.2))
    # status light and lifting handle on the lid
    hard.append(hs.box((0.03, 0.03, 0.008), (-0.06, 0.189, 1.516), material=DARK))
    hard.append(hs.box((0.018, 0.018, 0.008), (-0.06, 0.189, 1.521), material=AMBER))
    soft.append(hose(smooth([(-0.03, 0.218, 1.508), (-0.026, 0.222, 1.536), (0.026, 0.222, 1.536), (0.03, 0.218, 1.508)], 4), 0.006, BARE, k=8))
    # coiled cable on the right flank
    cx_, cy_, n_t, ppt = -0.147, 0.192, 7, 10
    pts = [(-0.126, cy_, 1.435), (-0.14, cy_, 1.428)]
    pts += [(cx_ + 0.017 * math.cos(2 * math.pi * i / ppt), cy_ + 0.017 * math.sin(2 * math.pi * i / ppt), 1.415 - 0.145 * i / (n_t * ppt)) for i in range(n_t * ppt + 1)]
    pts += [(-0.14, cy_ + 0.004, 1.262), (-0.128, cy_, 1.25)]
    soft.append(hose(pts, 0.0048, RUB, k=6))
    hard.append(hs.box((0.014, 0.03, 0.022), (-0.127, cy_, 1.25), material=BARE))
    # a big spanner strapped to the left flank
    sp = hs.prism([(-0.009, -0.1), (0.009, -0.1), (0.009, 0.05), (0.024, 0.066), (0.024, 0.098), (0.012, 0.098), (0.012, 0.076), (-0.012, 0.076),
                   (-0.012, 0.098), (-0.024, 0.098), (-0.024, 0.066), (-0.009, 0.05)], 0.008, loc=(0.134, 0.192, 1.345), rot=(0, 0, 90), material=BARE)
    hard.append(sp)
    for z in (1.29, 1.37):
        hard.append(hs.box((0.018, 0.034, 0.016), (0.132, 0.192, z), material=RUB))
    return mkpart("backpack", hard, soft, (0, 0.135, 1.36), parent)

# ------------------------------------------------------------------ weapon: the rivet driver

def build_weapon(parent, G):
    """The rivet driver, a two-handed pneumatic tool. Origin G is the rear grip (right fist); it points along -Y.
    The right hand holds the upright rear grip like a hammer drill; the left hand comes over the top carry handle."""
    hard, soft = [], []
    DY, DZ = -0.235, 0.125     # where the body sits relative to the rear grip
    w = lambda x, y, z: (G.x + x, G.y + y + DY, G.z + z + DZ)
    g = lambda x, y, z: (G.x + x, G.y + y, G.z + z)
    ZB = -0.108      # bore line below the carry handle
    # rear grip: upright rubber bar in a D frame bolted to the rear cap, trigger paddle in front of it
    soft.append(hs.cyl(0.0165, 0.118, g(0, 0, 0), rot=(0, 0, 0), segs=12, material=RUB))
    for sz in (1, -1):
        hard.append(hs.box((0.03, 0.118, 0.016), g(0, -0.042, sz * 0.066), material=DARK))
        soft.append(hs.bolts([g(0.015, -0.082, sz * 0.066)], r=0.005, h=0.003, normal=(1, 0, 0)))
    hard.append(hs.box((0.03, 0.014, 0.148), g(0, 0.012, 0), material=DARK))          # back strap behind the palm
    hard.append(hs.box((0.008, 0.012, 0.05), g(0, -0.03, 0.012), rot=(-10, 0, 0), material=BARE))
    # top carry handle for the supporting hand
    soft.append(hs.cyl(0.0155, 0.132, w(0, 0, 0), rot=(90, 0, 0), segs=12, material=RUB))
    for sy in (1, -1):
        pts = [w(0, sy * 0.1, -0.064), w(0, sy * 0.094, -0.02), w(0, sy * 0.082, -0.002), w(0, sy * 0.062, 0)]
        hard.append(sweep(pts, rect(0.024, 0.013), DARK, normals=[(0, sy * 1, 0.2), (0, sy * 0.8, 0.6), (0, sy * 0.3, 1), (0, 0, 1)]))
    # receiver: chamfered box section
    rc = hs.prism([(-0.036, -0.165), (0.036, -0.165), (0.036, -0.078), (0.024, -0.062), (-0.024, -0.062), (-0.036, -0.078)], 0.34, loc=w(0, -0.03, 0), material=GREY)
    for y in (0.06, -0.125):
        for sx in (1, -1):
            groove(rc, (0.008, 0.004, 0.076), w(sx * 0.036, y, -0.124))
    hard.append(rc)
    # driver cylinder housing along the top front, as on a pneumatic tool
    hard.append(hs.lathe([(0, 0), (0.024, 0), (0.031, 0.006), (0.031, 0.05), (0.034, 0.052), (0.034, 0.064), (0.031, 0.066), (0.031, 0.118), (0.026, 0.126), (0, 0.126)],
                         loc=w(0, -0.082, -0.07), rot=(90, 0, 0), segs=16, material=DARK))
    hard.append(hs.box((0.024, 0.012, 0.006), w(0, -0.18, -0.039), material=CYAN))
    hard.append(rod(w(-0.036, 0.02, -0.092), w(-0.07, 0.02, -0.092), 0.008, BARE))                # charging valve handle
    soft.append(hs.sphere(0.013, w(-0.074, 0.02, -0.092), segs=10, rings=6, material=RUB))
    for sx in (1, -1):
        hard.append(hs.box((0.006, 0.13, 0.056), w(sx * 0.038, -0.03, -0.122), material=DARK))
        soft.append(hs.bolts([w(sx * 0.041, y, z) for y in (-0.085, 0.025) for z in (-0.1, -0.144)], r=0.005, h=0.003, normal=(sx, 0, 0)))
    hard.append(hs.box((0.03, 0.05, 0.04), w(-0.046, -0.15, -0.12), material=DARK))            # feed port block
    hard.append(hs.cyl(0.019, 0.012, w(0, 0.118, -0.056), segs=14, material=BARE))             # pressure gauge
    hard.append(hs.cyl(0.015, 0.004, w(0, 0.118, -0.049), segs=14, material=GLASS))
    hard.append(hs.box((0.076, 0.014, 0.108), w(0, 0.144, -0.114), material=DARK))             # rear cap
    # barrel with shroud rings and a heavy hex rivet-set muzzle
    hard.append(hs.lathe([(0, 0), (0.028, 0), (0.028, 0.03), (0.022, 0.036), (0.022, 0.1), (0.026, 0.104), (0.026, 0.12), (0.022, 0.124), (0.022, 0.25)],
                         loc=w(0, -0.2, ZB), rot=(90, 0, 0), segs=16, material=DARK))
    hard.append(hs.lathe([(0.0, 0.0), (0.038, 0.0), (0.042, 0.006), (0.042, 0.05), (0.034, 0.06), (0.02, 0.06), (0.02, 0.03), (0, 0.03)],
                         loc=w(0, -0.44, ZB), rot=(90, 0, 0), segs=6, material=GREY))
    hard.append(hs.lathe([(0.02, 0.0), (0.026, 0.0), (0.026, 0.012), (0.018, 0.016), (0.014, 0.016), (0.014, 0.0)], loc=w(0, -0.5, ZB), rot=(90, 0, 0), segs=16, material=BARE))
    hard.append(hs.box((0.006, 0.012, 0.03), w(0, -0.47, ZB + 0.05), material=BARE))           # front sight blade
    hard.append(hs.cyl(0.03, 0.022, w(0, -0.3, ZB), rot=(90, 0, 0), segs=16, material=DARK))
    # air reservoir under the barrel
    R = -0.176
    hard.append(hs.lathe([(0, 0), (0.02, 0.002), (0.031, 0.012), (0.035, 0.03), (0.035, 0.215), (0.031, 0.233), (0.02, 0.243), (0.009, 0.245), (0.009, 0.258), (0, 0.258)],
                         loc=w(0, -0.172, R), rot=(90, 0, 0), segs=16, material=DARK))
    for y in (-0.225, -0.375):
        hard.append(hs.cyl(0.0375, 0.014, w(0, y, R), rot=(90, 0, 0), segs=16, material=BARE))
        hard.append(hs.box((0.016, 0.014, 0.06), w(0, y, (ZB + R) / 2 + 0.004), material=DARK))
    hard.append(hs.cyl(0.013, 0.014, w(0, -0.436, R), rot=(90, 0, 0), segs=12, material=BARE))
    soft.append(hose(smooth([w(0.02, -0.185, R - 0.01), w(0.045, -0.16, R + 0.0), w(0.046, -0.12, -0.15), w(0.038, -0.1, -0.13)], 4), 0.006, RUB, k=8))
    # drum magazine, axis along the bore so its shoulders show from above
    dy, dz = -0.03, -0.212
    hard.append(hs.lathe([(0, 0), (0.05, 0), (0.068, 0.004), (0.072, 0.012), (0.072, 0.046), (0.068, 0.054), (0.05, 0.058), (0, 0.058)],
                         loc=w(0, dy, dz), rot=(90, 0, 0), segs=20, material=GREY))
    hard.append(hs.cyl(0.074, 0.016, w(0, dy - 0.029, dz), rot=(90, 0, 0), segs=20, material=DARK))
    hard.append(hs.cyl(0.018, 0.01, w(0, dy - 0.06, dz), rot=(90, 0, 0), segs=12, material=BARE))
    soft.append(hs.bolts([w(0.048 * math.cos(rad(a)), dy - 0.058, dz + 0.048 * math.sin(rad(a))) for a in range(30, 360, 60)], r=0.006, h=0.004, normal=(0, -1, 0)))
    for a in (0, 60, 120):
        hard.append(hs.box((0.088, 0.005, 0.008), w(0, dy - 0.059, dz), rot=(0, a, 0), material=DARK))
    hard.append(hs.box((0.04, 0.06, 0.012), w(0, -0.47, ZB + 0.024), material=DARK))
    hard.append(hs.box((0.034, 0.05, 0.012), w(0, -0.47, ZB + 0.034), material="emit_white"))
    o = mkpart("weapon", hard, soft, G, parent, bevel=0.0025)
    hs.marker("muzzle", w(0, -0.518, ZB), parent=o)
    hs.marker("grip_l", w(0, 0, 0), parent=o)
    return o

# ------------------------------------------------------------------ assembly

pelvis = build_pelvis()
torso = build_torso(pelvis)
head = build_head(torso)
backpack = build_backpack(torso)

ua_h, ua_s = arm_upper_common()
fa_h, fa_s = arm_fore_common()
for side in ("l", "r"):
    M = M_ARM[side]
    last = side == "r"
    ph, ps = pauldron(side)
    eh, es = fore_extra(side)
    hh, hsft = hand(fist=True)
    uh, us = (ua_h, ua_s) if last else (cp(ua_h), cp(ua_s))
    fh, fs = (fa_h, fa_s) if last else (cp(fa_h), cp(fa_s))
    xf([uh, us, ph, ps, fh, fs, eh, es, hh, hsft], M)
    up = mkpart(f"arm_{side}_upper", [uh, ph], [us, ps], M @ SH, torso)
    fo = mkpart(f"arm_{side}_fore", [fh, eh], [fs, es], M @ EL, up)
    hd = mkpart(f"hand_{side}", hh, hsft, M @ WR, fo, bevel=0.002)
    if side == "r":
        weapon = build_weapon(hd, M @ GRIP)

lu_h, lu_s = leg_upper()
ll_h, ll_s = leg_lower()
ft_h, ft_s = foot()
for side in ("l", "r"):
    M, MF = M_LEG[side], M_FOOT[side]
    last = side == "r"
    uh, us = (lu_h, lu_s) if last else (cp(lu_h), cp(lu_s))
    lh, ls = (ll_h, ll_s) if last else (cp(ll_h), cp(ll_s))
    fh, fs = (ft_h, ft_s) if last else (cp(ft_h), cp(ft_s))
    if side == "r":
        uh = uh + [TH.shell(0.69, 0.775, -66, -34, 0.0215, 0.004, GREY, nu=4, nv=2)]
        us = us + [bolt(TH.pt(z, a, 0.0255), TH.nrm(z, a), r=0.005, h=0.003) for z in (0.7, 0.765) for a in (-62, -38)]
    # knee boss: the left one is a mismatched replacement
    lh = lh + [dome((KNEE.x, -0.014, KNEE.z + 0.006), (0.077, 0.085, 0.088), (0, -1, 0.12), 20, 0.008, ORANGE if side == "r" else DARK, nphi=16, nth=2)]
    xf([uh, us, lh, ls], M)
    xf([fh, fs], MF)
    up = mkpart(f"leg_{side}_upper", uh, us, M @ HIPJ, pelvis)
    lo = mkpart(f"leg_{side}_lower", lh, ls, M @ KNEE, up)
    ft = mkpart(f"foot_{side}", fh, fs, MF @ ANK, lo)
    a = MF @ ANK
    hs.marker(f"sole_{side}", (a.x, a.y - 0.05, 0.0), parent=ft)

if INNER in bpy.data.materials:
    bpy.data.materials.remove(bpy.data.materials[INNER])
zs = [(o.matrix_world @ v.co).z for o in bpy.data.objects if o.type == "MESH" for v in o.data.vertices]
print(f"  height {min(zs):.3f} .. {max(zs):.3f}")
import rigdata
rigdata.write(os.path.join(HERE, "..", "data", "fitter.rig.json"), {
    "grip_r": M_ARM["r"] @ GRIP, "grip_l": M_ARM["l"] @ GRIP,
    **{f"{k}_{sd}": M_FOOT[sd] @ Vector((ANK.x, y, 0.0)) for sd in ("l", "r") for k, y in (("heel", 0.085), ("ball", -0.125), ("toe", -0.222))},
})
hs.export("hero_fitter", ao_dist=0.22)   # short-range occlusion: contact shadows, not whole-body murk
print(f"DONE in {time.time() - T0:.1f}s")
