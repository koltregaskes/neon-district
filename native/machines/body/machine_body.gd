class_name MachineBody
extends Node3D
## A machine's body: shows the simulation's state, never feeds back into it.
##
##   present(state, events, delta) is called once per rendered frame (body contract, version 1).
##
## Everything primary is a pure function of the state it is handed. History is used only for
## (a) foot plants, so that a stance foot stays exactly where it landed, and (b) springs. Both are
## seeded from a stateless estimate whenever there is no usable history (first call, a jump in time,
## a scrub), and both converge on the same pose once the machine stands still.

signal footfall(pos: Vector3, weight: float)
signal servo(part: StringName, effort: float)
signal spark(pos: Vector3, dir: Vector3)

const UP := Vector3.UP
const DEBRIS_LAYER := 1 << 19      # cosmetic physics only: collides with world layer 1 and itself
const WORLD_LAYER := 1

@export var machine_id := "lasher"

# ---- tuning (overridden per machine in _configure)
var cfg := {
	"stance_scale": 1.0,        # widens or narrows the rest footprint
	"stroke": 0.62,             # preferred stance stroke in metres
	"t_min": 0.52, "t_max": 1.35,
	"duty_walk": 0.78, "duty_trot": 0.60,
	"trot_speed": 1.7,          # speed at which the walk has fully become a trot
	"step_height": 0.20,
	"idle_tol": 0.07,           # a foot further than this from home takes a corrective step when idle
	"reach_soft": 0.97,         # fraction of full leg extension the planner may use
	"body_shift": 0.30,         # how far the body moves over its supporting feet
	"body_sag": 0.035,          # how far an unsupported corner drops
	"spring_w": 9.0,            # body spring natural frequency (rad/s)
	"spring_z": 0.62,           # body spring damping ratio (below 1: a little overshoot)
	"lean_accel": 0.012,        # radians of lean per m/s^2
	"head_w": 26.0,
	"mass": 900.0,
}

# ---- rig
var rig := {}
var names: Array[String] = []
var idx := {}
var node: Array[Node3D] = []
var dmg_node: Array = []            # MeshInstance3D or null
var mesh_node: Array = []
var parent: PackedInt32Array
var pivot: PackedVector3Array       # rest pivot in body space
var rest_local: PackedVector3Array  # rest origin relative to parent
var local_b: Array[Basis] = []
var xf: Array[Transform3D] = []     # body-space transform of each part this frame
var group_of: Array[String] = []
var legs: Array = []
var arms: Array = []
var rams: Array = []
var lamps := {}
var model: Node3D
var body_i := 0

# ---- history (secondary only)
var _has_hist := false
var _last_time := -1e9
var _last_pos := Vector3.ZERO
var _last_facing := 0.0
var _last_vel := Vector3.ZERO
var _clock := 0.0
var _facing := 0.0
var _omega := 0.0
var _acc := Vector3.ZERO
var _spr_pos := Vector3.ZERO; var _spr_pos_v := Vector3.ZERO
var _spr_rot := Vector3.ZERO; var _spr_rot_v := Vector3.ZERO
var _kick := Vector3.ZERO; var _kick_v := Vector3.ZERO          # stagger impulse (settles to zero)
var _kick_r := Vector3.ZERO; var _kick_rv := Vector3.ZERO
var _head := Vector2.ZERO; var _head_v := Vector2.ZERO
var _dead := false
var _wreck: Node3D
var _debris: Array = []
var _detached := {}
var _dangle := {}                 # ram name -> Vector2 swing state

# ---- per-frame outputs for the checks
var dbg := {}

# =============================================================================== setup

func _ready() -> void:
	_configure()
	_load()

func _configure() -> void:
	pass

func _load() -> void:
	var ps: PackedScene = load("res://assets/gen/mach_%s.glb" % machine_id)
	if ps == null:
		push_error("machine model missing: " + machine_id); return
	model = ps.instantiate()
	add_child(model)
	get_node("/root/Mat").apply_tree(model)
	rig = JSON.parse_string(FileAccess.get_file_as_string("res://machines/data/%s.rig.json" % machine_id))
	# topological order: parents first
	var pending: Array = rig["parts"].keys()
	pending.sort()
	while not pending.is_empty():
		var rest: Array = []
		for n in pending:
			var p = rig["parts"][n]["parent"]
			if p == null or idx.has(p):
				idx[n] = names.size(); names.append(n)
			else:
				rest.append(n)
		if rest.size() == pending.size():
			push_error("rig has a parent cycle"); return
		pending = rest
	var count := names.size()
	parent.resize(count); pivot.resize(count); rest_local.resize(count)
	node.resize(count); dmg_node.resize(count); mesh_node.resize(count)
	local_b.resize(count); xf.resize(count); group_of.resize(count)
	for i in count:
		var d: Dictionary = rig["parts"][names[i]]
		parent[i] = idx[d["parent"]] if d["parent"] != null else -1
		pivot[i] = _v3(d["pivot"])
		rest_local[i] = pivot[i] - (pivot[parent[i]] if parent[i] >= 0 else Vector3.ZERO)
		group_of[i] = d["group"] if d["group"] != null else ""
		var nd: Node3D = model.find_child(names[i], true, false)
		if nd == null:
			push_error("part missing from model: " + names[i]); return
		node[i] = nd
		mesh_node[i] = nd if nd is MeshInstance3D else null
		var dn: Node = nd.get_node_or_null(NodePath(names[i] + "~dmg"))
		if dn == null:
			dn = model.find_child(names[i] + "~dmg", true, false)
		dmg_node[i] = dn
		if dn: (dn as Node3D).visible = false
		local_b[i] = Basis.IDENTITY
		xf[i] = Transform3D(Basis.IDENTITY, pivot[i])
	body_i = idx["body"]
	for l in rig["legs"]:
		legs.append(_make_leg(l))
	for L in legs:
		for M in legs:
			if M != L and (M["home"].x > 0.0) != (L["home"].x > 0.0) and (M["home"].z > 0.0) != (L["home"].z > 0.0):
				L["diag"] = M["id"]
	for a in rig["arms"]:
		arms.append(_make_arm(a))
	for r in rig["rams"]:
		var c: int = idx[r["cyl"]]; var ro: int = idx[r["rod"]]
		rams.append({"cyl": c, "rod": ro, "dir0": (pivot[ro] - pivot[c]).normalized(), "dmin": r["dmin"], "dmax": r["dmax"], "group": r["group"], "name": r["cyl"]})
	for ln in rig["lamps"]:
		var mi: MeshInstance3D = node[idx[ln]]
		var m: ShaderMaterial = (mi.get_surface_override_material(0) as ShaderMaterial).duplicate()
		mi.set_surface_override_material(0, m)
		var light := OmniLight3D.new()
		light.omni_range = 3.5; light.light_energy = 0.0; light.shadow_enabled = false
		light.omni_attenuation = 1.6
		mi.add_child(light)
		lamps[ln] = {"mat": m, "light": light, "i": idx[ln]}

