extends Node3D
## The machine yard: one scene that drives any machine body through scripted state sequences.
##
##   Numeric checks, headless:   YARD_MODE=metrics YARD_MACHINE=lasher godot --headless --fixed-fps 60 res://machines/yard/yard.tscn
##   Clips and stills go through the look lane's capture harness (game/capture.gd):
##       ... res://machines/yard/yard.tscn -- --clip=<sequence>@<camera> --frames=N      (with --write-movie)
##       ... res://machines/yard/yard.tscn -- --stills [--shot=NAME]
##
## Every threshold below is the measured floor for this lane. They are read-only once written:
## add checks freely, never loosen one to pass.

const DT := 1.0 / 60.0
const FLOOR := {
	"slide_frame_mm": 1.0,        # a stance foot may not move more than this between two frames
	"slide_stance_mm": 3.0,       # nor more than this over one whole stance
	"ground_mm": 3.0,             # a stance sole stays within this of the ground; no sole ever goes lower
	"foot_flat_deg": 0.5,         # a stance foot stays this flat
	"ram_axis_deg": 0.3,          # barrel and rod stay on one line through both pins
	"aim_deg": 3.0,               # head points at the aim point within this when aim_weight is 1 and it is in reach
	"pop_ang_acc": 900.0,         # rad/s^2: no joint may exceed this between frames (see docs/FLOOR.md for the baseline)
	"pop_lin_acc": 140.0,         # m/s^2 for any part pivot in the machine's own frame
	"settle_mm": 5.0, "settle_deg": 0.5,
	"cost_us": 135.0,             # microseconds per present() on this container: 30 machines inside a quarter of a 60 fps frame
	"wreck_sink_mm": 30.0, "wreck_rest_speed": 0.08,
}

const AIM_SETTLE_S := 0.75        # the aim must have been steadily trackable this long before the head is judged
const AIM_JUMP_DEG := 4.0         # an aim direction that moves more than this in one tick is a jump, not tracking

var machine := "lasher"
var body_json := {}
var scene_path := ""
var body: MachineBody
var seq: YardSeq
var seq_name := ""
var cam: Camera3D
var cam_target := Vector3.ZERO
var out_dir := ""
var _clip_frame := -1
var _lights: Array = []

func _ready() -> void:
	machine = _env("YARD_MACHINE", "lasher")
	scene_path = "res://machines/%s/%s.tscn" % [machine, machine]
	body_json = JSON.parse_string(FileAccess.get_file_as_string("res://machines/%s/%s.body.json" % [machine, machine]))
	out_dir = _env("YARD_OUT", ProjectSettings.globalize_path("res://out/yard"))
	DirAccess.make_dir_recursive_absolute(out_dir)
	_ground()
	var mode := _env("YARD_MODE", "")
	if mode == "metrics":
		_run_metrics.call_deferred()
		return
	_stage()

func _env(k: String, d: String) -> String:
	return OS.get_environment(k) if OS.has_environment(k) else d

func _spawn(with_seed := 7) -> MachineBody:
	var b: MachineBody = (load(scene_path) as PackedScene).instantiate()
	add_child(b)
	return b

func _ground() -> void:
	var sb := StaticBody3D.new()
	sb.collision_layer = 1
	var cs := CollisionShape3D.new()
	var bx := BoxShape3D.new(); bx.size = Vector3(400, 2, 400)
	cs.shape = bx; cs.position = Vector3(0, -1, 0)
	sb.add_child(cs)
	add_child(sb)

# =============================================================================== staging for captures

