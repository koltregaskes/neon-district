class_name PlayFx
extends Node3D
## First-pass effects, all pooled: tracers, muzzle flash and light, impact flashes, sparks that bounce,
## shell casings, telegraph zones, cell fuses and explosions. Purely cosmetic: nothing here feeds the simulation.

const N_SPARK := 600
const N_CASING := 80
const N_FLASH := 28
const N_LIGHT := 6
const N_RING := 10

var sim: PlaySim
var arena: SimArena
var rng := SimRng.new()

var tracer_mm: MultiMesh
var spark_mm: MultiMesh
var casing_mm: MultiMesh
var sp_pos: PackedVector3Array = PackedVector3Array()
var sp_vel: PackedVector3Array = PackedVector3Array()
var sp_life: PackedFloat32Array = PackedFloat32Array()
var sp_max: PackedFloat32Array = PackedFloat32Array()
var sp_col: PackedColorArray = PackedColorArray()
var sp_next: int = 0
var cs_pos: PackedVector3Array = PackedVector3Array()
var cs_vel: PackedVector3Array = PackedVector3Array()
var cs_rot: PackedFloat32Array = PackedFloat32Array()
var cs_spin: PackedFloat32Array = PackedFloat32Array()
var cs_life: PackedFloat32Array = PackedFloat32Array()
var cs_next: int = 0
var flashes: Array[MeshInstance3D] = []
var fl_life: PackedFloat32Array = PackedFloat32Array()
var fl_max: PackedFloat32Array = PackedFloat32Array()
var fl_size: PackedFloat32Array = PackedFloat32Array()
var fl_grow: PackedFloat32Array = PackedFloat32Array()
var fl_next: int = 0
var lights: Array[OmniLight3D] = []
var li_life: PackedFloat32Array = PackedFloat32Array()
var li_max: PackedFloat32Array = PackedFloat32Array()
var li_energy: PackedFloat32Array = PackedFloat32Array()
var li_next: int = 0
var rings: Array[MeshInstance3D] = []
var rg_life: PackedFloat32Array = PackedFloat32Array()
var rg_max: PackedFloat32Array = PackedFloat32Array()
var rg_size: PackedFloat32Array = PackedFloat32Array()
var rg_next: int = 0
var tele: Array[MeshInstance3D] = []
var tele_mat: Array[ShaderMaterial] = []
var tele_key: Array[String] = []
var tele_flash: PackedFloat32Array = PackedFloat32Array()
var fuse_ring: Array[MeshInstance3D] = []
var mesh_cache: Dictionary = {}
var tele_shader: Shader
var weapon_col: Array[Color] = [Color(1.0, 0.72, 0.3), Color(1.0, 0.95, 0.8), Color(0.35, 0.75, 1.0)]
var flash_ticks: int = 5

func setup(s: PlaySim) -> void:
	sim = s
	arena = s.arena
	rng.seed_with(77)
	flash_ticks = s.data.ti("feel.telegraph.flash_ticks")
	tele_shader = load("res://play/view/telegraph.gdshader")
	tracer_mm = _mm(PlaySim.MAX_PROJ, Vector3(1, 1, 1), 2.5)
	spark_mm = _mm(N_SPARK, Vector3(0.035, 0.035, 1.0), 5.0)
	casing_mm = _mm(N_CASING, Vector3(0.05, 0.05, 0.13), 0.0, Color(0.85, 0.62, 0.2))
	sp_pos.resize(N_SPARK); sp_vel.resize(N_SPARK); sp_life.resize(N_SPARK); sp_max.resize(N_SPARK); sp_col.resize(N_SPARK)
	cs_pos.resize(N_CASING); cs_vel.resize(N_CASING); cs_rot.resize(N_CASING); cs_spin.resize(N_CASING); cs_life.resize(N_CASING)
	var sm := SphereMesh.new(); sm.radius = 0.5; sm.height = 1.0; sm.radial_segments = 12; sm.rings = 6
	for i in N_FLASH:
		var mi := MeshInstance3D.new()
		mi.mesh = sm
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		m.albedo_color = Color(1, 1, 1)
		mi.material_override = m
		mi.visible = false
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)
		flashes.append(mi)
	fl_life.resize(N_FLASH); fl_max.resize(N_FLASH); fl_size.resize(N_FLASH); fl_grow.resize(N_FLASH)
	for i in N_LIGHT:
		var l := OmniLight3D.new()
		l.visible = false
		l.omni_range = 9.0
		l.shadow_enabled = false
		add_child(l)
		lights.append(l)
	li_life.resize(N_LIGHT); li_max.resize(N_LIGHT); li_energy.resize(N_LIGHT)
	var tm := TorusMesh.new(); tm.inner_radius = 0.92; tm.outer_radius = 1.0; tm.rings = 48; tm.ring_segments = 4
	for i in N_RING:
		var r := MeshInstance3D.new()
		r.mesh = tm
		var m2 := StandardMaterial3D.new()
		m2.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m2.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m2.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		r.material_override = m2
		r.visible = false
		r.scale = Vector3(1, 0.2, 1)
		r.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(r)
		rings.append(r)
	rg_life.resize(N_RING); rg_max.resize(N_RING); rg_size.resize(N_RING)
	tele.resize(PlaySim.MAX_MACHINES); tele_mat.resize(PlaySim.MAX_MACHINES); tele_key.resize(PlaySim.MAX_MACHINES)
	fuse_ring.resize(PlaySim.MAX_MACHINES); tele_flash.resize(PlaySim.MAX_MACHINES)

