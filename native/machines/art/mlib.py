"""Fleet component library for the port machines (extends native/art/lib/hs.py, which is imported, never edited).

Everything here follows the conventions in hs.py: metres, front faces Blender -Y, a model is a tree of
rigid parts with origins on joint pivots, materials by library name, vertex colour Col = AO / wear / grime.

On top of that this module adds what an animated, breakable machine needs:
  * ram(): a hydraulic cylinder as TWO parts (barrel on one link, rod on the other) so the body can
    keep both ends on their pins at any joint angle;
  * damage(): a damaged-state variant of a part (impact craters, scorch, bare metal);
  * a RIG record written beside the model (pivots, parents, joint axes, ram ends, markers, shootable
    groups) which the runtime body and the checks read.
"""
import sys, os, math, json, random
HERE = os.path.dirname(os.path.abspath(__file__))
NATIVE = os.path.dirname(os.path.dirname(HERE))
sys.path.insert(0, os.path.join(NATIVE, "art", "lib"))
import hs, bpy, bmesh
from mathutils import Vector, Matrix
from mathutils.bvhtree import BVHTree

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
    if os.environ.get("MACHINE_DEBUG"): print("ASM", name, [ntris(o) for o in outs])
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

# ====================================================================== fleet additions

def g3(p):
    """Blender (x, y, z) to Godot (x, z, -y), rounded for the rig record."""
    return [round(p[0], 5), round(p[2], 5), round(-p[1], 5)]

RIG = {"parts": {}, "legs": [], "arms": [], "rams": [], "lamps": [], "markers": {}, "groups": {}, "detach": {}, "head": None}

def part(name, mesh, pivot, parent=None, axis=None, limits=None, group=None):
    """A rigid part with rig metadata. axis: hinge axis in Blender world space at rest (sign is
    irrelevant to the solver). limits: (lo, hi) degrees about that axis from rest. group: shootable part."""
    o = P(name, mesh, pivot, parent)
    RIG["parts"][name] = {"parent": parent.name if parent is not None else None, "pivot": g3(pivot),
                          "axis": g3(Vector(axis).normalized()) if axis is not None else None,
                          "limits": list(limits) if limits else None, "group": group}
    if group:
        RIG["groups"].setdefault(group, []).append(name)
    if name.startswith("lamp_"):
        RIG["lamps"].append(name)
    return o

def mark(name, loc, parent):
    hs.marker(name, loc, parent)
    RIG["markers"][name] = {"parent": parent.name, "pos": g3(loc)}

def ram(a, b, r, y_w=0.07, lc=0.60, lr=0.62, pin=(0, 1, 0), feed=True):
    """A hydraulic cylinder from pin a to pin b as two meshes: (barrel pivoting on a, rod pivoting on b).
    lc, lr: barrel and rod lengths as fractions of the rest pin distance. Returns (cyl, rod, info)."""
    a, b = Vector(a), Vector(b)
    d = b - a
    D = d.length
    u = d / D
    Lc, Lr = lc * D, lr * D
    q = Vector((0, 1, 0)).rotation_difference(Vector(pin).normalized()).to_matrix().to_4x4()
    def eye(c, rr, w):
        out = [cyly(rr * 0.85, w * 0.55, (0, 0, 0), segs=12, mat=DARK), cyly(rr * 0.42, w, (0, 0, 0), segs=8, mat=BARE)]
        for o in out: o.data.transform(Matrix.Translation(c) @ q)
        return out
    cyl = [rod(a + u * r * 0.6, a + u * Lc, r, DARK, 14),
           rod(a + u * (Lc - 0.006), a + u * (Lc + 0.028), r * 1.16, BARE, 14),      # gland nut
           rod(a + u * r * 0.5, a + u * (r * 0.5 + 0.02), r * 1.12, BARE, 14)]       # base weld ring
    cyl += eye(a, r, y_w)
    if feed:
        n = u.cross(Vector(pin).normalized()).normalized()
        pa, pb = a + u * (r + 0.03) + n * r, a + u * (Lc - 0.035) + n * r
        cyl += [rod(pa - n * 0.004, pa + n * 0.012, 0.012, BARE, 6), rod(pb - n * 0.004, pb + n * 0.012, 0.012, BARE, 6)]
        cyl.append(tube([tuple(pa + n * 0.012), tuple(pb + n * 0.012)], 0.005, BARE, smooth=False, bev=0))
    rd = [rod(b - u * Lr, b - u * r * 0.4, r * 0.5, CHROME, 10),
          rod(b - u * (r * 1.9), b - u * r * 0.5, r * 0.78, DARK, 10)]               # rod-end clevis body
    rd += eye(b, r, y_w)
    info = {"rest": round(D, 5), "len_cyl": round(Lc, 5), "len_rod": round(Lr, 5), "r": r,
            "dmin": round(Lr + r * 0.6, 5), "dmax": round(Lc + Lr - 0.03, 5)}
    return hs.join(flat(cyl)), hs.join(flat(rd)), info

