"""Lasher: a four-legged dock machine that locks and cuts container lashings.

Front faces Blender -Y. The machine's own left is +X. Every part is rigid, at identity
rotation in the rest pose, with its origin on its joint pivot (see the table printed at the end).
Legs and arms are built once in a flat 'link' frame, posed, then copied and mirrored so
left and right match exactly.
"""
import sys, os, math, time
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "lib"))
import hs, bpy, bmesh
from mathutils import Vector, Matrix

T0 = time.time()
hs.reset()

YEL, DARK, BARE, RUB, CHROME, BLACK, AMBER, GLASS, HEAT = (
    "paint_yellow", "steel_dark", "steel_bare", "rubber_black", "chrome", "paint_black", "emit_amber", "glass_dark", "steel_rusty")

# ------------------------------------------------------------------ helpers

def rad(d): return math.radians(d)
def Rx(d): return Matrix.Rotation(rad(d), 4, "X")
def Ry(d): return Matrix.Rotation(rad(d), 4, "Y")
def Rz(d): return Matrix.Rotation(rad(d), 4, "Z")
def Tr(*v): return Matrix.Translation(Vector(v[0] if len(v) == 1 else v))

def flat(x):
    out = []
    for i in (x if isinstance(x, (list, tuple)) else [x]):
        if isinstance(i, (list, tuple)): out += flat(i)
        elif i is not None: out.append(i)
    return out

def xf(objs, M):
    """Transform mesh data of every object by M (objects stay at identity)."""
    for o in flat(objs):
        o.data.transform(M)
        if M.determinant() < 0: o.data.flip_normals()
    return objs

def copy(o, M=None):
    me = o.data.copy()
    c = bpy.data.objects.new(o.name + "_c", me)
    bpy.context.scene.collection.objects.link(c)
    if M is not None:
        me.transform(M)
        if M.determinant() < 0: me.flip_normals()
    return c

MIR = Matrix.Scale(-1, 4, (1, 0, 0))
def sym(objs):
    """The objects plus their mirror images across X = 0."""
    objs = flat(objs)
    return objs + [copy(o, MIR) for o in objs]

def cylx(r, h, loc, segs=20, mat=DARK, r2=None): return hs.cyl(r, h, loc, rot=(0, 90, 0), segs=segs, material=mat, r2=r2)
def cyly(r, h, loc, segs=20, mat=DARK, r2=None): return hs.cyl(r, h, loc, rot=(90, 0, 0), segs=segs, material=mat, r2=r2)
def cylz(r, h, loc, segs=20, mat=DARK, r2=None): return hs.cyl(r, h, loc, segs=segs, material=mat, r2=r2)

def arc(cx, cz, r, a0, a1, n=8):
    return [(cx + r * math.cos(rad(a0 + (a1 - a0) * i / n)), cz + r * math.sin(rad(a0 + (a1 - a0) * i / n))) for i in range(n + 1)]

def stadium(L, r0, r1, n=8):
    """Outline of a tapered link: circle r0 at the origin, r1 at (L, 0), joined by tangents."""
    b = math.degrees(math.asin((r0 - r1) / L))
    return arc(L, 0, r1, -(90 - b), 90 - b, n) + arc(0, 0, r0, 90 - b, 270 + b, n)

def plate(profile, thick, y=0.0, mat=YEL):
    """A plate lying in the XZ plane, centred at y."""
    return hs.prism(profile, thick, (0, y, 0), material=mat)

def plan(pts, thick, zc, mat=DARK):
    """A plate lying flat: outline in world XY, centred at height zc."""
    return hs.prism([(x, -y) for x, y in pts], thick, (0, 0, zc), rot=(90, 0, 0), material=mat)

def yz(pts, width, xc=0.0, mat=YEL):
    """A section drawn in world YZ, extruded along X."""
    return hs.prism(pts, width, (xc, 0, 0), rot=(0, 0, 90), material=mat)

def strip(pts, t, width, y=0.0, mat=YEL):
    """A flange: polyline in XZ thickened by t to its left, extruded 'width' along Y."""
    n = len(pts)
    off = []
    for i in range(n):
        a = Vector(pts[max(i - 1, 0)]); b = Vector(pts[min(i + 1, n - 1)])
        d = (b - a).normalized()
        off.append((pts[i][0] - d.y * t, pts[i][1] + d.x * t))
    return hs.prism(list(pts) + off[::-1], width, (0, y, 0), material=mat)