func _mm(count: int, size: Vector3, glow: float, albedo: Color = Color(1, 1, 1)) -> MultiMesh:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	var bm := BoxMesh.new()
	bm.size = size
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.albedo_color = albedo
	if glow > 0.0:
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.albedo_color = Color(glow, glow, glow)
	else:
		m.metallic = 0.8
		m.roughness = 0.35
	bm.material = m
	mm.mesh = bm
	mm.instance_count = count
	mm.visible_instance_count = 0
	var mi := MultiMeshInstance3D.new()
	mi.multimesh = mm
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.custom_aabb = AABB(Vector3(-200, -5, -200), Vector3(400, 60, 400))
	add_child(mi)
	return mm

# ------------------------------------------------------------ spawners

func sparks(pos: Vector3, dir: Vector3, count: int, speed: float, col: Color, spread: float = 0.9) -> void:
	for k in count:
		var i := sp_next
		sp_next = (sp_next + 1) % N_SPARK
		var v := dir + Vector3(rng.sf(), rng.sf() * 0.8 + 0.35, rng.sf()) * spread
		sp_pos[i] = pos
		sp_vel[i] = v.normalized() * speed * (0.4 + rng.f() * 0.9)
		var life := 0.25 + rng.f() * 0.45
		sp_life[i] = life
		sp_max[i] = life
		sp_col[i] = col

func casing(pos: Vector3, right: Vector3) -> void:
	var i := cs_next
	cs_next = (cs_next + 1) % N_CASING
	cs_pos[i] = pos
	cs_vel[i] = right * (2.2 + rng.f() * 1.2) + Vector3(rng.sf() * 0.5, 3.2 + rng.f(), rng.sf() * 0.5)
	cs_rot[i] = rng.f() * TAU
	cs_spin[i] = 14.0 + rng.f() * 20.0
	cs_life[i] = 6.0

func flash(pos: Vector3, size: float, life: float, col: Color, grow: float = 0.0) -> void:
	var i := fl_next
	fl_next = (fl_next + 1) % N_FLASH
	var f := flashes[i]
	f.position = pos
	f.scale = Vector3.ONE * size
	(f.material_override as StandardMaterial3D).albedo_color = col
	f.visible = true
	fl_life[i] = life; fl_max[i] = life; fl_size[i] = size; fl_grow[i] = grow

func light(pos: Vector3, col: Color, energy: float, life: float, reach: float = 9.0) -> void:
	var i := li_next
	li_next = (li_next + 1) % N_LIGHT
	var l := lights[i]
	l.position = pos
	l.light_color = col
	l.light_energy = energy
	l.omni_range = reach
	l.visible = true
	li_life[i] = life; li_max[i] = life; li_energy[i] = energy

func ring(pos: Vector3, size: float, life: float, col: Color) -> void:
	var i := rg_next
	rg_next = (rg_next + 1) % N_RING
	var r := rings[i]
	r.position = Vector3(pos.x, 0.06, pos.z)
	(r.material_override as StandardMaterial3D).albedo_color = col
	r.visible = true
	rg_life[i] = life; rg_max[i] = life; rg_size[i] = size