def ram_range(a_fn, b_fn, lo, hi, n=40):
    """Min and max pin distance over a joint range; a_fn/b_fn map a joint angle (degrees) to pin positions."""
    ds = [(Vector(a_fn(lo + (hi - lo) * i / n)) - Vector(b_fn(lo + (hi - lo) * i / n))).length for i in range(n + 1)]
    return min(ds), max(ds)

def check_ram(name, info, dmin, dmax):
    ok = dmin >= info["dmin"] and dmax <= info["dmax"]
    print(f"RAM {name:22s} rest={info['rest']:.3f} travel=[{dmin:.3f},{dmax:.3f}] allowed=[{info['dmin']:.3f},{info['dmax']:.3f}] {'ok' if ok else 'FAIL'}")
    if not ok:
        raise RuntimeError(f"ram {name} cannot cover its joint range")

# ---------------------------------------------------------------------- damaged-state variants

def _subdivide_near(bm, pts, radius):
    for _ in range(2):
        es = set()
        for f in bm.faces:
            c = f.calc_center_median()
            if any((c - p).length < radius * 1.6 for p in pts) and f.calc_area() > (radius * 0.35) ** 2:
                es.update(f.edges)
        if not es: break
        bmesh.ops.subdivide_edges(bm, edges=list(es), cuts=1, use_grid_fill=True)
        bmesh.ops.triangulate(bm, faces=[f for f in bm.faces if len(f.verts) > 4])