func _v3(a) -> Vector3:
	return Vector3(a[0], a[1], a[2])

func _chain(h: int, u: int, l: int, e: int) -> Dictionary:
	var H := pivot[h]
	var h0 := (pivot[e] - H); h0.y = 0.0; h0 = h0.normalized()
	var p1 := _plane(pivot[u], H, h0); var k := _plane(pivot[l], H, h0); var a := _plane(pivot[e], H, h0)
	return {"h": h, "u": u, "l": l, "e": e, "H": H, "h0": h0, "n0": h0.cross(UP).normalized(), "p1": p1,
		"L1": (k - p1).length(), "L2": (a - k).length(), "a1_0": (k - p1).angle(), "a2_0": (a - k).angle(),
		"lim_u": _lim(u), "lim_l": _lim(l), "lim_h": _lim(h)}

func _lim(i: int) -> Vector2:
	var l = rig["parts"][names[i]]["limits"]
	return Vector2(deg_to_rad(l[0]), deg_to_rad(l[1])) if l != null else Vector2(-PI, PI)

func _plane(p: Vector3, H: Vector3, h0: Vector3) -> Vector2:
	return Vector2((p - H).dot(h0), p.y - H.y)

func _make_leg(l: Dictionary) -> Dictionary:
	var c := _chain(idx[l["hip"]], idx[l["upper"]], idx[l["lower"]], idx[l["foot"]])
	var sole := _v3(l["sole"])
	c["id"] = l["id"]; c["group"] = l["group"]
	c["sole0"] = sole
	c["ank_h"] = pivot[c["e"]].y - sole.y
	var home := sole; home.x *= cfg["stance_scale"]; home.z *= cfg["stance_scale"]; home.y = 0.0
	c["home"] = home
	c["yaw0"] = 0.0
	# gait slot: lateral-sequence walk order and trot pairing, by quadrant
	var front := home.z > 0.0; var left := home.x > 0.0
	c["off_walk"] = (0.0 if left else 0.5) + (0.0 if front else 0.75)
	c["off_walk"] = fposmod(c["off_walk"], 1.0)
	c["off_trot"] = 0.0 if (front == left) else 0.5
	c["plant"] = Vector3.ZERO; c["plant_yaw"] = 0.0
	c["swing"] = false; c["sw_t"] = 0.0; c["sw_dur"] = 0.3; c["sw_from"] = Vector3.ZERO; c["sw_from_yaw"] = 0.0; c["sw_to"] = Vector3.ZERO; c["sw_to_yaw"] = 0.0
	c["done"] = false; c["diag"] = ""
	c["pos"] = home; c["yaw"] = 0.0; c["contact"] = true; c["drag"] = false
	return c

func _make_arm(a: Dictionary) -> Dictionary:
	var c := _chain(idx[a["shoulder"]], idx[a["upper"]], idx[a["fore"]], idx[a["tool"]])
	c["id"] = a["id"]; c["group"] = a["group"]
	c["tip0"] = _v3(a["tip"])
	var t := _plane(c["tip0"], c["H"], c["h0"]) - _plane(pivot[c["e"]], c["H"], c["h0"])
	c["tool_len"] = t.length(); c["tool_a0"] = t.angle()
	c["lim_t"] = _lim(c["e"])
	return c

# =============================================================================== the contract

func present(state: Dictionary, events: Array, delta: float) -> void:
	if model == null:
		return
	var pos: Vector3 = state.get("pos", Vector3.ZERO)
	var vel: Vector3 = state.get("vel", Vector3.ZERO)
	var facing: float = state.get("facing", 0.0)
	var time: float = state.get("time", 0.0)
	var alive: bool = state.get("alive", true)
	var parts: Dictionary = state.get("parts", {})
	var seed_i: int = state.get("seed", 0)
	_facing = facing
	global_transform = Transform3D(Basis(UP, facing), pos)
	dbg = {"ik_clamped": 0, "limit_viol": 0, "ram_bad": 0, "feet": [], "aim_err": -1.0}

	# ---- history bookkeeping
	var cont := _has_hist and absf((time - _last_time) - delta) < 0.02 and delta > 0.0 and delta < 0.2
	if not cont:
		_reset_history(state)
	else:
		var w := wrapf(facing - _last_facing, -PI, PI) / delta
		_omega = lerpf(_omega, w, 1.0 - exp(-delta * 14.0))
		var a := (vel - _last_vel) / delta
		_acc = _acc.lerp(a, 1.0 - exp(-delta * 8.0))
	_last_time = time; _last_pos = pos; _last_facing = facing; _last_vel = vel; _has_hist = true

	_apply_damage_state(parts, events)

	if not alive:
		_present_dead(state, events, cont)
		return
	if _dead:
		_revive()

	var inv_root := global_transform.affine_inverse()
	var v_loc := global_transform.basis.inverse() * vel
	v_loc.y = 0.0
	var act: Dictionary = _action_pose(state)

	# ---- events that kick the springs
	for e in events:
		if e.get("type", "") == "hit":
			var d: Vector3 = global_transform.basis.inverse() * (e.get("dir", Vector3.ZERO) as Vector3)
			var f: float = float(e.get("force", 1.0)) / maxf(cfg["mass"], 1.0)
			_kick_v += Vector3(d.x, 0, d.z) * f * 6.0
			_kick_rv += Vector3(d.z, 0, -d.x) * f * 3.0
			spark.emit(e.get("pos", pos), -(e.get("dir", Vector3.FORWARD) as Vector3))

	# ---- gait: where each foot is (root space)
	_gait(delta, cont, v_loc, time, parts, act)

	# ---- body over its feet
	var B := _body_transform(delta, cont, v_loc, act, time, seed_i)

	# ---- pose
	for i in names.size():
		local_b[i] = Basis.IDENTITY
	var Binv := B.affine_inverse()
	for L in legs:
		_solve_leg(L, B, Binv, parts)
	_solve_arms(state, B, Binv, act, parts, inv_root, time, seed_i)
	_solve_head(state, B, delta, cont, act, inv_root, time, seed_i)
	_extra_pose(state, act, delta)
	_flush(B)
	_solve_rams(delta, cont, parts)
	_lamps(state, act, time, seed_i)
	_last_events(events)

