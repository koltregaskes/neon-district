class_name SimArena
extends RefCounted
## Static geometry of one arena: bounds, axis-aligned boxes, spawn points, and the queries the simulation needs.

const SIGHT_HEIGHT := 1.6

var id: String
var scene: String = ""
var min_x: float
var max_x: float
var min_z: float
var max_z: float
var n_boxes: int = 0
var box_names: Array[String] = []
var bx: PackedFloat32Array = PackedFloat32Array()   # centre x
var bz: PackedFloat32Array = PackedFloat32Array()
var bhx: PackedFloat32Array = PackedFloat32Array()  # half sizes
var bhz: PackedFloat32Array = PackedFloat32Array()
var bh: PackedFloat32Array = PackedFloat32Array()   # height
var player_start: Vector3
var spawns: Dictionary = {}    # name -> Vector3
var spawn_names: Array[String] = []

func load_file(path: String) -> bool:
	var d := SimData.read_json(path)
	if d.is_empty():
		return false
	id = d["id"]
	scene = String(d.get("scene", ""))
	var b: Array = d["bounds"]
	min_x = float(b[0]); max_x = float(b[1]); min_z = float(b[2]); max_z = float(b[3])
	for o: Dictionary in d["boxes"]:
		box_names.append(String(o["name"]))
		bx.append(float(o["c"][0])); bz.append(float(o["c"][1]))
		bhx.append(float(o["h2"][0])); bhz.append(float(o["h2"][1]))
		bh.append(float(o["h"]))
	n_boxes = bx.size()
	player_start = Vector3(float(d["player_start"][0]), 0, float(d["player_start"][1]))
	var sp: Dictionary = d["spawns"]
	var names: Array = sp.keys()
	names.sort()
	for k: String in names:
		spawns[k] = Vector3(float(sp[k][0]), 0, float(sp[k][1]))
		spawn_names.append(k)
	return true

## Push a circle out of the bounds and every box. Returns the corrected position.
func resolve_circle(p: Vector3, r: float) -> Vector3:
	var x := clampf(p.x, min_x + r, max_x - r)
	var z := clampf(p.z, min_z + r, max_z - r)
	for i in n_boxes:
		var dx := x - bx[i]
		var dz := z - bz[i]
		var ex := bhx[i] + r
		var ez := bhz[i] + r
		if dx > -ex and dx < ex and dz > -ez and dz < ez:
			# nearest point on the box to the circle centre
			var cx := clampf(dx, -bhx[i], bhx[i])
			var cz := clampf(dz, -bhz[i], bhz[i])
			var ox := dx - cx
			var oz := dz - cz
			var d2 := ox * ox + oz * oz
			if d2 > 0.000001:
				if d2 < r * r:
					var dd := sqrt(d2)
					x = bx[i] + cx + ox / dd * r
					z = bz[i] + cz + oz / dd * r
			else:
				# centre is inside the box: leave by the nearest face
				var px := bhx[i] - absf(dx)
				var pz := bhz[i] - absf(dz)
				if px < pz:
					x = bx[i] + (ex if dx >= 0.0 else -ex)
				else:
					z = bz[i] + (ez if dz >= 0.0 else -ez)
	return Vector3(x, 0.0, z)

## First hit of the segment a + d * t, t in [0, 1], against boxes (as 3D slabs from the ground to their height)
## and the ground. Returns t, or 2.0 for no hit.
func segment_hit(a: Vector3, d: Vector3) -> float:
	var best := 2.0
	if d.y < 0.0 and a.y + d.y <= 0.0:
		best = a.y / -d.y
	for i in n_boxes:
		var t0 := 0.0
		var t1 := minf(best, 1.0)
		# x slab
		var lo := bx[i] - bhx[i]
		var hi := bx[i] + bhx[i]
		if absf(d.x) < 0.0000001:
			if a.x < lo or a.x > hi:
				continue
		else:
			var inv := 1.0 / d.x
			var ta := (lo - a.x) * inv
			var tb := (hi - a.x) * inv
			if ta > tb:
				var sw := ta; ta = tb; tb = sw
			t0 = maxf(t0, ta); t1 = minf(t1, tb)
			if t0 > t1:
				continue
		lo = bz[i] - bhz[i]
		hi = bz[i] + bhz[i]
		if absf(d.z) < 0.0000001:
			if a.z < lo or a.z > hi:
				continue
		else:
			var inv2 := 1.0 / d.z
			var tc := (lo - a.z) * inv2
			var td := (hi - a.z) * inv2
			if tc > td:
				var sw2 := tc; tc = td; td = sw2
			t0 = maxf(t0, tc); t1 = minf(t1, td)
			if t0 > t1:
				continue
		# y slab: 0 .. height
		if absf(d.y) < 0.0000001:
			if a.y > bh[i]:
				continue
		else:
			var inv3 := 1.0 / d.y
			var te := (0.0 - a.y) * inv3
			var tf := (bh[i] - a.y) * inv3
			if te > tf:
				var sw3 := te; te = tf; tf = sw3
			t0 = maxf(t0, te); t1 = minf(t1, tf)
			if t0 > t1:
				continue
		if t0 < best:
			best = t0
	return best

## True if nothing tall stands between two ground points.
func line_clear(a: Vector3, b: Vector3) -> bool:
	var p := Vector3(a.x, SIGHT_HEIGHT - 0.05, a.z)
	var d := Vector3(b.x - a.x, 0.0, b.z - a.z)
	return segment_hit(p, d) > 1.0

func inside(p: Vector3, margin: float) -> bool:
	return p.x >= min_x + margin and p.x <= max_x - margin and p.z >= min_z + margin and p.z <= max_z - margin