def damage(o, seed, hits=4, radius=0.09, depth=0.02):
    """A damaged copy of part o named '<part>~dmg', parented to it at the same pivot: impact craters with
    raised bare-metal rims, dented skin and soot. Shown by the body when the part's health is low."""
    rnd = random.Random(seed)
    me = o.data.copy()
    bm = bmesh.new(); bm.from_mesh(me)
    bm.faces.ensure_lookup_table()
    areas = [f.calc_area() for f in bm.faces]
    # pick impact sites on large outward faces, area-weighted
    cand = [f for f in bm.faces if f.calc_area() > 0.002]
    if not cand: cand = list(bm.faces)
    sites = []
    w = [f.calc_area() for f in cand]
    for _ in range(hits * 6):
        f = rnd.choices(cand, weights=w)[0]
        p = f.calc_center_median() + Vector((rnd.uniform(-1, 1), rnd.uniform(-1, 1), rnd.uniform(-1, 1))) * 0.02
        if all((p - s[0]).length > radius * 1.2 for s in sites):
            sites.append((p.copy(), f.normal.copy(), radius * rnd.uniform(0.6, 1.15)))
        if len(sites) >= hits: break
    pts = [s[0] for s in sites]
    _subdivide_near(bm, pts, radius)
    col = bm.loops.layers.color.get("Col") or bm.loops.layers.color.new("Col")
    for v in bm.verts:
        for p, n, rr in sites:
            dd = (v.co - p).length
            if dd < rr:
                t = 1.0 - dd / rr
                v.co -= n * depth * (t * t * (3 - 2 * t)) * (0.7 + 0.6 * rnd.random())
    for f in bm.faces:
        for l in f.loops:
            c = l[col]
            ao, wear, gr = c[0], c[1], c[2]
            for p, n, rr in sites:
                dd = (l.vert.co - p).length
                if dd < rr * 1.9:
                    t = 1.0 - dd / (rr * 1.9)
                    core = max(0.0, 1.0 - dd / (rr * 0.55))
                    wear = max(wear, min(1.0, core * 1.6))                 # bare metal in the crater
                    gr = max(gr, min(1.0, t * 1.5) * (1.0 - core))         # soot ring around it
                    ao = min(ao, 1.0 - 0.55 * t)
            l[col] = (ao, wear, gr, 1.0)
    bm.to_mesh(me); bm.free()
    d = bpy.data.objects.new(o.name + "~dmg", me)
    bpy.context.scene.collection.objects.link(d)
    d.matrix_world = o.matrix_world.copy()
    # torn metal: a few curled petals and a dark hole at each site
    extras = []
    for p, n, rr in sites:
        wp = o.matrix_world @ p
        q = Vector((0, 0, 1)).rotation_difference(n.normalized()).to_matrix().to_4x4()
        M = Matrix.Translation(wp - n * depth * 0.6) @ q
        hole = hs.lathe([(0.0, -0.002), (rr * 0.30, 0.0), (rr * 0.36, 0.006), (rr * 0.30, 0.012), (rr * 0.22, 0.004), (0.0, 0.002)], segs=9, material=BLACK)
        hole.data.transform(M); extras.append(hole)
        for k in range(rnd.randint(3, 5)):
            a = rnd.uniform(0, 360)
            pet = hs.prism([(0, 0), (rr * 0.22, 0), (rr * 0.05, rr * rnd.uniform(0.25, 0.5))], 0.004, material=BARE)
            pet.data.transform(M @ Rz(a) @ Tr(rr * 0.3, 0, 0.004) @ Ry(-rnd.uniform(15, 55)) @ Rx(90))
            extras.append(pet)
    if extras:
        ex = hs.join(extras)
        hs.finish(ex, bevel=0)
        cc = ex.data.color_attributes.new("Col", "FLOAT_COLOR", "CORNER") if "Col" not in ex.data.color_attributes else ex.data.color_attributes["Col"]
        for c in cc.data: c.color = (0.6, 0.9, 0.5, 1.0)
        ex.data.transform(o.matrix_world.inverted())
        tmp = bpy.data.objects.new("t", ex.data); bpy.context.scene.collection.objects.link(tmp)
        tmp.matrix_world = o.matrix_world.copy()
        bpy.data.objects.remove(ex)
        j = _join_keep_col([d, tmp])
        j.name = o.name + "~dmg"; j.data.name = j.name
        d = j
    mw = d.matrix_world.copy()
    d.parent = o
    d.matrix_world = mw
    return d

def _join_keep_col(objs):
    """Join objects that share a world matrix, keeping vertex colours (hs.join drops nothing but re-links)."""
    import bpy
    bpy.ops.object.select_all(action="DESELECT")
    for x in objs: x.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]
    bpy.ops.object.join()
    return objs[0]

# ---------------------------------------------------------------------- finish and export

def _group_box(parts):
    lo = Vector((1e9, 1e9, 1e9)); hi = -lo
    for pn in parts:
        o = bpy.data.objects[pn]
        for v in o.data.vertices:
            w = o.matrix_world @ v.co
            lo = Vector((min(lo.x, w.x), min(lo.y, w.y), min(lo.z, w.z))); hi = Vector((max(hi.x, w.x), max(hi.y, w.y), max(hi.z, w.z)))
    return lo, hi