func _last_events(_events: Array) -> void:
	pass

func _extra_pose(_state: Dictionary, _act: Dictionary, _delta: float) -> void:
	pass

func _reset_history(state: Dictionary) -> void:
	_omega = 0.0; _acc = Vector3.ZERO
	_spr_pos_v = Vector3.ZERO; _spr_rot_v = Vector3.ZERO
	_kick = Vector3.ZERO; _kick_v = Vector3.ZERO; _kick_r = Vector3.ZERO; _kick_rv = Vector3.ZERO
	_head_v = Vector2.ZERO
	_dangle.clear()
	var vel: Vector3 = state.get("vel", Vector3.ZERO)
	var v_loc := Basis(UP, state.get("facing", 0.0)).inverse() * vel
	var sp := Vector2(v_loc.x, v_loc.z).length()
	var T := _cycle_time(sp)
	_clock = fposmod(float(state.get("time", 0.0)) / T, 1.0)
	_has_hist = false

# =============================================================================== gait

func _cycle_time(speed: float) -> float:
	var duty := _duty(speed)
	if speed < 0.02:
		return cfg["t_max"]
	return clampf(cfg["stroke"] / (speed * duty), cfg["t_min"], cfg["t_max"])

func _gait_mix(speed: float) -> float:
	return smoothstep(0.55 * cfg["trot_speed"], cfg["trot_speed"], speed)

func _duty(speed: float) -> float:
	return lerpf(cfg["duty_walk"], cfg["duty_trot"], _gait_mix(speed))

func _leg_usable(L: Dictionary, parts: Dictionary) -> int:
	## 2 = bears weight, 1 = attached but limp (drags), 0 = gone
	var p = parts.get(L["group"], null)
	if p == null: return 2
	if not p.get("attached", true): return 0
	return 2 if float(p.get("hp", 1.0)) > 0.34 else 1