func _stage() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.012, 0.016, 0.026)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.16, 0.22, 0.34)
	env.ambient_light_energy = 0.7
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	env.tonemap_exposure = 1.45
	env.tonemap_white = 6.0
	env.ssao_enabled = true; env.ssao_radius = 1.2; env.ssao_intensity = 2.2; env.ssao_power = 1.6
	env.ssr_enabled = true; env.ssr_max_steps = 64; env.ssr_fade_in = 0.1; env.ssr_fade_out = 2.0; env.ssr_depth_tolerance = 0.3
	env.glow_enabled = true; env.glow_intensity = 0.85; env.glow_bloom = 0.06; env.glow_hdr_threshold = 1.0; env.glow_hdr_scale = 1.6
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_SCREEN
	env.set_glow_level(1, 0.3); env.set_glow_level(2, 0.6); env.set_glow_level(3, 0.9); env.set_glow_level(4, 0.8); env.set_glow_level(5, 0.6); env.set_glow_level(6, 0.4)
	env.fog_enabled = true; env.fog_light_color = Color(0.05, 0.075, 0.11); env.fog_density = 0.0035
	env.adjustment_enabled = true; env.adjustment_contrast = 1.08; env.adjustment_saturation = 1.08
	if _env("YARD_FOG", "0") == "1":
		env.volumetric_fog_enabled = true
		env.volumetric_fog_density = 0.010
		env.volumetric_fog_albedo = Color(0.82, 0.88, 1.0)
		env.volumetric_fog_anisotropy = 0.55
		env.volumetric_fog_length = 120.0
	var we := WorldEnvironment.new()
	we.environment = env
	var comp := Compositor.new()
	comp.compositor_effects = [SanitizeEffect.new()]
	we.compositor = comp
	add_child(we)
	# wet yard surface
	var pm := PlaneMesh.new(); pm.size = Vector2(240, 240)
	var mi := MeshInstance3D.new(); mi.mesh = pm
	var gm: ShaderMaterial = get_node("/root/Mat").get_mat("asphalt_worn").duplicate()
	gm.set_shader_parameter("world_space", true)
	gm.set_shader_parameter("use_vcol", false)
	gm.set_shader_parameter("puddles", 0.55)
	mi.material_override = gm
	add_child(mi)
	# painted bay lines every few metres, so a treadmill shot shows the ground going past
	var lm: ShaderMaterial = get_node("/root/Mat").get_mat("paint_white").duplicate()
	lm.set_shader_parameter("use_vcol", false)
	lm.set_shader_parameter("world_space", true)
	for i in range(-12, 13):
		for j in [-1, 1]:
			var q := MeshInstance3D.new()
			var bm := BoxMesh.new(); bm.size = Vector3(0.12, 0.004, 2.6)
			q.mesh = bm; q.material_override = lm
			q.position = Vector3(j * 3.2, 0.002, i * 6.0)
			add_child(q)
	var ym: ShaderMaterial = get_node("/root/Mat").get_mat("paint_yellow").duplicate()
	ym.set_shader_parameter("use_vcol", false); ym.set_shader_parameter("world_space", true)
	for j in [-1, 1]:
		var q := MeshInstance3D.new()
		var bm := BoxMesh.new(); bm.size = Vector3(0.14, 0.004, 200.0)
		q.mesh = bm; q.material_override = ym
		q.position = Vector3(j * 6.4, 0.002, 0)
		add_child(q)
	# cold sky glow, two floodlights, a run of coloured sign light
	var moon := DirectionalLight3D.new()
	add_child(moon)
	moon.rotation_degrees = Vector3(-62, -140, 0)
	moon.light_color = Color(0.45, 0.6, 0.9); moon.light_energy = 0.35; moon.shadow_enabled = false
	_spot(Vector3(-26, 22, -18), Color(0.72, 0.85, 1.0), 14.0, true)
	_spot(Vector3(24, 20, -30), Color(1.0, 0.82, 0.62), 9.0, false)
	var cols := [Color(1.0, 0.2, 0.55), Color(0.55, 0.8, 1.0), Color(1.0, 0.6, 0.25), Color(0.75, 0.85, 1.0)]
	for i in range(-5, 6):
		var o := OmniLight3D.new()
		o.light_color = cols[posmod(i, 4)]; o.light_energy = 1.3; o.omni_range = 11.0; o.omni_attenuation = 1.4
		o.position = Vector3(-7.5 if (i % 2 == 0) else 7.5, 2.6, i * 7.0)
		add_child(o)
	cam = Camera3D.new()
	add_child(cam)
	cam.current = true