def body_record(mid, spec):
    """The data file the simulation reads (body contract v1): hit shapes come from the model itself,
    in the rest pose and the actor's local frame (Godot axes); the gameplay numbers come from spec."""
    out = {"id": mid, "contract": 1}
    for k in ("radius", "height", "mass", "max_speed", "turn_rate"): out[k] = spec[k]
    # what the machine can still do when crippled (fractions of the figures above); a hint for the simulation
    if "degraded" in spec: out["degraded"] = spec["degraded"]
    if "gaits" in spec: out["gaits"] = spec["gaits"]
    out["parts"] = {}
    for g, ps in spec["parts"].items():
        assert g in RIG["groups"], f"body spec names unknown part {g}"
        src = ps.get("shape_from", RIG["groups"][g])
        lo, hi = _group_box(src)
        c = (lo + hi) / 2; sz = hi - lo
        kind = ps.get("shape", "box")
        if kind == "box":
            shape = {"type": "box", "size": [round(sz.x, 3), round(sz.z, 3), round(sz.y, 3)], "offset": g3(c)}
        elif kind == "capsule":
            shape = {"type": "capsule", "size": [round(max(sz.x, sz.y) / 2, 3), round(sz.z, 3)], "offset": g3(c)}
        else:
            shape = {"type": "sphere", "size": [round(max(sz) / 2, 3)], "offset": g3(c)}
        out["parts"][g] = {"hp": ps["hp"], "armour": ps["armour"], "weak": ps["weak"], "shape": shape}
    assert set(out["parts"]) == set(RIG["groups"]), "every shootable group needs a body spec"
    out["actions"] = spec["actions"]
    out["sockets"] = spec["sockets"]
    for sname in out["sockets"]: assert sname in RIG["markers"], f"unknown socket {sname}"
    d = os.path.join(NATIVE, "machines", mid)
    os.makedirs(d, exist_ok=True)
    with open(os.path.join(d, mid + ".body.json"), "w") as f:
        json.dump(out, f, indent=1)

def finalize(mid, budget, wear_ease=0.72, damage_groups=None, body=None):
    """Material check, bake, damaged variants, budgets, export to assets/gen/mach_<id>.glb, rig record."""
    known = set(json.load(open(os.path.join(NATIVE, "art", "materials.json")))["materials"])
    addp = os.path.join(NATIVE, "machines", "materials.add.json")
    if os.path.exists(addp): known |= set(json.load(open(addp))["materials"])
    used = {m.name for o in bpy.data.objects if o.type == "MESH" for m in o.data.materials}
    assert used <= known, f"unknown materials: {used - known}"
    meshes = [o for o in bpy.data.objects if o.type == "MESH"]
    missing = [o.name for o in meshes if o.name not in RIG["parts"]]
    assert not missing, f"parts without rig metadata: {missing}"
    bpy.context.view_layer.update()
    if body is not None: body_record(mid, body)
    hs.bake(meshes, ground=0.0)
    for o in meshes:
        colr = o.data.color_attributes["Col"]
        for d in colr.data:
            c = d.color
            d.color = (c[0], c[1] * wear_ease, c[2], c[3])
    tris = {o.name: ntris(o) for o in meshes}
    surfaces = sum(len(o.data.materials) for o in meshes)
    k = 0
    for gname in (damage_groups or {}):
        spec = damage_groups[gname]
        for pn in RIG["groups"].get(gname, []):
            if pn.startswith("lamp_"): continue
            o = bpy.data.objects[pn]
            if ntris(o) < 200: continue
            k += 1
            damage(o, seed=1000 + k * 37, hits=spec.get("hits", 4), radius=spec.get("radius", 0.09), depth=spec.get("depth", 0.02))
    total = sum(tris.values())
    stats = {"triangles": total, "parts": len(meshes), "surfaces": surfaces}
    print(f"STATS {mid} {stats} budget={budget}")
    for key in ("triangles", "parts", "surfaces"):
        if stats[key] > budget[key]:
            raise RuntimeError(f"BUDGET {mid}: {key} {stats[key]} > {budget[key]}")
    RIG["id"] = mid
    RIG["stats"] = stats
    RIG["budget"] = budget
    RIG["tris"] = tris
    os.makedirs(os.path.join(NATIVE, "machines", "data"), exist_ok=True)
    with open(os.path.join(NATIVE, "machines", "data", mid + ".rig.json"), "w") as f:
        json.dump(RIG, f, indent=1, sort_keys=True)
    hs.export("mach_" + mid, do_bake=False)
