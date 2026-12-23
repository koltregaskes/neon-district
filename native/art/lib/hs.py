"""Hard-surface modelling helpers for headless Blender (bpy module).

Conventions (the contract between art generators and the game):
  * Units are metres. Blender Z is up; the exporter converts to glTF/Godot Y up.
    A model's FRONT faces Blender -Y, which becomes +Z in Godot.
  * A model is a tree of rigid PARTS. Each part is one mesh object whose origin is its
    joint pivot. Part names are stable identifiers used by the game's animation code.
  * Materials are referenced BY NAME from art/materials.json; no textures are embedded.
    The game replaces every surface material with the master shader instance of that name.
  * Vertex colour "Col": R = ambient occlusion (1 open, 0 occluded), G = convex edge wear
    (1 on exposed edges), B = grime (1 dirty), A = 1.
  * No UVs are needed for body surfaces (the master shader is triplanar in object space).
    Decal quads carry UVs into the decal atlas.
"""
import bpy, bmesh, math, random, os
from mathutils import Vector, Matrix, Euler
from mathutils.bvhtree import BVHTree

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
GEN = os.path.join(ROOT, "assets", "gen")

# ---------------------------------------------------------------- scene

def reset():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    for b in (bpy.data.meshes, bpy.data.materials, bpy.data.curves, bpy.data.objects):
        for x in list(b):
            b.remove(x)

_mats = {}

def mat(name, color=(0.5, 0.5, 0.5)):
    """Material slot by library name. Colour is only for Blender-side sanity."""
    if name not in _mats or name not in bpy.data.materials:
        m = bpy.data.materials.new(name)
        m.diffuse_color = (*color, 1)
        _mats[name] = m
    return bpy.data.materials[name]

def _link(o):
    bpy.context.scene.collection.objects.link(o)
    return o

def _new(name, bm, material):
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    o = _link(bpy.data.objects.new(name, me))
    if material:
        me.materials.append(mat(material) if isinstance(material, str) else material)
    return o

def _xf(o, loc=(0, 0, 0), rot=(0, 0, 0), scale=(1, 1, 1)):
    o.matrix_world = Matrix.LocRotScale(Vector(loc), Euler([math.radians(a) for a in rot]), Vector(scale))
    return o

def apply(o):
    """Bake the object's transform into its mesh."""
    o.data.transform(o.matrix_world)
    o.matrix_world = Matrix.Identity(4)
    if o.matrix_world.determinant() < 0:
        o.data.flip_normals()
    return o

# ---------------------------------------------------------------- primitives

def box(size, loc=(0, 0, 0), rot=(0, 0, 0), material="steel_painted", name="box"):
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)
    bmesh.ops.scale(bm, vec=Vector(size), verts=bm.verts)
    return apply(_xf(_new(name, bm, material), loc, rot))

def cyl(r, h, loc=(0, 0, 0), rot=(0, 0, 0), segs=24, material="steel_painted", r2=None, name="cyl", caps=True):
    """Cylinder/cone along local Z, centred."""
    bm = bmesh.new()
    bmesh.ops.create_cone(bm, cap_ends=caps, cap_tris=False, segments=segs, radius1=r, radius2=r if r2 is None else r2, depth=h)
    return apply(_xf(_new(name, bm, material), loc, rot))

def sphere(r, loc=(0, 0, 0), scale=(1, 1, 1), segs=24, rings=12, material="steel_painted", name="sph"):
    bm = bmesh.new()
    bmesh.ops.create_uvsphere(bm, u_segments=segs, v_segments=rings, radius=r)
    return apply(_xf(_new(name, bm, material), loc, (0, 0, 0), scale))

def prism(profile, depth, loc=(0, 0, 0), rot=(0, 0, 0), material="steel_painted", name="prism"):
    """Extrude a closed 2D profile [(x, z), ...] (counter-clockwise) along local Y by depth, centred."""
    bm = bmesh.new()
    vs = [bm.verts.new((x, -depth / 2, z)) for x, z in profile]
    f = bm.faces.new(vs)
    r = bmesh.ops.extrude_face_region(bm, geom=[f])
    bmesh.ops.translate(bm, vec=(0, depth, 0), verts=[v for v in r["geom"] if isinstance(v, bmesh.types.BMVert)])
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    return apply(_xf(_new(name, bm, material), loc, rot))