def tbox(x0, x1, s0, s1, z0=0.0, z1=0.0, y0=0.0, y1=0.0, mat=YEL):
    """A tapered box along X: section (width_y, depth_z) s0 at x0 and s1 at x1."""
    bm = bmesh.new()
    vs = []
    for x, (w, d), zc, yc in ((x0, s0, z0, y0), (x1, s1, z1, y1)):
        vs.append([bm.verts.new((x, yc + sy * w / 2, zc + sz * d / 2)) for sy, sz in ((-1, -1), (1, -1), (1, 1), (-1, 1))])
    a, b = vs
    bm.faces.new(a[::-1]); bm.faces.new(b)
    for i in range(4):
        j = (i + 1) % 4
        bm.faces.new((a[i], a[j], b[j], b[i]))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    return hs._new("tbox", bm, mat)

def along(a, b):
    a, b = Vector(a), Vector(b)
    d = b - a
    q = Vector((0, 0, 1)).rotation_difference(d.normalized())
    return Matrix.Translation(a) @ q.to_matrix().to_4x4(), d.length

def rod(a, b, r, mat=DARK, segs=12, r2=None):
    M, L = along(a, b)
    o = hs.cyl(r, L, (0, 0, L / 2), segs=segs, material=mat, r2=r2)
    o.data.transform(M)
    return o

def bellows(a, b, r0, r1, n=5, mat=RUB, segs=14):
    M, L = along(a, b)
    prof = []
    for i in range(2 * n + 1):
        t = i / (2 * n)
        prof.append(((r0 + (r1 - r0) * t) * (1.0 if i % 2 == 0 else 0.74), L * t))
    o = hs.lathe(prof, segs=segs, material=mat)
    o.data.transform(M)
    return o

def tube(points, r, mat=RUB, res=3, bev=1, smooth=True, closed=False):
    cu = bpy.data.curves.new("tube", "CURVE")
    cu.dimensions = "3D"; cu.bevel_depth = r; cu.bevel_resolution = bev; cu.use_fill_caps = True
    if smooth:
        sp = cu.splines.new("BEZIER")
        sp.bezier_points.add(len(points) - 1)
        for bp, p in zip(sp.bezier_points, points):
            bp.co = p; bp.handle_left_type = bp.handle_right_type = "AUTO"
        sp.resolution_u = res
    else:
        sp = cu.splines.new("POLY")
        sp.points.add(len(points) - 1)
        for pt, p in zip(sp.points, points): pt.co = (*p, 1)
    sp.use_cyclic_u = closed
    o = bpy.data.objects.new("tube", cu)
    bpy.context.scene.collection.objects.link(o)
    dg = bpy.context.evaluated_depsgraph_get()
    me = bpy.data.meshes.new_from_object(o.evaluated_get(dg))
    bpy.data.objects.remove(o)
    m = bpy.data.objects.new("tube", me)
    bpy.context.scene.collection.objects.link(m)
    me.materials.append(hs.mat(mat))
    return m

def ring_pts(c, r, n, axis="y", phase=0.0):
    out = []
    for i in range(n):
        a = rad(phase + 360 * i / n)
        u, v = r * math.cos(a), r * math.sin(a)
        out.append({"x": (c[0], c[1] + u, c[2] + v), "y": (c[0] + u, c[1], c[2] + v), "z": (c[0] + u, c[1] + v, c[2])}[axis])
    return out

def cap(c, r, side, axis="y", n=6, mat=BARE, h=0.018, bolt=0.007):
    """A bolted bearing cap on a pin end. side = +1 or -1 along the axis."""
    ax = {"x": (1, 0, 0), "y": (0, 1, 0), "z": (0, 0, 1)}[axis]
    nrm = tuple(side * k for k in ax)
    f = {"x": cylx, "y": cyly, "z": cylz}[axis]
    top = tuple(c[i] + nrm[i] * h for i in range(3))
    prof = [(0, 0), (r, 0), (r, h * 0.7), (r * 0.9, h), (r * 0.42, h), (r * 0.36, h * 1.5), (0, h * 1.5)]
    o = hs.lathe(prof, segs=14, material=mat)
    q = Vector((0, 0, 1)).rotation_difference(Vector(nrm))
    o.data.transform(Matrix.Translation(Vector(c)) @ q.to_matrix().to_4x4())
    return [NOBEV(o), NOBEV(hs.bolts(ring_pts(top, r * 0.68, n, axis, 15), r=bolt, h=0.005, normal=nrm, material=DARK))]