func _gait(delta: float, cont: bool, v_loc: Vector3, time: float, parts: Dictionary, act: Dictionary) -> void:
	var root := global_transform
	var eff := Vector2(v_loc.x, v_loc.z).length() + absf(_omega) * 0.9
	var T := _cycle_time(eff)
	var duty := _duty(eff)
	var mix := _gait_mix(eff)
	var live: Array = []
	for L in legs:
		if _leg_usable(L, parts) == 2: live.append(L)
	var tripod := live.size() < legs.size()
	if tripod:
		duty = maxf(duty, 0.74); mix = 0.0
		T = maxf(T, 0.8)
	var swing_frac := 1.0 - duty
	var moving := eff > 0.06
	# does any foot need to move? (keeps the clock running while idle only until the stance is tidy)
	var untidy := false
	if cont:
		for L in live:
			var want: Vector3 = root * (L["home"] as Vector3)
			var e: Vector3 = (L["plant"] as Vector3) - want; e.y = 0.0
			if L["swing"] or e.length() > cfg["idle_tol"] or absf(wrapf(L["plant_yaw"] - _facing, -PI, PI)) > 0.22:
				untidy = true
	if cont and (moving or untidy):
		_clock = fposmod(_clock + delta / T, 1.0)
	var k := 0
	for L in legs:
		var use := _leg_usable(L, parts)
		var home: Vector3 = L["home"]
		var off: float
		if tripod:
			off = float(live.find(L)) / maxf(1.0, float(live.size()))
		else:
			off = lerp_angle(L["off_walk"] * TAU, L["off_trot"] * TAU, mix) / TAU
		var phi := fposmod(_clock + off, 1.0)
		# velocity of the ground under this foot, in root space
		var gv := Vector3(v_loc.x, 0, v_loc.z) + Vector3(0, _omega, 0).cross(home)
		var stroke := gv * duty * T
		var slim: float = cfg["stroke"] * 1.25
		if stroke.length() > slim: stroke = stroke.normalized() * slim
		L["drag"] = false
		if use == 0:
			L["contact"] = false; L["swing"] = false
			k += 1; continue
		if use == 1:
			# limp: the foot drags behind its home, never bears weight
			var want: Vector3 = root * (home - Vector3(v_loc.x, 0, v_loc.z).limit_length(1.0) * 0.28)
			if not cont: L["plant"] = want
			else: L["plant"] = (L["plant"] as Vector3).lerp(want, 1.0 - exp(-delta * 3.2))
			L["plant"].y = 0.0
			L["plant_yaw"] = lerp_angle(L["plant_yaw"], _facing, 1.0 - exp(-delta * 2.0)) if cont else _facing
			L["pos"] = L["plant"]; L["yaw"] = L["plant_yaw"]; L["contact"] = true; L["drag"] = true; L["swing"] = false
			k += 1; continue
		if not cont:
			# stateless seed: where a steadily walking machine would have this foot at this phase
			if moving and phi < swing_frac:
				var tau := phi / swing_frac
				L["swing"] = true; L["sw_t"] = tau; L["sw_dur"] = swing_frac * T
				L["sw_from"] = root * (home - stroke * 0.5); L["sw_from_yaw"] = _facing
				L["sw_to"] = root * (home + stroke * 0.5); L["sw_to_yaw"] = _facing
			else:
				var sig := (phi - swing_frac) / duty if moving else 0.5
				L["swing"] = false
				L["plant"] = root * (home + stroke * (0.5 - sig)); L["plant_yaw"] = _facing
		else:
			if phi >= swing_frac: L["done"] = false
			var want: Vector3 = root * home
			var e: Vector3 = (L["plant"] as Vector3) - want; e.y = 0.0
			var blocked := false
			for M in live:
				if M != L and M["swing"] and (tripod or M["id"] != L["diag"]): blocked = true
			if not L["swing"] and not blocked:
				var yaw_e := absf(wrapf(L["plant_yaw"] - _facing, -PI, PI))
				var need: bool = moving or e.length() > cfg["idle_tol"] or yaw_e > 0.22
				var window: bool = phi < swing_frac * 0.6 and not L["done"]
				var urgent: bool = e.length() > cfg["stroke"] * 0.95 or yaw_e > 0.7
				if (window and need) or urgent:
					L["swing"] = true; L["sw_t"] = 0.0; L["done"] = true
					L["sw_dur"] = maxf(0.16, (swing_frac - phi) * T) if window else maxf(0.2, swing_frac * T * 0.7)
					L["sw_from"] = L["plant"]; L["sw_from_yaw"] = L["plant_yaw"]
			if L["swing"]:
				L["sw_t"] += delta / maxf(L["sw_dur"], 0.05)
				if L["sw_t"] < 0.8:
					# keep re-planning the landing until late in the swing
					var rem: float = (1.0 - L["sw_t"]) * L["sw_dur"]
					var fut := Transform3D(Basis(UP, _facing + _omega * rem), root.origin + root.basis * Vector3(v_loc.x, 0, v_loc.z) * rem)
					L["sw_to"] = fut * (home + (stroke * 0.5 if moving else Vector3.ZERO))
					L["sw_to_yaw"] = _facing + _omega * rem
				if L["sw_t"] >= 1.0:
					L["swing"] = false
					L["plant"] = L["sw_to"]; L["plant"].y = 0.0; L["plant_yaw"] = L["sw_to_yaw"]
					footfall.emit(L["plant"], cfg["mass"] / maxf(1.0, live.size() - 1.0))
		if L["swing"]:
			var t: float = clampf(L["sw_t"], 0.0, 1.0)
			var s := t * t * t * (t * (6.0 * t - 15.0) + 10.0)          # travel: eased both ends
			var p: Vector3 = (L["sw_from"] as Vector3).lerp(L["sw_to"], s)
			var wt := t / (t + (1.0 - t) * 1.45)                       # peak early: quick lift, long soft landing
			var lift := 16.0 * wt * wt * (1.0 - wt) * (1.0 - wt)
			var d: float = ((L["sw_to"] as Vector3) - (L["sw_from"] as Vector3)).length()
			p.y = lift * cfg["step_height"] * clampf(0.45 + d / cfg["stroke"] * 0.55, 0.45, 1.15)
			L["pos"] = p
			L["yaw"] = lerp_angle(L["sw_from_yaw"], L["sw_to_yaw"], s)
			L["contact"] = false
		else:
			L["pos"] = L["plant"]; L["yaw"] = L["plant_yaw"]; L["contact"] = true
		k += 1
	# action overrides (a stomp lifts and slams feet itself)
	var fo: Dictionary = act.get("feet", {})
	for L in legs:
		if fo.has(L["id"]) and _leg_usable(L, parts) == 2:
			var o: Dictionary = fo[L["id"]]
			var w: float = o["w"]
			if w > 0.0:
				var tgt: Vector3 = root * (o["pos"] as Vector3)
				L["pos"] = (L["pos"] as Vector3).lerp(tgt, w)
				L["contact"] = (L["pos"] as Vector3).y < 0.004 and w >= 0.999
				L["act"] = true
				if w >= 0.999 and not L["swing"]:
					L["plant"] = Vector3(tgt.x, 0, tgt.z)
			if o.get("land", false) and not L.get("landed", false):
				footfall.emit(L["pos"], cfg["mass"] * 1.6)
			L["landed"] = o.get("land", false)
		else:
			L["act"] = false

# =============================================================================== body

func _body_transform(delta: float, cont: bool, v_loc: Vector3, act: Dictionary, time: float, seed_i: int) -> Transform3D:
	var inv := global_transform.affine_inverse()
	var shift := Vector3.ZERO
	var sup := 0
	var sag := Vector2.ZERO
	var c_home := Vector3.ZERO; var c_foot := Vector3.ZERO
	for L in legs:
		var home: Vector3 = L["home"]
		var f: Vector3 = inv * (L["pos"] as Vector3)
		if L["contact"] and not L["drag"]:
			sup += 1
			c_home += home; c_foot += Vector3(f.x, 0, f.z)
		else:
			var lift := clampf(f.y / maxf(cfg["step_height"], 0.01), 0.0, 1.0) if not L["drag"] else 1.0
			if not L["contact"] and not L["swing"] and not L.get("act", false): lift = 1.0     # leg gone
			sag += Vector2(home.x, home.z).normalized() * lift
	if sup > 0:
		# the body moves over the centre of its supporting feet
		var all := Vector3.ZERO
		for L in legs: all += L["home"]
		all /= legs.size()
		shift = ((c_foot / sup) - all) * cfg["body_shift"]
	var t_pos := Vector3(shift.x, -sag.length() * cfg["body_sag"] * 0.6, shift.z)
	# an unsupported corner drops: roll about Z for x, pitch about X for z
	var t_rot := Vector3(sag.y * cfg["body_sag"] * 1.1, 0.0, -sag.x * cfg["body_sag"] * 1.1)
	# lean into acceleration and into turns
	t_rot.x += clampf(_acc.dot(global_transform.basis.z) * cfg["lean_accel"], -0.09, 0.09)
	t_rot.z += clampf(-_acc.dot(global_transform.basis.x) * cfg["lean_accel"], -0.09, 0.09)
	# engine idle: a slow breath, never still
	var ph := float(seed_i % 97) * 0.37
	t_pos.y += sin(time * 1.9 + ph) * 0.006
	t_rot.x += sin(time * 1.3 + ph * 2.0) * 0.004
	if not cont:
		_spr_pos = t_pos; _spr_rot = t_rot
	else:
		var w: float = cfg["spring_w"]; var z: float = cfg["spring_z"]
		_spr_pos_v += ((t_pos - _spr_pos) * w * w - _spr_pos_v * 2.0 * z * w) * delta
		_spr_pos += _spr_pos_v * delta
		_spr_rot_v += ((t_rot - _spr_rot) * w * w - _spr_rot_v * 2.0 * z * w) * delta
		_spr_rot += _spr_rot_v * delta
		var kw := 7.0; var kz := 0.38
		_kick_v += (-_kick * kw * kw - _kick_v * 2.0 * kz * kw) * delta
		_kick += _kick_v * delta
		_kick_rv += (-_kick_r * kw * kw - _kick_rv * 2.0 * kz * kw) * delta
		_kick_r += _kick_rv * delta
		_kick = _kick.limit_length(0.3); _kick_r = _kick_r.limit_length(0.25)
	var p: Vector3 = _spr_pos + _kick + (act.get("body_pos", Vector3.ZERO) as Vector3)
	var r: Vector3 = _spr_rot + _kick_r + (act.get("body_rot", Vector3.ZERO) as Vector3)
	var b := Basis(UP, r.y) * Basis(Vector3.RIGHT, r.x) * Basis(Vector3.BACK, r.z)
	# rotate about a point at hip height so the feet stay put
	var c := Vector3(0, pivot[legs[0]["h"]].y if not legs.is_empty() else 0.5, 0)
	return Transform3D(b, p + c - b * c)