# ------------------------------------------------------------ simulation events

func on_event(type: int, actor: int, part: int, pos: Vector3, dir: Vector3, f: float, i: int) -> void:
	match type:
		PD.EV_FIRE:
			var col := weapon_col[(i >> 1) % 3]
			flash(pos + dir * 0.25, 0.16 + f * 0.1, 0.034, col)
			light(pos + dir * 0.3 + Vector3(0, 0.3, 0), col, 2.0 + f * 2.0, 0.05, 3.5 + f)
			sparks(pos + dir * 0.2, dir, 2 + int(f * 2.0), 9.0, col, 0.35)
			if (i >> 1) != 2:
				casing(pos - dir * 0.35, Vector3(dir.z, 0, -dir.x))
		PD.EV_HIT:
			if i == 1:
				# glance: a small cold tick and a few dull sparks skidding off, so it reads as "wrong tool or wrong part"
				flash(pos, 0.22, 0.05, Color(0.75, 0.8, 0.9))
				sparks(pos, -dir, 3, 7.0, Color(0.7, 0.75, 0.85), 1.4)
			else:
				flash(pos, 0.22 + minf(f, 60.0) * 0.005, 0.034, Color(1.0, 0.85, 0.5))
				sparks(pos, -dir * 0.6, 5 + int(minf(f, 60.0) * 0.15), 8.0, Color(1.0, 0.7, 0.25))
		PD.EV_BREAK:
			# white for two frames and no bigger than the part; the light stays local to the hit
			flash(pos, 0.42, 0.034, Color(1.0, 0.95, 0.85))
			light(pos, Color(1.0, 0.8, 0.5), 5.0, 0.08, 4.0)
			sparks(pos, Vector3.UP * 0.6 + dir * 0.6, 28, 11.0, Color(1.0, 0.75, 0.3), 1.2)
			ring(pos, 2.6, 0.22, Color(1.0, 0.8, 0.5))
		PD.EV_DIE:
			if actor >= 0:
				flash(pos + Vector3(0, 1.1, 0), 0.8, 0.034, Color(1.0, 0.9, 0.75))
				light(pos + Vector3(0, 1.5, 0), Color(1.0, 0.7, 0.4), 6.0, 0.12, 6.0)
				sparks(pos + Vector3(0, 1.0, 0), Vector3.UP, 46, 12.0, Color(1.0, 0.65, 0.2), 1.6)
				ring(pos, 4.0, 0.3, Color(1.0, 0.7, 0.4))
		PD.EV_WORLD_HIT:
			flash(pos, 0.25, 0.05, Color(0.9, 0.85, 0.75))
			sparks(pos, -dir * 0.5, 4, 6.0, Color(0.9, 0.8, 0.6), 1.2)
		PD.EV_STRIKE:
			if actor >= 0:
				tele_flash[actor] = 1.0
		PD.EV_HURT:
			flash(pos, 0.9, 0.07, Color(1.0, 0.2, 0.15))
			sparks(pos, dir, 14, 8.0, Color(1.0, 0.3, 0.2), 1.4)
		PD.EV_EXPLODE:
			# two bright frames at the heart, then light, rings and sparks carry it: no growing ball
			flash(pos, f * 0.42, 0.05, Color(1, 1, 1))
			flash(pos, f * 0.25, 0.12, Color(1.0, 0.8, 0.45))
			light(pos + Vector3(0, 1.0, 0), Color(1.0, 0.7, 0.35), 10.0, 0.2, f * 1.8)
			sparks(pos, Vector3.UP, 140, 17.0, Color(1.0, 0.6, 0.15), 2.0)
			ring(pos, f * 2.0, 0.35, Color(1.0, 0.6, 0.25))
			ring(pos, f * 1.2, 0.5, Color(1.0, 0.85, 0.6))
		PD.EV_OVERHEAT:
			flash(pos, 0.5, 0.1, Color(1.0, 0.35, 0.1))
			sparks(pos, Vector3.UP, 16, 4.0, Color(1.0, 0.4, 0.1), 1.0)
		PD.EV_VENT:
			sparks(pos, Vector3.UP, 10, 3.0, Color(0.8, 0.9, 1.0), 0.8)
		PD.EV_COOL:
			ring(pos, 1.2, 0.25, Color(0.4, 0.85, 1.0))
		PD.EV_DODGE:
			sparks(pos + Vector3(0, 0.1, 0), -dir, 6, 3.0, Color(0.7, 0.75, 0.8), 0.6)
		PD.EV_GRAZE:
			ring(pos, 1.6, 0.25, Color(0.5, 0.9, 1.0))
		PD.EV_STAGGER:
			sparks(pos + Vector3(0, 1.4, 0), Vector3.UP, 8, 5.0, Color(0.6, 0.8, 1.0), 1.2)