def lathe(profile, loc=(0, 0, 0), rot=(0, 0, 0), segs=32, material="steel_painted", name="lathe"):
    """Revolve [(radius, z), ...] around local Z."""
    bm = bmesh.new()
    rings = []
    for r, z in profile:
        if r <= 1e-6:
            rings.append([bm.verts.new((0, 0, z))])   # a single apex vertex, never a collapsed ring
        else:
            rings.append([bm.verts.new((r * math.cos(2 * math.pi * i / segs), r * math.sin(2 * math.pi * i / segs), z)) for i in range(segs)])
    for a, b in zip(rings, rings[1:]):
        for i in range(segs):
            j = (i + 1) % segs
            if len(a) == 1 and len(b) == 1:
                continue
            if len(a) == 1:
                bm.faces.new((a[0], b[j], b[i]))
            elif len(b) == 1:
                bm.faces.new((a[i], a[j], b[0]))
            else:
                bm.faces.new((a[i], a[j], b[j], b[i]))
    if len(rings[0]) > 1: bm.faces.new(list(reversed(rings[0])))
    if len(rings[-1]) > 1: bm.faces.new(rings[-1])
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-6)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    return apply(_xf(_new(name, bm, material), loc, rot))

def tube(points, r, material="rubber_black", segs=10, smooth=True, name="tube", closed=False):
    """Pipe/cable/hose through 3D points (bezier-smoothed when smooth)."""
    cu = bpy.data.curves.new(name, "CURVE")
    cu.dimensions = "3D"
    cu.bevel_depth = r
    cu.bevel_resolution = max(1, segs // 4)
    cu.use_fill_caps = True
    if smooth:
        sp = cu.splines.new("BEZIER")
        sp.bezier_points.add(len(points) - 1)
        for bp, p in zip(sp.bezier_points, points):
            bp.co = p
            bp.handle_left_type = bp.handle_right_type = "AUTO"
        sp.resolution_u = 8
    else:
        sp = cu.splines.new("POLY")
        sp.points.add(len(points) - 1)
        for pt, p in zip(sp.points, points):
            pt.co = (*p, 1)
    sp.use_cyclic_u = closed
    o = _link(bpy.data.objects.new(name, cu))
    dg = bpy.context.evaluated_depsgraph_get()
    me = bpy.data.meshes.new_from_object(o.evaluated_get(dg))
    bpy.data.objects.remove(o)
    m = _link(bpy.data.objects.new(name, me))
    me.materials.append(mat(material))
    for p in me.polygons: p.use_smooth = True
    return m

def sag(a, b, drop, n=8):
    """Points of a hanging cable from a to b with the given sag."""
    a, b = Vector(a), Vector(b)
    return [tuple(a.lerp(b, i / n) + Vector((0, 0, -drop * 4 * (i / n) * (1 - i / n)))) for i in range(n + 1)]

def bolts(positions, r=0.012, h=0.008, normal=(0, 0, 1), material="steel_bare", name="bolts"):
    """Hex bolt heads at positions, all facing 'normal'."""
    q = Vector((0, 0, 1)).rotation_difference(Vector(normal).normalized())
    bm = bmesh.new()
    for p in positions:
        r_ = bmesh.ops.create_cone(bm, cap_ends=True, segments=6, radius1=r, radius2=r * 0.92, depth=h)
        bmesh.ops.transform(bm, matrix=Matrix.Translation(Vector(p) + q @ Vector((0, 0, h / 2))) @ q.to_matrix().to_4x4(), verts=r_["verts"])
    return _new(name, bm, material)

def grid(nx, ny, sx, sy, origin=(0, 0, 0), u=(1, 0, 0), v=(0, 1, 0)):
    """Positions of an nx*ny grid spanning sx*sy centred on origin in the u/v plane."""
    o, u, v = Vector(origin), Vector(u), Vector(v)
    out = []
    for i in range(nx):
        for j in range(ny):
            fu = (i / (nx - 1) - 0.5) if nx > 1 else 0
            fv = (j / (ny - 1) - 0.5) if ny > 1 else 0
            out.append(tuple(o + u * fu * sx + v * fv * sy))
    return out

# ---------------------------------------------------------------- operations

def _mod(o, kind, **kw):
    m = o.modifiers.new(kind, kind)
    for k, v in kw.items():
        setattr(m, k, v)
    return m

def _apply_mods(o):
    dg = bpy.context.evaluated_depsgraph_get()
    me = bpy.data.meshes.new_from_object(o.evaluated_get(dg), preserve_all_data_layers=True, depsgraph=dg)
    old = o.data
    o.modifiers.clear()
    o.data = me
    bpy.data.meshes.remove(old)
    return o

def cut(target, cutter, keep_cutter=False):
    """Boolean difference (exact solver). The cut faces take the cutter's material."""
    for m in cutter.data.materials:
        if m.name not in [x.name for x in target.data.materials]:
            target.data.materials.append(m)
    _mod(target, "BOOLEAN", operation="DIFFERENCE", object=cutter, solver="EXACT")
    _apply_mods(target)
    if not keep_cutter:
        bpy.data.objects.remove(cutter)
    return target

def union(target, other):
    _mod(target, "BOOLEAN", operation="UNION", object=other, solver="EXACT")
    _apply_mods(target)
    bpy.data.objects.remove(other)
    return target

def groove(target, size, loc, rot=(0, 0, 0), material="steel_dark"):
    """Cut a panel line / recess: a thin box subtracted from target."""
    return cut(target, box(size, loc, rot, material=material))

def join(objs, name=None):
    """Join mesh objects (world-space) into the first."""
    objs = [o for o in objs if o is not None]
    base = objs[0]
    bm = bmesh.new()
    slots = []
    for o in objs:
        tmp = bmesh.new()
        tmp.from_mesh(o.data)
        tmp.transform(o.matrix_world)
        remap = []
        for m in o.data.materials:
            if m.name not in slots:
                slots.append(m.name)
            remap.append(slots.index(m.name))
        me = bpy.data.meshes.new("t")
        for f in tmp.faces:
            f.material_index = remap[f.material_index] if remap else 0
        tmp.to_mesh(me)
        tmp.free()
        bm.from_mesh(me)
        bpy.data.meshes.remove(me)
    out = bpy.data.meshes.new(name or base.name)
    bm.to_mesh(out)
    bm.free()
    for s in slots:
        out.materials.append(bpy.data.materials[s])
    for o in objs:
        me = o.data
        bpy.data.objects.remove(o)
        if me.users == 0:
            bpy.data.meshes.remove(me)
    return _link(bpy.data.objects.new(name or "joined", out))

def finish(o, bevel=0.004, segs=2, angle=35, smooth_angle=40):
    """Bevel hard edges, then weighted normals: the two things that stop a mesh looking like a box."""
    for p in o.data.polygons:
        p.use_smooth = True
    if bevel > 0:
        _mod(o, "BEVEL", width=bevel, segments=segs, limit_method="ANGLE", angle_limit=math.radians(angle), harden_normals=True, miter_outer="MITER_ARC")
        _apply_mods(o)
    # bevels on thin parts leave zero-area faces; remove them before normals are weighted
    bm = bmesh.new()
    bm.from_mesh(o.data)
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=2e-5)
    bmesh.ops.dissolve_degenerate(bm, edges=bm.edges, dist=2e-5)
    dead = [f for f in bm.faces if f.calc_area() < 1e-10]
    if dead:
        bmesh.ops.delete(bm, geom=dead, context="FACES")
    bm.to_mesh(o.data)
    bm.free()
    _mod(o, "WEIGHTED_NORMAL", keep_sharp=True, weight=50, mode="FACE_AREA")
    _apply_mods(o)
    return o