# =============================================================================== inverse kinematics

func _solve_chain(C: Dictionary, target: Vector3, soft := 1.0) -> Dictionary:
	## Hip yaw about the vertical pin, then an analytic two-bone solve in the leg plane (bend held on the rest side).
	var H: Vector3 = C["H"]; var h0: Vector3 = C["h0"]
	var d := target - H
	var dh := Vector3(d.x, 0, d.z)
	var r := dh.length()
	var th := 0.0
	if r > 1e-4:
		th = atan2(h0.cross(dh).y, h0.dot(dh))
	var p1: Vector2 = C["p1"]
	var t := Vector2(r, d.y) - p1
	var L1: float = C["L1"]; var L2: float = C["L2"]
	var dist := t.length()
	var hi := (L1 + L2) * soft; var lo := absf(L1 - L2) + 0.02
	var clamped := false
	if dist > hi: dist = hi; clamped = true
	if dist < lo: dist = lo; clamped = true
	var g := t.angle()
	var a := acos(clampf((L1 * L1 + dist * dist - L2 * L2) / (2.0 * L1 * dist), -1.0, 1.0))
	var a1: float = g + a * float(C.get("bend", 1.0))
	var knee: Vector2 = Vector2(cos(a1), sin(a1)) * L1
	var a2: float = (Vector2(cos(g), sin(g)) * dist - knee).angle()
	return {"th": th, "d1": wrapf(a1 - C["a1_0"], -PI, PI), "d2": wrapf(a2 - C["a2_0"], -PI, PI), "clamped": clamped}

func _apply_chain(C: Dictionary, s: Dictionary) -> void:
	var n0: Vector3 = C["n0"]
	local_b[C["h"]] = Basis(UP, s["th"])
	local_b[C["u"]] = Basis(n0, s["d1"])
	local_b[C["l"]] = Basis(n0, s["d2"] - s["d1"])
	if s["clamped"]: dbg["ik_clamped"] += 1
	var lu: Vector2 = C["lim_u"]; var ll: Vector2 = C["lim_l"]; var lh: Vector2 = C["lim_h"]
	var rel: float = wrapf(s["d2"] - s["d1"], -PI, PI)
	if s["d1"] < lu.x - 0.002 or s["d1"] > lu.y + 0.002 or rel < ll.x - 0.002 or rel > ll.y + 0.002 or s["th"] < lh.x - 0.002 or s["th"] > lh.y + 0.002:
		dbg["limit_viol"] += 1
		dbg["limit_at"] = "%s th=%.0f d1=%.0f rel=%.0f" % [names[C["u"]], rad_to_deg(s["th"]), rad_to_deg(s["d1"]), rad_to_deg(rel)]

func _solve_leg(L: Dictionary, B: Transform3D, Binv: Transform3D, parts: Dictionary) -> void:
	var use := _leg_usable(L, parts)
	var inv := global_transform.affine_inverse()
	var sole_root: Vector3 = inv * (L["pos"] as Vector3)
	var yaw_root: float = wrapf(L["yaw"] - _facing, -PI, PI)
	var foot_b := Binv.basis * Basis(UP, yaw_root)
	if use == 0:
		# stump: the upper link hangs
		local_b[L["u"]] = Basis(L["n0"], deg_to_rad(-38.0))
		dbg["feet"].append({"id": L["id"], "pos": Vector3.ZERO, "contact": false, "drag": false, "gone": true})
		return
	var ank := Binv * (sole_root + Vector3(0, L["ank_h"], 0))
	var s := _solve_chain(L, ank, cfg["reach_soft"] if use == 2 else 1.0)
	_apply_chain(L, s)
	if use == 1 and s["clamped"]: dbg["ik_clamped"] -= 1
	var chain_b: Basis = local_b[L["h"]] * local_b[L["u"]] * local_b[L["l"]]
	local_b[L["e"]] = chain_b.inverse() * foot_b
	dbg["feet"].append({"id": L["id"], "pos": L["pos"], "contact": L["contact"], "drag": L["drag"], "gone": false, "yaw": L["yaw"]})

func _arm_to(A: Dictionary, tip: Vector3, pitch: float) -> void:
	## Put the tool tip at tip (body space) with the tool pitched 'pitch' radians above the horizontal.
	var H: Vector3 = A["H"]; var h0: Vector3 = A["h0"]
	var dh := tip - H; dh.y = 0.0
	var hd := dh.normalized() if dh.length() > 1e-4 else h0
	var wrist: Vector3 = tip - (hd * cos(pitch) + UP * sin(pitch)) * A["tool_len"]
	var s := _solve_chain(A, wrist, 0.995)
	_apply_chain(A, s)
	local_b[A["e"]] = Basis(A["n0"], (pitch - A["tool_a0"]) - s["d2"])