def hazard(M, length, height, n, thick=0.006):
    """A row of slanted black blocks in the local XZ plane (Y is the surface normal)."""
    out = []
    w = length / n
    s = height * 0.6
    for i in range(n):
        x0 = -length / 2 + i * w
        o = hs.prism([(x0, -height / 2), (x0 + w * 0.5, -height / 2), (x0 + w * 0.5 + s, height / 2), (x0 + s, height / 2)], thick, material=BLACK)
        o.data.transform(M)
        out.append(o)
    return out

def _bolts(positions, r=0.012, h=0.008, normal=(0, 0, 1), material=BARE, name="bolts"):
    """Hex bolt heads without the hidden underside (cheaper than hs.bolts)."""
    q = Vector((0, 0, 1)).rotation_difference(Vector(normal).normalized()).to_matrix().to_4x4()
    bm = bmesh.new()
    for p in positions:
        M = Matrix.Translation(Vector(p)) @ q
        lo = [bm.verts.new(M @ Vector((r * math.cos(i * math.pi / 3), r * math.sin(i * math.pi / 3), 0))) for i in range(6)]
        hi = [bm.verts.new(M @ Vector((r * 0.9 * math.cos(i * math.pi / 3), r * 0.9 * math.sin(i * math.pi / 3), h))) for i in range(6)]
        for i in range(6):
            j = (i + 1) % 6
            bm.faces.new((lo[i], lo[j], hi[j], hi[i]))
        bm.faces.new(hi)
    return hs._new(name, bm, material)
hs.bolts = _bolts          # local override only; hs.py itself is untouched

def cutmany(target, cutters):
    return hs.cut(target, hs.join(flat(cutters)))

def hole_y(target, holes, mat=DARK):
    return cutmany(target, [cyly(r, 1.0, (x, 0, z), segs=16, mat=mat) for x, z, r in holes])

def bevel(o, w, segs=2, angle=35):
    hs._mod(o, "BEVEL", width=w, segments=segs, limit_method="ANGLE", angle_limit=rad(angle), harden_normals=False, miter_outer="MITER_ARC")
    return hs._apply_mods(o)

def NOBEV(o):
    o["nobev"] = 1
    return o

def ntris(o): return sum(len(p.vertices) - 2 for p in o.data.polygons)

def asm(name, *groups):
    """Join groups of (objects, bevel width, bevel segments) into one mesh. Width 0 leaves the group raw."""
    outs = []
    for objs, w, segs in groups:
        objs = flat(objs)
        keep = [o for o in objs if not o.get("nobev")]
        outs += [o for o in objs if o.get("nobev")]
        if not keep: continue
        o = hs.join(keep)
        if w > 0: bevel(o, w, segs)
        outs.append(o)
    if os.environ.get("LASHER_DEBUG"): print("ASM", name, [ntris(o) for o in outs])
    return hs.join(outs) if len(outs) > 1 else outs[0]

def autosharp(o, ang=38):
    bm = bmesh.new(); bm.from_mesh(o.data)
    for e in bm.edges:
        e.smooth = len(e.link_faces) == 2 and e.calc_face_angle(0.0) < rad(ang)
    bm.to_mesh(o.data); bm.free()

def inset_big(o, ratio=0.021, t=0.008):
    """Give large flat faces an inner ring of vertices so baked edge wear and AO stay near the edges
    instead of being smeared across the whole face."""
    bm = bmesh.new(); bm.from_mesh(o.data)
    fs = [f for f in bm.faces if f.calc_area() / max(f.calc_perimeter(), 1e-6) > ratio]
    if fs: bmesh.ops.inset_individual(bm, faces=fs, thickness=t, depth=0.0, use_even_offset=True)
    bm.to_mesh(o.data); bm.free()