def mirror_x(o):
    """Duplicate mirrored across X=0 (for left/right parts). Returns the copy."""
    me = o.data.copy()
    c = _link(bpy.data.objects.new(o.name + "_m", me))
    c.matrix_world = o.matrix_world.copy()
    me.transform(Matrix.Scale(-1, 4, (1, 0, 0)))
    me.flip_normals()
    return c

def dup(o, loc=(0, 0, 0), rot=(0, 0, 0)):
    me = o.data.copy()
    c = _link(bpy.data.objects.new(o.name + "_d", me))
    me.transform(Matrix.LocRotScale(Vector(loc), Euler([math.radians(a) for a in rot]), Vector((1, 1, 1))))
    return c

def decal(rect, size, loc, rot=(0, 0, 0), material="decal_atlas", name="decal", offset=0.0015):
    """A mesh decal: a quad of (w, h) facing local +Z, UV-mapped to atlas rect (u0, v0, u1, v1)."""
    w, h = size
    bm = bmesh.new()
    uv = bm.loops.layers.uv.new("UVMap")
    vs = [bm.verts.new(p) for p in ((-w / 2, -h / 2, offset), (w / 2, -h / 2, offset), (w / 2, h / 2, offset), (-w / 2, h / 2, offset))]
    f = bm.faces.new(vs)
    u0, v0, u1, v1 = rect
    for l, c in zip(f.loops, ((u0, v0), (u1, v0), (u1, v1), (u0, v1))):
        l[uv].uv = c
    return apply(_xf(_new(name, bm, material), loc, rot))