func _solve_arms(_state: Dictionary, _B: Transform3D, _Binv: Transform3D, _act: Dictionary, _parts: Dictionary, _inv_root: Transform3D, _time: float, _seed: int) -> void:
	pass

func _solve_head(state: Dictionary, B: Transform3D, delta: float, cont: bool, act: Dictionary, inv_root: Transform3D, time: float, seed_i: int) -> void:
	if rig["head"] == null: return
	var yi: int = idx[rig["head"]["yaw"]]; var pi_: int = idx[rig["head"]["pitch"]]
	var aw: float = clampf(state.get("aim_weight", 0.0), 0.0, 1.0)
	var eye_p := pivot[pi_]
	var tgt := Vector2.ZERO
	var want := Vector2.ZERO
	if aw > 0.0:
		var a: Vector3 = (B.affine_inverse() * (inv_root * (state.get("aim", Vector3.ZERO) as Vector3))) - eye_p
		want = Vector2(atan2(a.x, a.z), atan2(a.y, Vector2(a.x, a.z).length()))
	# calm: slow survey with saccades (deterministic in time and seed)
	var ph := float(seed_i % 31)
	var slot := floorf(time / 1.7 + ph)
	var h1 := sin(slot * 12.9898 + ph * 78.233) * 43758.5453; h1 = h1 - floorf(h1)
	var h2 := sin(slot * 39.3468 + ph * 11.135) * 24634.6345; h2 = h2 - floorf(h2)
	var idle := Vector2((h1 - 0.5) * 1.5, (h2 - 0.6) * 0.3)
	tgt = idle.lerp(want, aw) + (act.get("head", Vector2.ZERO) as Vector2) * (1.0 - aw * 0.8)
	var ly := _lim(yi); var lp := _lim(pi_)
	tgt.x = clampf(tgt.x, ly.x, ly.y); tgt.y = clampf(tgt.y, lp.x, lp.y)
	if not cont:
		_head = tgt
	else:
		var w: float = cfg["head_w"] * lerpf(0.45, 1.0, aw)
		_head_v += ((tgt - _head) * w * w - _head_v * 2.0 * 0.85 * w) * delta
		_head += _head_v * delta
	var hp_state = (state.get("parts", {}) as Dictionary).get("head", null)
	var out := _head
	if hp_state != null and float(hp_state.get("hp", 1.0)) < 0.5:
		# a damaged head hunts: its aim wanders
		out += Vector2(sin(time * 7.3 + ph), sin(time * 5.1)) * 0.22 * (1.0 - float(hp_state.get("hp", 1.0)) * 2.0)
	local_b[yi] = Basis(UP, out.x)
	local_b[pi_] = Basis(Vector3.RIGHT, -out.y)
	if aw >= 0.999:
		dbg["aim_err"] = rad_to_deg(Vector2(wrapf(want.x - out.x, -PI, PI), want.y - out.y).length())
		dbg["aim_reachable"] = want.x >= ly.x and want.x <= ly.y and want.y >= lp.x and want.y <= lp.y

# =============================================================================== write the pose

func _flush(B: Transform3D) -> void:
	for i in names.size():
		var loc := Transform3D(local_b[i], rest_local[i])
		if i == body_i:
			loc = B
			xf[i] = loc
		else:
			xf[i] = xf[parent[i]] * loc
		node[i].transform = loc

func _solve_rams(delta: float, cont: bool, parts: Dictionary) -> void:
	for R in rams:
		var c: int = R["cyl"]; var ro: int = R["rod"]
		var gone := _detached.has(R["group"])
		var a := xf[parent[c]] * rest_local[c]
		var b := xf[parent[ro]] * rest_local[ro]
		var d := b - a
		var dir0: Vector3 = R["dir0"]
		if gone:
			# the barrel hangs from its pin and swings
			var down := xf[parent[c]].basis.inverse() * (global_transform.basis.inverse() * Vector3.DOWN)
			var qd := Quaternion(dir0, down.normalized())
			node[c].transform = Transform3D(Basis(qd), rest_local[c])
			continue
		var len := d.length()
		if len < R["dmin"] - 0.002 or len > R["dmax"] + 0.002:
			var p = parts.get(R["group"], null)
			if p == null or float(p.get("hp", 1.0)) > 0.34:
				dbg["ram_bad"] += 1
		var dl := (xf[parent[c]].basis.inverse() * d).normalized()
		node[c].transform = Transform3D(Basis(Quaternion(dir0, dl)), rest_local[c])
		var dr := (xf[parent[ro]].basis.inverse() * (-d)).normalized()
		node[ro].transform = Transform3D(Basis(Quaternion(-dir0, dr)), rest_local[ro])
		xf[c] = xf[parent[c]] * node[c].transform
		xf[ro] = xf[parent[ro]] * node[ro].transform
		dbg["ram_" + R["name"]] = len

# =============================================================================== lamps

func lamp_mode(state: Dictionary) -> StringName:
	if not state.get("alive", true): return &"dead"
	var a: StringName = state.get("action", &"idle")
	if a != &"idle" and a != &"stagger":
		return state.get("action_phase", &"windup")
	if a == &"stagger": return &"stagger"
	return &"hostile" if float(state.get("aim_weight", 0.0)) >= 0.5 else &"calm"