func _spot(p: Vector3, c: Color, e: float, shadow: bool) -> void:
	var l := SpotLight3D.new()
	add_child(l)
	l.position = p; l.light_color = c; l.light_energy = e; l.spot_range = 90.0; l.spot_angle = 30.0
	l.spot_angle_attenuation = 0.6; l.shadow_enabled = shadow; l.shadow_blur = 2.0
	l.look_at(Vector3(0, 0, 4), Vector3.UP)
	_lights.append(l)

func _place_cam(kind: String, at: Vector3, facing: float, f: int) -> void:
	var target := at + Vector3(0, 1.0, 0)
	cam_target = target if _clip_frame <= 0 else cam_target.lerp(target, 0.12)
	var yaw := 30.0; var pitch := 36.0; var dist := 22.0; var fov := 24.0
	match kind:
		"game": pass
		"close": yaw = 38.0; pitch = 13.0; dist = 8.2; fov = 30.0
		"low": yaw = -55.0; pitch = 6.0; dist = 6.5; fov = 34.0
		"turntable": yaw = float(f) * 0.6; pitch = 16.0; dist = 8.0; fov = 30.0
		"top": yaw = 0.0; pitch = 80.0; dist = 14.0; fov = 30.0
		"front": yaw = rad_to_deg(facing); pitch = 10.0; dist = 8.0; fov = 30.0
	var y := deg_to_rad(yaw); var p := deg_to_rad(pitch)
	var dir := Vector3(sin(y) * cos(p), sin(p), cos(y) * cos(p))
	var tt := cam_target if kind != "game" else Vector3(cam_target.x, 1.0, cam_target.z)
	cam.fov = fov
	cam.position = tt + dir * dist
	cam.look_at(tt, Vector3.UP)
	cam.near = 0.2; cam.far = 300.0
	# the floodlights travel with the machine so a long walk stays lit the same
	for l in _lights:
		pass

func _load_seq(name: String) -> void:
	if seq_name == name and body != null:
		return
	if body != null:
		body.clear_debris(); body.queue_free()
	seq_name = name
	seq = YardSeq.build(name, body_json)
	body = _spawn()
	_clip_frame = -1

## capture harness entry points -------------------------------------------------

func clip_tick(name: String, f: int) -> void:
	var kv := name.split("@")
	_load_seq(kv[0])
	var i: int = mini(f, seq.frames.size() - 1)
	var fr: Dictionary = seq.frames[i]
	if f < seq.frames.size():
		body.present(fr["state"], fr["events"], DT)
	else:
		var st: Dictionary = (fr["state"] as Dictionary).duplicate()
		st["time"] = float(st["time"]) + DT * float(f - seq.frames.size() + 1)
		body.present(st, [], DT)
	_clip_frame = f
	_place_cam(kv[1] if kv.size() > 1 else "game", fr["state"]["pos"], fr["state"]["facing"], f)

func get_shots() -> Dictionary:
	var out := {}
	var spec := _env("YARD_SHOTS", "idle_close=idle:120:close,walk_game=walk_mid:260:game")
	for item in spec.split(","):
		var kv := item.split("=")
		var p := kv[1].split(":")
		out[kv[0]] = {"seq": p[0], "frame": int(p[1]), "cam": p[2]}
	return out

func apply_shot(n: String) -> void:
	var s: Dictionary = get_shots()[n]
	seq_name = ""
	_load_seq(s["seq"])
	for i in mini(int(s["frame"]) + 1, seq.frames.size()):
		var fr: Dictionary = seq.frames[i]
		body.present(fr["state"], fr["events"], DT)
	var st: Dictionary = seq.frames[mini(int(s["frame"]), seq.frames.size() - 1)]["state"]
	_clip_frame = -1
	_place_cam(s["cam"], st["pos"], st["facing"], int(s["frame"]))

# =============================================================================== numeric checks

var report := {}
var fails: Array = []

func _fail(seq_n: String, what: String, value, limit, frame := -1) -> void:
	fails.append({"seq": seq_n, "check": what, "value": value, "limit": limit, "frame": frame})