# ------------------------------------------------------------ per frame

## delta is world time (near zero during a freeze); real is wall time. Flashes, lights and rings run on wall
## time so an impact frame is bright for a couple of frames and then gone, while the world it hit stays held.
func update(delta: float, alpha: float, real: float = -1.0) -> void:
	_tracers(alpha)
	# sparks keep drifting at a third speed through a freeze, so a held frame never reads as a solid white blob
	_particles(maxf(delta, real * 0.35) if real >= 0.0 else delta)
	_timed(real if real >= 0.0 else delta)
	_telegraphs(delta, alpha)

func _tracers(alpha: float) -> void:
	var n := 0
	for s in sim.pr_high:
		if sim.pr_on[s] == 0:
			continue
		var d := sim.pr_dir[s]
		var step := sim.pr_speed[s] * PD.DT
		var head := sim.pr_pos[s] - d * (step * (1.0 - alpha))
		var w := sim.pr_weapon[s]
		var wd := sim.data.weapons[w >> 1]
		var mode := wd.alt if (w & 1) != 0 else wd.primary
		var age := float(sim.tick - sim.pr_born[s]) + alpha
		var length := minf(step * 1.6, age * step)
		var wide := maxf(0.05, mode.radius * 2.0) if mode.radius > 0.3 else 0.06 + mode.radius
		var thick := 0.05 if mode.radius > 0.3 else wide
		if mode.radius > 0.3:
			length = minf(length, 0.5)
		length = maxf(length, 0.2)
		var z := d
		var x := Vector3(d.z, 0, -d.x)
		if x.length_squared() < 0.0001:
			x = Vector3(1, 0, 0)
		x = x.normalized()
		var y := z.cross(x)
		var b := Basis(x * wide, y * thick, z * length)
		tracer_mm.set_instance_transform(n, Transform3D(b, head - d * (length * 0.5)))
		tracer_mm.set_instance_color(n, weapon_col[(w >> 1) % 3])
		n += 1
	tracer_mm.visible_instance_count = n

func _particles(delta: float) -> void:
	var n := 0
	for i in N_SPARK:
		var life := sp_life[i]
		if life <= 0.0:
			continue
		life -= delta
		sp_life[i] = life
		var v := sp_vel[i]
		v.y -= 22.0 * delta
		var p := sp_pos[i] + v * delta
		# collide: the ground, the arena edge and the boxes
		if p.y < 0.03:
			p.y = 0.03
			v = Vector3(v.x * 0.6, -v.y * 0.45, v.z * 0.6)
		for b in arena.n_boxes:
			var dx := p.x - arena.bx[b]
			var dz := p.z - arena.bz[b]
			if absf(dx) < arena.bhx[b] and absf(dz) < arena.bhz[b] and p.y < arena.bh[b]:
				if arena.bhx[b] - absf(dx) < arena.bhz[b] - absf(dz):
					p.x = arena.bx[b] + signf(dx) * arena.bhx[b]
					v.x = -v.x * 0.5
				else:
					p.z = arena.bz[b] + signf(dz) * arena.bhz[b]
					v.z = -v.z * 0.5
		sp_pos[i] = p
		sp_vel[i] = v
		var sp := v.length()
		var z := v / sp if sp > 0.01 else Vector3.UP
		var x := z.cross(Vector3.UP)
		if x.length_squared() < 0.0001:
			x = Vector3.RIGHT
		x = x.normalized()
		var k := life / sp_max[i]
		var len := clampf(sp * 0.03, 0.06, 0.5)
		spark_mm.set_instance_transform(n, Transform3D(Basis(x, z.cross(x), z * len), p))
		var c := sp_col[i]
		spark_mm.set_instance_color(n, Color(c.r * k, c.g * k * k, c.b * k * k))
		n += 1
	spark_mm.visible_instance_count = n
	n = 0
	for i in N_CASING:
		var life2 := cs_life[i]
		if life2 <= 0.0:
			continue
		cs_life[i] = life2 - delta
		var v2 := cs_vel[i]
		var p2 := cs_pos[i]
		if v2.length_squared() > 0.0001 or p2.y > 0.03:
			v2.y -= 20.0 * delta
			p2 += v2 * delta
			cs_rot[i] += cs_spin[i] * delta
			if p2.y < 0.025:
				p2.y = 0.025
				v2 = Vector3(v2.x * 0.5, -v2.y * 0.35, v2.z * 0.5)
				cs_spin[i] *= 0.5
				if absf(v2.y) < 0.6:
					v2 = Vector3.ZERO
			cs_vel[i] = v2
			cs_pos[i] = p2
		var s := minf(1.0, life2 * 2.0)
		casing_mm.set_instance_transform(n, Transform3D(Basis(Vector3.UP, cs_rot[i]).rotated(Vector3.RIGHT, cs_rot[i] * 0.7).scaled(Vector3(s, s, s)), p2))
		casing_mm.set_instance_color(n, Color(1, 1, 1))
		n += 1
	casing_mm.visible_instance_count = n