func _lamp_colour(mode: StringName, t: float, time: float, seed_i: int) -> Array:
	## The fleet's lamp language. Returns [colour, energy]. Same on every machine.
	var ph := float(seed_i % 13) * 0.21
	match mode:
		&"calm":      # amber, slow breathing: at work
			return [Color(1.0, 0.68, 0.15), 4.0 + 1.2 * sin(time * 2.2 + ph)]
		&"hostile":   # red, steady with a hard double blink every second: it has seen you
			var b := fposmod(time * 1.0 + ph, 1.0)
			var blink := 0.25 if (b < 0.07 or (b > 0.14 and b < 0.21)) else 1.0
			return [Color(1.0, 0.13, 0.08), 7.5 * blink]
		&"windup":    # red rising to white, strobing faster as the strike nears
			var f := lerpf(5.0, 16.0, t)
			var s := 0.55 + 0.45 * signf(sin(t * t * 40.0 + time * f))
			return [Color(1.0, 0.13, 0.08).lerp(Color(1.0, 0.92, 0.8), t * t), lerpf(7.0, 16.0, t) * s]
		&"active":    # white flash
			return [Color(1.0, 0.96, 0.9), 26.0 * (1.0 - 0.5 * t)]
		&"recover":   # dull red: spent, safe to punish
			return [Color(0.9, 0.12, 0.06), lerpf(2.0, 6.0, t)]
		&"stagger":   # broken flicker
			var n := sin(time * 53.0 + ph) * sin(time * 31.0)
			return [Color(1.0, 0.5, 0.1), 6.0 if n > 0.1 else 0.4]
	return [Color(0.0, 0.0, 0.0), 0.0]

func _lamps(state: Dictionary, _act: Dictionary, time: float, seed_i: int) -> void:
	var mode := lamp_mode(state)
	var ce := _lamp_colour(mode, float(state.get("action_t", 0.0)), time, seed_i)
	dbg["lamp_mode"] = mode
	for ln in lamps.keys():
		var L: Dictionary = lamps[ln]
		var col: Color = ce[0]; var en: float = ce[1]
		var g := group_of[L["i"]]
		var ps = (state.get("parts", {}) as Dictionary).get(g, null)
		if ps != null and float(ps.get("hp", 1.0)) < 0.5:
			var n := sin(time * 47.0 + float(L["i"])) * sin(time * 29.0)
			en *= 1.0 if n > -0.2 else 0.08
		en *= _lamp_gain(ln, mode, state, time)
		(L["mat"] as ShaderMaterial).set_shader_parameter("emission_color", col)
		(L["mat"] as ShaderMaterial).set_shader_parameter("emission_energy", en)
		(L["light"] as OmniLight3D).light_color = col
		(L["light"] as OmniLight3D).light_energy = en * 0.11

func _lamp_gain(_lamp: String, _mode: StringName, _state: Dictionary, _time: float) -> float:
	return 1.0

# =============================================================================== actions (per machine)

func _action_pose(_state: Dictionary) -> Dictionary:
	return {}

## Analytic overshoot-and-settle: 0 at t=0, settles on 1. Stretches to any duration.
static func snap(t: float, k := 7.0, w := 11.0) -> float:
	return 1.0 - exp(-k * t) * cos(w * t) * (1.0 - t)

static func ease_io(t: float) -> float:
	return t * t * (3.0 - 2.0 * t)

static func ease_out(t: float, p := 3.0) -> float:
	return 1.0 - pow(1.0 - t, p)

# =============================================================================== damage, debris, death

func part_state(parts: Dictionary, g: String) -> int:
	## 0 intact, 1 damaged, 2 detached
	var p = parts.get(g, null)
	if p == null: return 0
	if not p.get("attached", true): return 2
	return 1 if float(p.get("hp", 1.0)) < 0.67 else 0

func _apply_damage_state(parts: Dictionary, events: Array) -> void:
	var now := {}
	for g in rig["groups"].keys():
		var st := part_state(parts, g)
		var det: Array = rig["detach"].get(g, [])
		if st == 2: now[g] = true
		for pn in rig["groups"][g]:
			var i: int = idx[pn]
			var off: bool = st == 2 and det.has(pn)
			var mi = mesh_node[i]
			node[i].visible = not off
			if dmg_node[i] != null and mi != null:
				# the damaged variant replaces the intact skin
				(dmg_node[i] as Node3D).visible = st >= 1 and not off
				(mi as MeshInstance3D).set_layer_mask_value(1, st == 0)
	for e in events:
		if e.get("type", "") == "detach":
			var g: String = e.get("part", "")
			if rig["detach"].has(g):
				_spawn_debris(g, e.get("dir", Vector3.UP), float(e.get("force", 1.0)))
	_detached = now

func _box_for(nodes: Array) -> Array:
	## Collision boxes (local to nodes[0]) from the visible meshes of the given part nodes.
	var out: Array = []
	var base: Transform3D = (nodes[0] as Node3D).global_transform.affine_inverse()
	for n in nodes:
		var mi := n as MeshInstance3D
		if mi == null or mi.mesh == null: continue
		var bb := mi.mesh.get_aabb()
		var sh := BoxShape3D.new()
		sh.size = (bb.size * 0.86).max(Vector3(0.03, 0.03, 0.03))
		out.append([sh, base * mi.global_transform * Transform3D(Basis.IDENTITY, bb.get_center())])
	return out

func _make_rigid(part_names: Array, mass: float) -> RigidBody3D:
	var nodes: Array = []
	for pn in part_names: nodes.append(node[idx[pn]])
	var rb := RigidBody3D.new()
	rb.collision_layer = DEBRIS_LAYER; rb.collision_mask = WORLD_LAYER | DEBRIS_LAYER
	rb.mass = mass
	rb.angular_damp = 0.6; rb.linear_damp = 0.05
	var pm := PhysicsMaterial.new(); pm.friction = 0.9; pm.bounce = 0.12
	rb.physics_material_override = pm
	rb.continuous_cd = true
	get_tree().current_scene.add_child(rb)
	rb.global_transform = (nodes[0] as Node3D).global_transform
	for b in _box_for(nodes):
		var cs := CollisionShape3D.new(); cs.shape = b[0]; cs.transform = b[1]
		rb.add_child(cs)
	for n in nodes:
		var src := n as MeshInstance3D
		if src == null: continue
		var show: MeshInstance3D = src
		var di = dmg_node[idx[String(src.name)]] if idx.has(String(src.name)) else null
		if di != null: show = di
		var c := MeshInstance3D.new()
		c.mesh = show.mesh
		for s in show.mesh.get_surface_count():
			c.set_surface_override_material(s, show.get_surface_override_material(s))
		rb.add_child(c)
		c.global_transform = src.global_transform
	return rb