func _run_metrics() -> void:
	var only := _env("YARD_SEQ", "")
	var names: Array = YardSeq.names_for(body_json)
	if only != "": names = Array(only.split(","))
	var per := {}
	var total_us := 0.0; var total_n := 0
	for n in names:
		var r: Dictionary = await _measure(n)
		per[n] = r
		total_us += r["cost_us_total"]; total_n += r["frames_alive"]
		print("YARD %-12s frames=%d slide_frame=%.3fmm slide_stance=%.3fmm ground=[%.2f,%.2f]mm flat=%.3fdeg clamp=%d limit=%d ram=%d ram_axis=%.3fdeg aim=%.2fdeg/%d pop_ang=%.0f(%s@%d) pop_lin=%.1f cost=%.0fus steps=%d" % [
			n, r["frames"], r["slide_frame_mm"], r["slide_stance_mm"], r["ground_min_mm"], r["ground_max_mm"], r["flat_deg"], r["ik_clamped"], r["limit_viol"], r["ram_bad"],
			r["ram_axis_deg"], r["aim_deg"], r["aim_frames"], r["pop_ang"], r["pop_ang_part"], r["pop_ang_frame"], r["pop_lin"], r["cost_us"], r["steps"]])
	# contract checks
	var contract := {}
	if only == "":
		contract["random_start"] = await _check_random_start(["walk_mid", "walk_fast", "turn_place", "arc", "strafe", "aim_track", "act_" + _first_action(), "lose_" + _first_leg()])
		contract["determinism"] = await _check_determinism(["walk_mid", "turn_place", "start_stop", "act_" + _first_action(), "lose_" + _first_leg()])
		contract["settle"] = await _check_settle(["walk_slow", "walk_mid", "walk_fast", "turn_place", "arc", "start_stop", "strafe", "reverse", "act_" + _first_action(), "stagger"])
		contract["damage_states"] = _check_damage_states()
	var cost := total_us / maxf(1.0, total_n)
	if cost > FLOOR["cost_us"]: _fail("all", "cost_us", cost, FLOOR["cost_us"])
	report = {"machine": machine, "floor": FLOOR, "sequences": per, "contract": contract, "cost_us_mean": cost, "fails": fails,
		"engine": Engine.get_version_info()["string"], "passed": fails.is_empty()}
	var p := out_dir.path_join(machine + "_metrics.json")
	var f := FileAccess.open(p, FileAccess.WRITE)
	f.store_string(JSON.stringify(report, " "))
	f.close()
	print("YARD cost_mean=%.1fus  contract=%s" % [cost, JSON.stringify(contract)])
	var grouped := {}
	for x in fails:
		var k: String = "%s | %s" % [x["seq"], x["check"]]
		if not grouped.has(k): grouped[k] = {"n": 0, "first": x["frame"], "worst": x["value"]}
		grouped[k]["n"] += 1
		if typeof(x["value"]) in [TYPE_FLOAT, TYPE_INT] and typeof(grouped[k]["worst"]) in [TYPE_FLOAT, TYPE_INT] and absf(x["value"]) > absf(grouped[k]["worst"]): grouped[k]["worst"] = x["value"]
	for k in grouped.keys():
		print("YARD FAIL %-40s n=%d first_frame=%s worst=%s" % [k, grouped[k]["n"], str(grouped[k]["first"]), str(grouped[k]["worst"])])
	print("YARD RESULT %s fails=%d report=%s" % ["PASS" if fails.is_empty() else "FAIL", fails.size(), p])
	get_tree().quit(0 if fails.is_empty() else 1)

func _first_action() -> String:
	for a in body_json["actions"].keys():
		if a != "stagger": return a
	return "stagger"

func _first_leg() -> String:
	for g in body_json["parts"].keys():
		if g.begins_with("leg"): return g
	return body_json["parts"].keys()[0]