PIVOTS = []
def P(name, mesh, pivot, parent=None):
    o = hs.part(name, [mesh], pivot, parent, do_finish=False)
    inset_big(o)
    autosharp(o)
    hs.finish(o, bevel=0)
    o.data.name = name
    PIVOTS.append((name, tuple(round(v, 4) for v in pivot)))
    return o

def mx(p): return (-p[0], p[1], p[2])
def tp(M, p): return tuple(M @ Vector(p))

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
    a = Vector((0.20, 0, 0.19))
    b = M_UP.inverted() @ (M_LO @ Vector((-TAIL, 0, 0)))
    m, r = hyd(a, b, 0.037, split=0.58, y_w=0.08, boot=0.08)
    med += m; raw += r
    for s in (-1, 1):
        med.append(plate([(0.15, 0.114), (0.25, 0.118), (0.228, 0.202), (0.20, 0.222), (0.172, 0.202)], 0.014, s * 0.037))
    # hose run along the top flange with strap clips
    for y, rr, mt in ((-0.058, 0.011, RUB), (0.056, 0.009, RUB)):
        raw.append(tube([(0.035, y, 0.085), (0.06, y, 0.118), (0.11, y, 0.132), (0.30, y, 0.142), (0.54, y, 0.119), (0.67, y, 0.096), (0.72, y, 0.078)], rr, mt, res=2))
    for x, z, ry in ((0.13, 0.126, -5), (0.40, 0.132, 5), (0.61, 0.108, 10)):
        raw.append(hs.box((0.024, 0.15, 0.008), (x, 0, z + 0.013), rot=(0, ry, 0), material=BARE))
    raw += [hs.bolts([(x, s * 0.066, z) for x, z in ((0.22, 0.129), (0.46, 0.117), (0.64, 0.091)) for s in (-1, 1)], r=0.007, h=0.005, material=BARE)]
    return xf(asm("upper", (big, 0.006, 1), (med, 0.003, 1), (raw, 0, 0)), M_UP)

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
    m, r = hyd((0.07, 0, -0.085), (L - 0.035, 0, -0.068), 0.02, split=0.55, y_w=0.045, boot=0.05)
    med += m; raw += r
    med += [hs.box((0.04, 0.04, 0.04), (0.07, 0, -0.065), material=DARK)]
    med += [tbox(0.05, 0.33, (0.04, 0.02), (0.036, 0.018), 0.064, 0.052, mat=DARK)]
    raw += [hs.bolts([(0.08 + i * 0.075, 0, 0.0735 - i * 0.0032) for i in range(4)], r=0.005, h=0.004, material=BARE)]
    raw.append(tube([(0.33, 0, 0.052), (0.38, 0.0, 0.075), (L + 0.02, 0.0, 0.085), (L + 0.06, 0, 0.05)], 0.011, res=3))
    raw += [hs.bolts([(x, s * 0.047, z) for x in (0.06, 0.32) for z in (-0.03, 0.03) for s in (-1, 1)], r=0.005, h=0.004, normal=(0, 1, 0), material=BARE)]
    return xf(asm("uarm", (big, 0.005, 1), (med, 0.0025, 1), (raw, 0, 0)), M_AU)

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
    raw.append(cylx(0.027, 0.016, (0.495, 0, 0), segs=10, mat=AMBER))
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
HEAD_S = 1.3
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

    # --- rear pack: battery and hydraulics with fins, top fan, accumulators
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
    big.append(hs.box((0.78, 0.07, 0.09), (0, 0.915, 0.85), material=DARK))
    big.append(hs.box((0.52, 0.012, 0.07), (0, 0.953, 0.85), material=YEL))
    raw += hazard(Tr(0, 0.959, 0.85), 0.48, 0.05, 7)
    lr.append(tube(ring_pts((0.32, 0.96, 0.82), 0.03, 8, "y"), 0.008, BARE, closed=True, res=1))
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
    return asm("body", (big + sym(lb), 0.008, 1), (med + sym(lm), 0.003, 1), (raw + sym(lr), 0, 0))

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

body = P("body", build_body(), (0, 0, 0))