func _spawn_debris(g: String, dir: Vector3, force: float) -> void:
	var det: Array = rig["detach"][g]
	var solid: Array = []
	for pn in det:
		if not pn.begins_with("lamp_"): solid.append(pn)
	if solid.is_empty(): return
	var rb := _make_rigid(solid, maxf(8.0, cfg["mass"] * 0.06))
	var d := dir.normalized() if dir.length() > 0.01 else Vector3.UP
	rb.linear_velocity = (d + Vector3(0, 0.55, 0)) * (2.2 + force * 0.0012) + _last_vel
	rb.angular_velocity = Vector3(d.z, 0.4, -d.x) * (2.5 + force * 0.001)
	_debris.append(rb)
	spark.emit(rb.global_position, d)

func _present_dead(state: Dictionary, events: Array, cont: bool) -> void:
	if _dead: return
	_dead = true
	var dir := Vector3.ZERO; var force := 0.0; var have := false
	for e in events:
		if e.get("type", "") == "die":
			dir = e.get("dir", Vector3.ZERO); force = float(e.get("force", 0.0)); have = true
	for ln in lamps.keys():
		(lamps[ln]["mat"] as ShaderMaterial).set_shader_parameter("emission_energy", 0.0)
		(lamps[ln]["light"] as OmniLight3D).light_energy = 0.0
	if not (have or cont):
		_wreck_pose(state)
		return
	_collapse(dir, force)

func _wreck_pose(_state: Dictionary) -> void:
	## No history: show the settled wreck recorded by the machine yard, if there is one.
	var p := "res://machines/data/%s.wreck.json" % machine_id
	if not FileAccess.file_exists(p): return
	var w: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(p))
	for pn in w.keys():
		if not idx.has(pn): continue
		var a: Array = w[pn]
		var t := Transform3D(Basis(Quaternion(a[3], a[4], a[5], a[6])), Vector3(a[0], a[1], a[2]))
		node[idx[pn]].top_level = true
		node[idx[pn]].global_transform = global_transform * t

func _collapse(dir: Vector3, force: float) -> void:
	## Death: every link becomes a rigid body on limp hinges and gravity does the rest.
	_wreck = Node3D.new(); _wreck.name = "wreck"
	get_tree().current_scene.add_child(_wreck)
	var bodies := {}
	var owner_of := {}
	# group parts into rigid bodies: a part with a joint axis starts a new body, others ride their parent
	var roots: Array = []
	for i in names.size():
		if not node[i].is_visible_in_tree(): continue
		var d: Dictionary = rig["parts"][names[i]]
		var is_ram: bool = names[i].ends_with("_ram_cyl") or names[i].ends_with("_ram_rod")
		if parent[i] < 0 or (d["axis"] != null and not is_ram and not names[i].ends_with("_hip") and not names[i].ends_with("_shoulder")):
			roots.append(i); owner_of[i] = i
		else:
			owner_of[i] = owner_of.get(parent[i], parent[i])
	var members := {}
	for i in names.size():
		if not owner_of.has(i): continue
		var o: int = owner_of[i]
		if not members.has(o): members[o] = []
		members[o].append(names[i])
	for o in roots:
		var mem: Array = members[o]
		mem.erase(names[o]); mem.push_front(names[o])
		var share := 0.45 if o == body_i else 0.04
		var rb := _make_rigid(mem, maxf(6.0, cfg["mass"] * share))
		rb.reparent(_wreck)
		bodies[o] = rb
	for o in roots:
		if parent[o] < 0: continue
		var po: int = owner_of[parent[o]]
		var j := HingeJoint3D.new()
		_wreck.add_child(j)
		var ax: Vector3 = _v3(rig["parts"][names[o]]["axis"])
		var wax := (node[o].global_transform.basis * ax).normalized()
		var ref := wax.cross(Vector3.UP)
		if ref.length() < 0.1: ref = wax.cross(Vector3.RIGHT)
		ref = ref.normalized()
		j.global_transform = Transform3D(Basis(ref, wax.cross(ref).normalized(), wax).orthonormalized(), node[o].global_position)
		j.node_a = j.get_path_to(bodies[po]); j.node_b = j.get_path_to(bodies[o])
		j.exclude_nodes_from_collision = true
		var lim = rig["parts"][names[o]]["limits"]
		if lim != null:
			j.set_flag(HingeJoint3D.FLAG_USE_LIMIT, true)
			j.set_param(HingeJoint3D.PARAM_LIMIT_LOWER, deg_to_rad(float(lim[0]) - 25.0))
			j.set_param(HingeJoint3D.PARAM_LIMIT_UPPER, deg_to_rad(float(lim[1]) + 25.0))
	model.visible = false
	var d := dir.normalized() if dir.length() > 0.01 else Vector3.ZERO
	var core: RigidBody3D = bodies[body_i]
	core.linear_velocity = _last_vel + d * (0.6 + force * 0.0006)
	core.angular_velocity = Vector3(d.z, 0, -d.x) * (0.5 + force * 0.0005)

func wreck_bodies() -> Array:
	return _wreck.get_children().filter(func(n): return n is RigidBody3D) if _wreck != null else []

func debris_bodies() -> Array:
	return _debris

func _revive() -> void:
	_dead = false
	if _wreck != null:
		_wreck.queue_free(); _wreck = null
	model.visible = true
	for i in names.size():
		node[i].top_level = false

func clear_debris() -> void:
	for d in _debris:
		if is_instance_valid(d): d.queue_free()
	_debris.clear()

# =============================================================================== checks

func pose_hash() -> int:
	var h := 17
	for i in names.size():
		var t: Transform3D = node[i].transform
		var q := t.basis.get_rotation_quaternion()
		for v in [t.origin.x, t.origin.y, t.origin.z, q.x, q.y, q.z, q.w]:
			h = hash([h, int(round(v * 100000.0))])
	return h

func part_world(pn: String) -> Transform3D:
	return node[idx[pn]].global_transform

func marker_world(mn: String) -> Vector3:
	var m: Dictionary = rig["markers"][mn]
	var i: int = idx[m["parent"]]
	return node[i].global_transform * (_v3(m["pos"]) - pivot[i])