func _measure(n: String, start := 0, count := -1, b_in: MachineBody = null, check_first := false) -> Dictionary:
	var s := YardSeq.build(n, body_json)
	var b := b_in if b_in != null else _spawn()
	var r := {"frames": 0, "frames_alive": 0, "slide_frame_mm": 0.0, "slide_stance_mm": 0.0, "ground_min_mm": 0.0, "ground_max_mm": 0.0, "flat_deg": 0.0,
		"ik_clamped": 0, "limit_viol": 0, "ram_bad": 0, "ram_axis_deg": 0.0, "aim_deg": 0.0, "pop_ang": 0.0, "pop_ang_part": "", "pop_ang_frame": -1,
		"pop_lin": 0.0, "pop_lin_part": "", "cost_us": 0.0, "cost_us_total": 0.0, "steps": 0, "hashes": [], "nan": 0}
	var prev_foot := {}; var stance_acc := {}; var prev_contact := {}
	var q1: Array = []; var q2: Array = []; var p1: Array = []; var p2: Array = []
	var w1: Array = []; var v1: Array = []
	var end := s.frames.size() if count < 0 else mini(s.frames.size(), start + count)
	var died := false
	var lim_seen := {}
	var aim_prev := Vector3.ZERO; var aim_run := 0
	r["aim_frames"] = 0
	var trace := _env("YARD_TRACE", "") != ""
	for fi in range(start, end):
		var fr: Dictionary = s.frames[fi]
		var st: Dictionary = fr["state"]
		var ev: Array = fr["events"] if not (check_first and fi == start) else []
		var t0 := Time.get_ticks_usec()
		b.present(st, ev, DT)
		var us := float(Time.get_ticks_usec() - t0)
		r["frames"] += 1
		if not st["alive"]:
			died = true
			await get_tree().physics_frame
			continue
		r["cost_us_total"] += us; r["frames_alive"] += 1
		r["ik_clamped"] += b.n_clamped; r["limit_viol"] += b.n_limit; r["ram_bad"] += b.n_ram_bad
		if b.n_clamped > 0:
			_fail(n, "ik_clamped", b.n_clamped, 0, fi)
			if trace: print("YARD   clamp %s f=%d %s" % [n, fi, b.clamp_at])
		if b.n_limit > 0:
			_fail(n, "joint_limit", b.n_limit, 0, fi)
			lim_seen[b.limit_at.get_slice(" ", 0)] = b.limit_at
		if b.n_ram_bad > 0: _fail(n, "ram_travel", b.n_ram_bad, 0, fi)
		# ---- feet, measured on the model itself (the sole marker), not on what the planner intended
		for F in b.legs:
			if F.gone: continue
			var id: String = F.id
			var sole := b.marker_world("foot_%s_tip" % id)
			var mm := sole.y * 1000.0
			r["ground_min_mm"] = minf(r["ground_min_mm"], mm)
			if mm < -FLOOR["ground_mm"]: _fail(n, "foot_below_ground_mm", mm, -FLOOR["ground_mm"], fi)
			if F.contact and not F.drag:
				r["ground_max_mm"] = maxf(r["ground_max_mm"], mm)
				if mm > FLOOR["ground_mm"]: _fail(n, "stance_foot_floating_mm", mm, FLOOR["ground_mm"], fi)
				var up := b.part_world("leg_%s_foot" % id).basis.y.normalized()
				var flat := rad_to_deg(acos(clampf(up.dot(Vector3.UP), -1.0, 1.0)))
				r["flat_deg"] = maxf(r["flat_deg"], flat)
				if flat > FLOOR["foot_flat_deg"]: _fail(n, "foot_flat_deg", flat, FLOOR["foot_flat_deg"], fi)
				if prev_contact.get(id, false) and prev_foot.has(id):
					var d: float = (Vector2(sole.x, sole.z) - Vector2(prev_foot[id].x, prev_foot[id].z)).length() * 1000.0
					r["slide_frame_mm"] = maxf(r["slide_frame_mm"], d)
					stance_acc[id] = stance_acc.get(id, 0.0) + d
					r["slide_stance_mm"] = maxf(r["slide_stance_mm"], stance_acc[id])
					if d > FLOOR["slide_frame_mm"]: _fail(n, "slide_frame_mm", d, FLOOR["slide_frame_mm"], fi)
					if stance_acc[id] > FLOOR["slide_stance_mm"] and stance_acc[id] - d <= FLOOR["slide_stance_mm"]: _fail(n, "slide_stance_mm", stance_acc[id], FLOOR["slide_stance_mm"], fi)
				else:
					stance_acc[id] = 0.0
					if prev_foot.has(id): r["steps"] += 1
			prev_contact[id] = F.contact and not F.drag
			prev_foot[id] = sole
		# ---- rams: both ends on their pins, barrel and rod on one line
		for R in b.rams:
			if b._detached.has(R["group"]): continue
			var c: Node3D = b.node[R["cyl"]]; var ro: Node3D = b.node[R["rod"]]
			var a := c.global_position; var bb := ro.global_position
			var axis := (bb - a).normalized()
			var ca: Vector3 = (c.global_transform.basis * (R["dir0"] as Vector3)).normalized()
			var ra: Vector3 = (ro.global_transform.basis * (R["dir0"] as Vector3)).normalized()
			var e := rad_to_deg(maxf(acos(clampf(ca.dot(axis), -1, 1)), acos(clampf(ra.dot(axis), -1, 1))))
			r["ram_axis_deg"] = maxf(r["ram_axis_deg"], e)
			if e > FLOOR["ram_axis_deg"]: _fail(n, "ram_axis_deg", e, FLOOR["ram_axis_deg"], fi)
		# ---- head on the aim point (geometric)
		# Measured on every frame where the aim has been steadily trackable for AIM_SETTLE_S: weight 1, inside the
		# head's travel, and the aim direction (seen from the machine) not jumping. A head cannot be on a target
		# that has just appeared or teleported without snapping; how fast it gets there is bounded by the pop check.
		var trackable := false
		if st["aim_weight"] >= 0.999 and b.aim_reachable and b.rig["head"] != null and not b._detached.has("head"):
			var hp = st["parts"].get("head", null)
			if hp == null or hp["hp"] >= 0.5:
				var eye := b.marker_world(b.rig["head"]["eye"])
				var want := ((st["aim"] as Vector3) - eye).normalized()
				var want_l: Vector3 = b.global_transform.basis.inverse() * want
				trackable = aim_prev != Vector3.ZERO and rad_to_deg(acos(clampf(want_l.dot(aim_prev), -1, 1))) < AIM_JUMP_DEG
				aim_prev = want_l
				aim_run = aim_run + 1 if trackable else 0
				if aim_run >= int(AIM_SETTLE_S * 60.0):
					var fwd := b.part_world(b.rig["head"]["pitch"]).basis.z.normalized()
					var ae := rad_to_deg(acos(clampf(fwd.dot(want), -1, 1)))
					r["aim_deg"] = maxf(r["aim_deg"], ae); r["aim_frames"] += 1
					if ae > FLOOR["aim_deg"]: _fail(n, "aim_deg", ae, FLOOR["aim_deg"], fi)
			else: aim_prev = Vector3.ZERO
		else: aim_prev = Vector3.ZERO
		if not trackable: aim_run = 0
		# ---- pops: joint angular acceleration and part linear acceleration in the machine's own frame
		var qs: Array = []; var ps: Array = []
		for i in b.names.size():
			qs.append(b.node[i].transform.basis.get_rotation_quaternion())
			ps.append(b.xf[i].origin)
		if qs.size() == q1.size() and not ev.any(func(e): return e["type"] == "detach"):
			var ws: Array = []; var vs: Array = []
			for i in qs.size():
				var w: float = (q1[i] as Quaternion).angle_to(qs[i]) / DT
				var v: Vector3 = ((ps[i] as Vector3) - (p1[i] as Vector3)) / DT
				ws.append(w); vs.append(v)
				if w != w or v.x != v.x: r["nan"] += 1
			if ws.size() == w1.size():
				for i in ws.size():
					if not b.node[i].is_visible_in_tree(): continue
					var aa: float = absf(ws[i] - w1[i]) / DT
					var la: float = ((vs[i] as Vector3) - (v1[i] as Vector3)).length() / DT
					if aa > r["pop_ang"]:
						r["pop_ang"] = aa; r["pop_ang_part"] = b.names[i]; r["pop_ang_frame"] = fi
					if la > r["pop_lin"]:
						r["pop_lin"] = la; r["pop_lin_part"] = b.names[i]; r["pop_lin_frame"] = fi
					if trace and (la > FLOOR["pop_lin_acc"] or aa > FLOOR["pop_ang_acc"]) and r["frames"] < 100000:
						print("YARD   pop %s f=%d %s lin=%.0f ang=%.0f" % [n, fi, b.names[i], la, aa])
						var pn: String = b.names[i]
						if pn.begins_with("leg_"):
							for L in b.legs:
								if pn.begins_with("leg_" + L.id):
									print("YARD     leg %s swing=%s t=%.2f dur=%.2f rpos=%s th=%.2f d1=%.2f rel=%.2f" % [L.id, L.swing, L.sw_t, L.sw_dur, L.rpos, L.th, L.d1, L.rel])
			w1 = ws; v1 = vs
		else:
			w1 = []; v1 = []
		q1 = qs; p1 = ps
		r["hashes"].append(b.pose_hash())
	if r["pop_ang"] > FLOOR["pop_ang_acc"]: _fail(n, "pop_ang_acc", r["pop_ang"], FLOOR["pop_ang_acc"], r["pop_ang_frame"])
	if r["pop_lin"] > FLOOR["pop_lin_acc"]: _fail(n, "pop_lin_acc", r["pop_lin"], FLOOR["pop_lin_acc"])
	if r["nan"] > 0: _fail(n, "nan", r["nan"], 0)
	if n == "aim_track" and start == 0 and count < 0 and r["aim_frames"] < 200: _fail(n, "aim_check_vacuous", r["aim_frames"], 200)
	r["cost_us"] = r["cost_us_total"] / maxf(1.0, r["frames_alive"])
	if not lim_seen.is_empty(): print("YARD   limits ", n, " ", lim_seen.values())
	if r["pop_lin"] > FLOOR["pop_lin_acc"]: print("YARD   pop_lin ", n, " ", r["pop_lin_part"], "@", r.get("pop_lin_frame", -1))
	if died:
		r["wreck"] = await _check_wreck(n, b)
	if b_in == null:
		r["final_state"] = s.frames[end - 1]["state"]
		r["final_pose"] = _pose_of(b)
		if trace:
			print("YARD   end %s body spr=%s rot=%s drop=%.4f kick=%s omega=%.4f acc=%s facing_state=%.4f" % [n, b._spr_pos, b._spr_rot, b._drop, b._kick, b._omega, b._acc, float(r["final_state"]["facing"])])
			for L in b.legs:
				var e: Vector3 = L.pos - b.global_transform * L.home
				print("YARD   end %s leg %s swing=%s contact=%s y=%.4f t=%.2f off=%.1fmm yaw_off=%.2fdeg" % [n, L.id, L.swing, L.contact, L.pos.y, L.sw_t, e.length() * 1000.0, rad_to_deg(wrapf(L.yaw - b.global_rotation.y, -PI, PI))])
		b.clear_debris(); b.queue_free()
	r["hash"] = hash(r["hashes"])
	r.erase("hashes")
	return r