yaw, pitch, eye, eye_c = build_head()
p_yaw = P("head_yaw", yaw, (MAST[0], MAST[1], HEAD_YAW_Z), body)
p_pitch = P("head_pitch", pitch, (MAST[0], MAST[1], HEAD_PITCH_Z), p_yaw)
P("eye", eye, eye_c, p_pitch)
hs.marker("eye_socket", (eye_c[0], eye_c[1] - 0.01, eye_c[2]), p_pitch)
lamp = hs.lathe([(0.0, -0.035), (0.03, -0.035), (0.03, 0.02), (0.02, 0.035), (0.0, 0.035)], BEACON, segs=12, material=AMBER)
P("beacon", lamp, BEACON, body)
hs.marker("beacon_socket", BEACON, body)

SEG = {}
leg_meshes = [build_hip(), build_upper(), build_lower(), build_foot()]
SOLE = Vector((ANK.x, 0, GROUND))
for key, ((hx, hy), ang) in HIPS.items():
    M = Tr(hx, hy, HIP_Z) @ Rz(ang)
    piv = [tp(M, p) for p in ((0, 0, 0), P1, KNEE, ANK)]
    sole = tp(M, SOLE)
    for side, mir in ((key, False), (key[0] + "r", True)):
        par = body
        for nm, mesh, pv in zip(("hip", "upper", "lower", "foot"), leg_meshes, piv):
            o = copy(mesh, MIR @ M if mir else M)
            par = P(f"leg_{side}_{nm}", o, mx(pv) if mir else pv, par)
        hs.marker(f"foot_{side}_tip", mx(sole) if mir else sole, par)
for m in leg_meshes: bpy.data.objects.remove(m)

arm_common = [build_shoulder(), build_upper_arm(), build_forearm()]
tools = {"l": build_driver(), "r": build_lance()}
MA = Tr(SHO[0], SHO[1], SH_Z) @ Rz(-90) @ Matrix.Scale(ARM_S, 4)
for side, mir, tip in (("l", False, TIP_L), ("r", True, TIP_R)):
    MM = MIR @ MA if mir else MA
    fx = (lambda p: mx(tp(MA, p))) if mir else (lambda p: tp(MA, p))
    par = P(f"arm_{side}_shoulder", copy(arm_common[0], MM), fx((0, 0, -0.135)), body)
    par = P(f"arm_{side}_upper", copy(arm_common[1], MM), fx((0, 0, 0)), par)
    par = P(f"arm_{side}_fore", copy(arm_common[2], MM), fx(ELB), par)
    t = tools[side]; xf(t, MM)
    par = P(f"arm_{side}_tool", t, fx(WRI), par)
    hs.marker(f"tool_{side}_tip", fx(WRI + tip * Vector((math.cos(rad(AF)), 0, -math.sin(rad(AF))))), par)
for m in arm_common: bpy.data.objects.remove(m)

# ------------------------------------------------------------------ checks and export

known = set(__import__("json").load(open(os.path.join(hs.ROOT, "art", "materials.json")))["materials"])
used = {m.name for o in bpy.data.objects if o.type == "MESH" for m in o.data.materials}
assert used <= known, f"unknown materials: {used - known}"
for n, p in PIVOTS: print(f"PIVOT {n:18s} {p}")
for o in bpy.data.objects:
    if o.type == "EMPTY": print(f"MARKER {o.name:16s} {tuple(round(v, 4) for v in o.matrix_world.translation)} parent={o.parent.name}")
for o in bpy.data.objects:
    if o.type == "MESH": print(f"TRIS {o.name:18s} {sum(len(p.vertices) - 2 for p in o.data.polygons)}")
meshes = [o for o in bpy.data.objects if o.type == "MESH"]
bpy.context.view_layer.update()
hs.bake(meshes, ground=0.0)
# One-segment bevels and unbevelled small parts read as fully convex to the bake, so ease the wear
# mask back; otherwise whole faces chip to bare metal.
WEAR = 0.72
for o in meshes:
    col = o.data.color_attributes["Col"]
    for d in col.data:
        c = d.color
        d.color = (c[0], c[1] * WEAR, c[2], c[3])
hs.export("char_lasher", do_bake=False)
print(f"TIME {time.time() - T0:.1f}s")