func _timed(delta: float) -> void:
	for i in N_FLASH:
		if fl_life[i] <= 0.0:
			continue
		fl_life[i] -= delta
		var f := flashes[i]
		if fl_life[i] <= 0.0:
			f.visible = false
			continue
		var k := fl_life[i] / fl_max[i]
		var size := fl_size[i] + fl_grow[i] * (1.0 - k)
		f.scale = Vector3.ONE * size
		var m := f.material_override as StandardMaterial3D
		m.albedo_color.a = k
	for i in N_LIGHT:
		if li_life[i] <= 0.0:
			continue
		li_life[i] -= delta
		var l := lights[i]
		if li_life[i] <= 0.0:
			l.visible = false
			continue
		l.light_energy = li_energy[i] * (li_life[i] / li_max[i])
	for i in N_RING:
		if rg_life[i] <= 0.0:
			continue
		rg_life[i] -= delta
		var r := rings[i]
		if rg_life[i] <= 0.0:
			r.visible = false
			continue
		var k2 := 1.0 - rg_life[i] / rg_max[i]
		var sz := rg_size[i] * (0.25 + 0.75 * sqrt(k2))
		r.scale = Vector3(sz, 0.3, sz)
		(r.material_override as StandardMaterial3D).albedo_color.a = 1.0 - k2

func _zone_mesh(ad: SimData.ActionDef) -> ArrayMesh:
	var key := "%d_%.2f_%.2f_%.2f" % [ad.shape, ad.reach, ad.arc_deg, ad.width]
	if mesh_cache.has(key):
		return mesh_cache[key]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	if ad.shape == PD.AS_LINE:
		var hw := ad.width * 0.5
		var xs: Array[float] = [-hw, 0.0, hw]
		for c in 2:
			var a := Vector3(xs[c], 0, 0); var b := Vector3(xs[c + 1], 0, 0)
			var a2 := a + Vector3(0, 0, ad.reach); var b2 := b + Vector3(0, 0, ad.reach)
			var ua := 1.0 if c == 0 else 0.0
			var ub := 0.0 if c == 0 else 1.0
			st.set_uv(Vector2(0, ua)); st.add_vertex(a)
			st.set_uv(Vector2(1, ua)); st.add_vertex(a2)
			st.set_uv(Vector2(1, ub)); st.add_vertex(b2)
			st.set_uv(Vector2(0, ua)); st.add_vertex(a)
			st.set_uv(Vector2(1, ub)); st.add_vertex(b2)
			st.set_uv(Vector2(0, ub)); st.add_vertex(b)
	else:
		var half := deg_to_rad(ad.arc_deg * 0.5) if ad.shape == PD.AS_ARC else PI
		var segs := 28
		for s in segs:
			var t0 := -half + 2.0 * half * float(s) / float(segs)
			var t1 := -half + 2.0 * half * float(s + 1) / float(segs)
			var e0 := absf(t0) / half if ad.shape == PD.AS_ARC else 0.0
			var e1 := absf(t1) / half if ad.shape == PD.AS_ARC else 0.0
			var d0 := Vector3(sin(t0), 0, cos(t0)); var d1 := Vector3(sin(t1), 0, cos(t1))
			var r0 := 0.02 * ad.reach
			st.set_uv(Vector2(0.02, e0)); st.add_vertex(d0 * r0)
			st.set_uv(Vector2(1, e0)); st.add_vertex(d0 * ad.reach)
			st.set_uv(Vector2(1, e1)); st.add_vertex(d1 * ad.reach)
			st.set_uv(Vector2(0.02, e0)); st.add_vertex(d0 * r0)
			st.set_uv(Vector2(1, e1)); st.add_vertex(d1 * ad.reach)
			st.set_uv(Vector2(0.02, e1)); st.add_vertex(d1 * r0)
	var mesh := st.commit()
	mesh_cache[key] = mesh
	return mesh