# ---------------------------------------------------------------- baking

def bake(objs, ao_dist=0.6, samples=24, seed=7, ground=None):
    """Bake AO / edge wear / grime into vertex colour 'Col' for each object, occluded by all of objs.
    ground: optional Z height of a ground plane that also occludes (for static props)."""
    rnd = random.Random(seed)
    verts, polys = [], []
    for o in objs:
        base = len(verts)
        mw = o.matrix_world
        verts += [mw @ v.co for v in o.data.vertices]
        polys += [[base + i for i in p.vertices] for p in o.data.polygons]
    tree = BVHTree.FromPolygons(verts, polys, epsilon=1e-6)
    dirs = []
    while len(dirs) < samples:
        d = Vector((rnd.gauss(0, 1), rnd.gauss(0, 1), rnd.gauss(0, 1)))
        if d.length > 1e-3:
            dirs.append(d.normalized())
    for o in objs:
        me = o.data
        mw = o.matrix_world
        nm = mw.to_3x3().inverted().transposed()
        bm = bmesh.new()
        bm.from_mesh(me)
        bm.verts.ensure_lookup_table()
        ao = [1.0] * len(bm.verts)
        edge = [0.0] * len(bm.verts)
        for v in bm.verts:
            n = (nm @ v.normal).normalized()
            p = mw @ v.co + n * 0.003
            hit = 0.0
            tot = 0.0
            for d in dirs:
                c = d.dot(n)
                if c < 0:
                    d = -d
                    c = -c
                tot += c
                h = tree.ray_cast(p, d, ao_dist)
                if h[0] is not None:
                    hit += c * (1.0 - h[3] / ao_dist)
                elif ground is not None and d.z < -1e-3:
                    t = (ground - p.z) / d.z
                    if 0 < t < ao_dist:
                        hit += c * (1.0 - t / ao_dist)
            ao[v.index] = max(0.0, 1.0 - hit / max(tot, 1e-6)) ** 1.5
            # convexity: mean signed dihedral of incident edges
            s = 0.0
            k = 0
            for e in v.link_edges:
                if len(e.link_faces) == 2:
                    a = e.calc_face_angle_signed(0.0)
                    s += a
                    k += 1
            if k:
                edge[v.index] = min(1.0, max(0.0, (s / k) / 0.6))
        # one smoothing pass on edge mask so wear feathers across the bevel
        sm = edge[:]
        for v in bm.verts:
            nb = [e.other_vert(v).index for e in v.link_edges]
            if nb:
                sm[v.index] = 0.5 * edge[v.index] + 0.5 * sum(edge[i] for i in nb) / len(nb)
        col = bm.loops.layers.color.get("Col") or bm.loops.layers.color.new("Col")
        for f in bm.faces:
            for l in f.loops:
                i = l.vert.index
                wn = (nm @ l.vert.normal).normalized()
                grime = min(1.0, (1.0 - ao[i]) * 1.4 + max(0.0, -wn.z) * 0.35)
                l[col] = (ao[i], sm[i], grime, 1.0)
        bm.to_mesh(me)
        bm.free()
        ca = me.color_attributes.get("Col")
        if ca:
            me.color_attributes.active_color = ca
            me.color_attributes.render_color_index = list(me.color_attributes).index(ca)