func _pose_of(b: MachineBody) -> Array:
	var out: Array = []
	for i in b.names.size():
		out.append(b.xf[i])
	return out

func _check_wreck(n: String, b: MachineBody) -> Dictionary:
	var bodies: Array = b.wreck_bodies()
	var out := {"bodies": bodies.size(), "max_speed": 0.0, "lowest_mm": 0.0, "core_y": 0.0}
	if bodies.is_empty():
		_fail(n, "wreck_bodies", 0, 1)
		return out
	for i in 120:
		await get_tree().physics_frame
	for rb: RigidBody3D in bodies:
		out["max_speed"] = maxf(out["max_speed"], rb.linear_velocity.length())
		if OS.get_environment("YARD_TRACE") != "" and rb.linear_velocity.length() > 0.05:
			print("YARD   wreck %s %s v=%.3f w=%.2f y=%.2f damp=%.1f frozen=%s" % [n, rb.name, rb.linear_velocity.length(), rb.angular_velocity.length(), rb.global_position.y, rb.linear_damp, rb.freeze])
		for cs in rb.get_children():
			if cs is CollisionShape3D:
				var sh: BoxShape3D = cs.shape
				var t: Transform3D = cs.global_transform
				for sx in [-1, 1]:
					for sy in [-1, 1]:
						for sz in [-1, 1]:
							var p := t * (sh.size * 0.5 * Vector3(sx, sy, sz))
							out["lowest_mm"] = minf(out["lowest_mm"], p.y * 1000.0)
	out["core_y"] = (bodies[0] as RigidBody3D).global_position.y
	if out["max_speed"] > FLOOR["wreck_rest_speed"]: _fail(n, "wreck_not_at_rest", out["max_speed"], FLOOR["wreck_rest_speed"])
	if out["lowest_mm"] < -FLOOR["wreck_sink_mm"]: _fail(n, "wreck_sunk_mm", out["lowest_mm"], -FLOOR["wreck_sink_mm"])
	return out