func _telegraphs(delta: float, alpha: float) -> void:
	for i in PlaySim.MAX_MACHINES:
		var a := sim.machines[i]
		var node := tele[i]
		var show := a.alive and (a.state == PD.ST_WINDUP or a.state == PD.ST_ACTIVE or (a.state == PD.ST_RECOVER and tele_flash[i] > 0.0))
		if show and a.action >= 0:
			var ad: SimData.ActionDef = a.def.actions[a.action]
			if node == null:
				node = MeshInstance3D.new()
				node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				var m := ShaderMaterial.new()
				m.shader = tele_shader
				node.material_override = m
				add_child(node)
				tele[i] = node
				tele_mat[i] = m
				tele_key[i] = ""
			var key := String(a.kind) + String(ad.name)
			if tele_key[i] != key:
				node.mesh = _zone_mesh(ad)
				tele_key[i] = key
			node.visible = true
			var m2 := tele_mat[i]
			if a.state == PD.ST_WINDUP:
				node.position = Vector3(a.pos.x, 0.05, a.pos.z)
				node.rotation.y = a.yaw
				var prog := clampf((float(a.state_t) + alpha) / float(a.state_len), 0.0, 1.0)
				var lock := sim.c_lock + (sim.c_blind_lock if sim.is_blind(a) else 0)
				m2.set_shader_parameter("progress", prog)
				m2.set_shader_parameter("hot", 1.0 if a.state_t >= a.state_len - lock else 0.0)
				m2.set_shader_parameter("flash", 0.0)
				m2.set_shader_parameter("alpha", 1.0)
			else:
				node.position = Vector3(a.act_origin.x, 0.05, a.act_origin.z)
				node.rotation.y = a.act_yaw
				tele_flash[i] = maxf(0.0, tele_flash[i] - delta * 60.0 / float(flash_ticks))
				m2.set_shader_parameter("progress", 1.0)
				m2.set_shader_parameter("hot", 1.0)
				m2.set_shader_parameter("flash", tele_flash[i])
				m2.set_shader_parameter("alpha", 1.0 if a.state == PD.ST_ACTIVE else tele_flash[i])
		elif node != null and node.visible:
			node.visible = false
		# cooking cell: a red circle of exactly the blast radius, pulsing faster as the fuse runs down
		var fr := fuse_ring[i]
		if a.alive and a.fuse >= 0:
			if fr == null:
				fr = MeshInstance3D.new()
				var tm := TorusMesh.new(); tm.inner_radius = 0.96; tm.outer_radius = 1.0; tm.rings = 64; tm.ring_segments = 4
				fr.mesh = tm
				var m3 := StandardMaterial3D.new()
				m3.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
				m3.albedo_color = Color(3.0, 0.3, 0.1)
				fr.material_override = m3
				fr.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				add_child(fr)
				fuse_ring[i] = fr
			fr.visible = true
			var k := 1.0 - float(a.fuse) / float(sim.c_fuse)
			var pulse := 0.5 + 0.5 * sin(k * k * 40.0)
			fr.position = Vector3(a.pos.x, 0.07, a.pos.z)
			fr.scale = Vector3(sim.c_cell_r, 0.4 + pulse, sim.c_cell_r)
			(fr.material_override as StandardMaterial3D).albedo_color = Color(2.0 + pulse * 3.0, 0.25 + pulse * 0.5, 0.1)
			if (a.fuse & 3) == 0:
				sparks(a.pos + Vector3(0, 1.3, 0), Vector3.UP, 2, 6.0, Color(1.0, 0.5, 0.15), 1.6)
		elif fr != null and fr.visible:
			fr.visible = false