# ---------------------------------------------------------------- parts & export

def part(name, objs, pivot=(0, 0, 0), parent=None, bevel=0.004, do_finish=True):
    """Join objs into one rigid part called name, with its origin at pivot (world space)."""
    o = join(objs if isinstance(objs, (list, tuple)) else [objs], name)
    o.name = name
    o.data.name = name
    if do_finish:
        finish(o, bevel=bevel)
    o.data.transform(Matrix.Translation(-Vector(pivot)))
    o.matrix_world = Matrix.Translation(Vector(pivot))
    if parent is not None:
        mw = o.matrix_world.copy()
        o.parent = parent
        o.matrix_world = mw
    return o

def marker(name, loc, parent=None, rot=(0, 0, 0)):
    """An empty: muzzle, light socket, effect anchor, foot target."""
    e = _link(bpy.data.objects.new(name, None))
    e.empty_display_size = 0.05
    e.matrix_world = Matrix.LocRotScale(Vector(loc), Euler([math.radians(a) for a in rot]), Vector((1, 1, 1)))
    if parent is not None:
        mw = e.matrix_world.copy()
        e.parent = parent
        e.matrix_world = mw
    return e

def stats():
    t = sum(len(o.data.loop_triangles) if o.data.loop_triangles else sum(len(p.vertices) - 2 for p in o.data.polygons) for o in bpy.data.objects if o.type == "MESH")
    return {"objects": len([o for o in bpy.data.objects if o.type == "MESH"]), "triangles": t}

def export(name, do_bake=True, ground=None, ao_dist=0.6):
    """Bake vertex colours and write assets/gen/<name>.glb."""
    os.makedirs(GEN, exist_ok=True)
    bpy.context.view_layer.update()
    meshes = [o for o in bpy.data.objects if o.type == "MESH"]
    if do_bake:
        bake([o for o in meshes if not any(m.name.startswith("decal") for m in o.data.materials)], ground=ground, ao_dist=ao_dist)
    # lint: a zero-length normal renders as an invalid pixel that bloom smears across the frame
    bad = []
    for o in meshes:
        o.data.calc_loop_triangles() if hasattr(o.data, "calc_loop_triangles") else None
        n0 = sum(1 for cn in o.data.corner_normals if cn.vector.length < 0.5)
        if n0:
            bad.append((o.name, n0))
    if bad:
        raise RuntimeError(f"LINT degenerate normals in {name}: {bad}")
    path = os.path.join(GEN, name + ".glb")
    bpy.ops.export_scene.gltf(filepath=path, export_format="GLB", export_apply=True, export_yup=True,
                              export_vertex_color="ACTIVE", export_all_vertex_colors=False, export_active_vertex_color_when_no_material=True,
                              export_materials="EXPORT", export_normals=True, export_tangents=False, export_cameras=False, export_lights=False,
                              export_animations=False, export_skins=False)
    s = stats()
    print(f"EXPORT {path} parts={s['objects']} tris={s['triangles']} bytes={os.path.getsize(path)}")
    return path