func _check_random_start(names: Array) -> Dictionary:
	## present() must give a sensible pose from any single state, with no history.
	var rng := RandomNumberGenerator.new(); rng.seed = 4242
	var tested := 0
	for n in names:
		var s := YardSeq.build(n, body_json)
		for k in 10:
			var start := rng.randi_range(1, s.frames.size() - 100)
			var before := fails.size()
			var r: Dictionary = await _measure(n, start, 90, null, true)
			tested += 1
			for i in range(before, fails.size()):
				fails[i]["check"] = "random_start:" + fails[i]["check"]
				fails[i]["start"] = start
	if tested == 0: _fail("contract", "random_start_vacuous", 0, 1)
	return {"starts": tested}

func _check_determinism(names: Array) -> Dictionary:
	var same := 0
	for n in names:
		var a: Dictionary = await _measure(n)
		var before := fails.size()
		var b: Dictionary = await _measure(n)
		fails.resize(before)            # the second run repeats any failures of the first
		if a["hash"] == b["hash"]: same += 1
		else: _fail(n, "determinism", b["hash"], a["hash"])
	return {"sequences": names.size(), "identical": same}

func _check_settle(names: Array) -> Dictionary:
	## After any history, standing still must end in the same pose a fresh body gives for that state.
	var worst_mm := 0.0; var worst_deg := 0.0
	for n in names:
		var before := fails.size()
		var a: Dictionary = await _measure(n)
		fails.resize(before)
		var fresh := _spawn()
		fresh.present(a["final_state"], [], DT)
		var fp := _pose_of(fresh)
		fresh.queue_free()
		for i in fp.size():
			var d: float = ((fp[i] as Transform3D).origin - (a["final_pose"][i] as Transform3D).origin).length() * 1000.0
			var g: float = rad_to_deg((fp[i] as Transform3D).basis.get_rotation_quaternion().angle_to((a["final_pose"][i] as Transform3D).basis.get_rotation_quaternion()))
			if d > worst_mm: worst_mm = d
			if g > worst_deg: worst_deg = g
			if d > FLOOR["settle_mm"] or g > FLOOR["settle_deg"]:
				_fail(n, "settle", [d, g, fresh.names[i] if is_instance_valid(fresh) else str(i)], [FLOOR["settle_mm"], FLOOR["settle_deg"]])
				break
	return {"sequences": names.size(), "worst_mm": worst_mm, "worst_deg": worst_deg}

func _check_damage_states() -> Dictionary:
	## Every part named in the data file has an intact, a damaged and a detached look.
	var b := _spawn()
	var missing: Array = []
	var seen := 0
	for g in body_json["parts"].keys():
		seen += 1
		var has_dmg := false
		for pn in b.rig["groups"].get(g, []):
			if b.dmg_node[b.idx[pn]] != null: has_dmg = true
		if not has_dmg: missing.append(g + ":damaged")
		if g != "body" and not b.rig["detach"].has(g): missing.append(g + ":detached")
	b.queue_free()
	if seen == 0: _fail("contract", "damage_states_vacuous", 0, 1)
	for m in missing: _fail("contract", "damage_state_missing", m, "")
	return {"parts": seen, "missing": missing}
