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
	"stroke": 0.62,             # the stance stroke the legs are comfortable with (metres)
	"v_ref": 2.4,               # speed at which the cadence tops out
	"t_min": 0.72, "t_max": 1.25, "t_floor": 0.66,
	"stroke_max": 0.9, "stroke_turn": 0.56,
	"duty_walk": 0.72, "duty_trot": 0.50,
	"trot_speed": 1.7,          # speed at which the walk has fully become a trot
	"step_height": 0.20,
	"idle_tol": 0.07,           # a foot further than this from home takes a corrective step when idle
	"reach_soft": 0.97,         # fraction of full leg extension the planner may use
	"body_shift": 0.30,         # how far the body moves over its supporting feet
	"body_sag": 0.035,          # how far an unsupported corner drops
	"spring_w": 9.0,            # body spring natural frequency (rad/s)
	"spring_z": 0.62,           # body spring damping ratio (below 1: a little overshoot)
	"lean_accel": 0.012,        # radians of lean per m/s^2
	"head_w": 24.0,             # head servo stiffness (rad/s)
	"head_acc": 380.0,          # head servo torque limit (rad/s^2)
	"head_rate": 7.0,           # head servo top speed (rad/s)
	"lamp_spill": 0.09, "lamp_gain": 0.42,        # how much a lamp lights the machine around it
	"mass": 900.0,
}

# ---- rig
class Chain:
	## One limb: a yaw pin, then two links in a vertical plane, then an end part (foot or tool).
	var id: String; var group: String
	var h: int; var u: int; var l: int; var e: int
	var H: Vector3; var h0: Vector3; var n0: Vector3; var p1: Vector2
	var L1: float; var L2: float; var a1_0: float; var a2_0: float
	var lim_h: Vector2; var lim_u: Vector2; var lim_l: Vector2; var lim_t: Vector2
	var hi: float; var lo: float          # reach, from the second joint's limits
	var ch: int                           # first of four smoothing channels
	var th: float; var d1: float; var rel: float; var clamped: bool; var why := 0
	# leg
	var home: Vector3; var ank_h: float; var off_walk: float; var off_trot: float; var diag: Chain
	var plant: Vector3; var plant_yaw: float
	var swing: bool; var sw_t: float; var sw_dur := 0.3; var sw_y0: float; var limp_t := 9.0; var use_prev := 2; var sw_tv := Vector3.ZERO; var sw_hold := false
	var sw_from: Vector3; var sw_from_yaw: float; var sw_to: Vector3; var sw_to_yaw: float
	var done: bool; var pos: Vector3; var rpos: Vector3; var yaw: float
	var contact := true; var drag: bool; var gone: bool; var use := 2
	var act: bool; var act_from: Vector3; var landed: bool
	# arm
	var tip0: Vector3; var tool_len: float; var tool_a0: float

var rig := {}
var body_json := {}
var act_ticks := {}                 # action -> [windup, active, recover]
var names: Array[String] = []
var idx := {}
var node: Array[Node3D] = []
var dmg_node: Array = []            # MeshInstance3D or null
var mesh_node: Array = []
var parent: PackedInt32Array
var pivot: PackedVector3Array       # rest pivot in body space
var rest_local: PackedVector3Array  # rest origin relative to parent
var local_b: Array[Basis] = []
var xf: Array[Transform3D] = []     # root-space transform of each part this frame
var group_of: Array[String] = []
var legs: Array[Chain] = []
var arms: Array[Chain] = []
var rams: Array = []
var lamps := {}
var model: Node3D
var body_i := 0
var head_yaw_i := -1; var head_pitch_i := -1
var eye_off := Vector3.ZERO

# ---- history (secondary only)
var _has_hist := false
var _cont := false
var _dt := 1.0 / 60.0
var _last_time := -1e9
var _last_facing := 0.0
var _last_vel := Vector3.ZERO
var _clock := 0.0
var _was_moving := false
var _drop := 0.0; var _drop_v := 0.0
var _facing := 0.0
var _omega := 0.0
var _lim_v := 3.0; var _lim_w := 2.0   # the machine's own limits (data file), which bound every prediction
var _alpha := 0.0               # yaw acceleration, for planning steps into a turn
var _acc := Vector3.ZERO
var _spr_pos := Vector3.ZERO; var _spr_pos_v := Vector3.ZERO
var _spr_rot := Vector3.ZERO; var _spr_rot_v := Vector3.ZERO
var _kick := Vector3.ZERO; var _kick_v := Vector3.ZERO          # hit shove (settles to zero)
var _kick_r := Vector3.ZERO; var _kick_rv := Vector3.ZERO
var _kick_imp := Vector3.ZERO; var _kick_rimp := Vector3.ZERO   # impulse still to be delivered
var _head := Vector2.ZERO; var _head_v := Vector2.ZERO; var _head_tp := Vector2.ZERO
var _dead := false
var _wreck: Node3D
var _wreck_age := 0.0
var _wreck_still := 0.0
var _wreck_frozen := false
var _debris: Array = []
var _detached := {}
var _dmg_sig := -1
var _ix1: PackedFloat64Array; var _ix2: PackedFloat64Array; var _io: PackedFloat64Array; var _iv: PackedFloat64Array
var _sl: PackedFloat64Array
var _ch_body := 0

const INERT_L := 9.0               # how fast an absorbed jump is paid back (1/s)
const THR_ANG := 250.0 / 3600.0     # a change of more than this between frames is a jump (rad)
const THR_LIN := 50.0 / 3600.0      # (m)

# ---- per-frame outputs for the checks
var n_clamped := 0
var n_limit := 0
var n_ram_bad := 0
var limit_at := ""
var clamp_at := ""
var aim_err := -1.0
var aim_reachable := false
var lamp_mode_now: StringName = &"calm"
var _root_inv := Transform3D.IDENTITY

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
	body_json = JSON.parse_string(FileAccess.get_file_as_string("res://machines/%s/%s.body.json" % [machine_id, machine_id]))
	_lim_v = float(body_json["max_speed"]) * 1.1
	_lim_w = float(body_json["turn_rate"]) * 1.1
	for an in body_json["actions"].keys():
		var ad: Dictionary = body_json["actions"][an]
		act_ticks[StringName(an)] = [float(ad["windup_ticks"]), float(ad["active_ticks"]), float(ad["recover_ticks"])]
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
	_groups = rig["groups"].keys()
	var nch := 0
	for l in rig["legs"]:
		var L := _make_leg(l)
		L.ch = nch; nch += 4
		legs.append(L)
	for L in legs:
		for M in legs:
			if M != L and (M.home.x > 0.0) != (L.home.x > 0.0) and (M.home.z > 0.0) != (L.home.z > 0.0):
				L.diag = M
	for a in rig["arms"]:
		var A := _make_arm(a)
		A.ch = nch; nch += 4
		arms.append(A)
	_ch_body = nch; nch += 6
	_ix1.resize(nch); _ix2.resize(nch); _io.resize(nch); _iv.resize(nch)
	_sl.resize(8)
	for r in rig["rams"]:
		var c: int = idx[r["cyl"]]; var ro: int = idx[r["rod"]]
		rams.append({"cyl": c, "rod": ro, "dir0": (pivot[ro] - pivot[c]).normalized(), "dmin": r["dmin"], "dmax": r["dmax"], "group": r["group"], "name": r["cyl"]})
	for ln in rig["lamps"]:
		var mi: MeshInstance3D = node[idx[ln]]
		var m: ShaderMaterial = (mi.get_surface_override_material(0) as ShaderMaterial).duplicate()
		mi.set_surface_override_material(0, m)
		var light := OmniLight3D.new()
		light.omni_range = 3.0; light.light_energy = 0.0; light.shadow_enabled = false
		light.omni_attenuation = 1.8
		mi.add_child(light)
		lamps[ln] = {"mat": m, "light": light, "i": idx[ln]}
	if rig["head"] != null:
		head_yaw_i = idx[rig["head"]["yaw"]]; head_pitch_i = idx[rig["head"]["pitch"]]
		eye_off = _v3(rig["markers"][rig["head"]["eye"]]["pos"]) - pivot[head_pitch_i]
		_lim_hy = _lim(head_yaw_i); _lim_hp = _lim(head_pitch_i)

func _v3(a) -> Vector3:
	return Vector3(a[0], a[1], a[2])

func _chain(h: int, u: int, l: int, e: int) -> Chain:
	var C := Chain.new()
	C.h = h; C.u = u; C.l = l; C.e = e
	C.H = pivot[h]
	var h0 := (pivot[e] - C.H); h0.y = 0.0; C.h0 = h0.normalized()
	C.n0 = C.h0.cross(UP).normalized()
	C.p1 = _plane(pivot[u], C.H, C.h0)
	var k := _plane(pivot[l], C.H, C.h0); var a := _plane(pivot[e], C.H, C.h0)
	C.L1 = (k - C.p1).length(); C.L2 = (a - k).length()
	C.a1_0 = (k - C.p1).angle(); C.a2_0 = (a - k).angle()
	C.lim_h = _lim(h); C.lim_u = _lim(u); C.lim_l = _lim(l)
	# reach: the distance from the first joint to the end, at each end of the second joint's travel
	var m := deg_to_rad(0.6)
	var da := sqrt(C.L1 * C.L1 + C.L2 * C.L2 + 2.0 * C.L1 * C.L2 * cos(C.a2_0 - C.a1_0 + C.lim_l.x + m))
	var db := sqrt(C.L1 * C.L1 + C.L2 * C.L2 + 2.0 * C.L1 * C.L2 * cos(C.a2_0 - C.a1_0 + C.lim_l.y - m))
	C.hi = maxf(da, db); C.lo = minf(da, db)
	return C

func _lim(i: int) -> Vector2:
	var l = rig["parts"][names[i]]["limits"]
	return Vector2(deg_to_rad(l[0]), deg_to_rad(l[1])) if l != null else Vector2(-PI, PI)

func _plane(p: Vector3, H: Vector3, h0: Vector3) -> Vector2:
	return Vector2((p - H).dot(h0), p.y - H.y)

func _make_leg(l: Dictionary) -> Chain:
	var c := _chain(idx[l["hip"]], idx[l["upper"]], idx[l["lower"]], idx[l["foot"]])
	var sole := _v3(l["sole"])
	c.id = l["id"]; c.group = l["group"]
	c.ank_h = pivot[c.e].y - sole.y
	var home := sole; home.x *= cfg["stance_scale"]; home.z *= cfg["stance_scale"]; home.y = 0.0
	c.home = home
	# gait slot: lateral-sequence walk order and trot pairing, by quadrant
	var front := home.z > 0.0; var left := home.x > 0.0
	c.off_walk = fposmod((0.0 if left else 0.5) + (0.0 if front else 0.75), 1.0)
	c.off_trot = 0.0 if (front == left) else 0.5
	c.pos = home; c.rpos = home
	return c

func _make_arm(a: Dictionary) -> Chain:
	var c := _chain(idx[a["shoulder"]], idx[a["upper"]], idx[a["fore"]], idx[a["tool"]])
	c.id = a["id"]; c.group = a["group"]
	c.tip0 = _v3(a["tip"])
	var t := _plane(c.tip0, c.H, c.h0) - _plane(pivot[c.e], c.H, c.h0)
	c.tool_len = t.length(); c.tool_a0 = t.angle()
	c.lim_t = _lim(c.e)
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
	var rb := Basis(UP, facing)
	global_transform = Transform3D(rb, pos)
	_root_inv = global_transform.affine_inverse()
	n_clamped = 0; n_limit = 0; n_ram_bad = 0; aim_err = -1.0; aim_reachable = false

	# ---- history bookkeeping
	var cont := _has_hist and absf((time - _last_time) - delta) < 0.02 and delta > 0.0 and delta < 0.2
	_cont = cont; _dt = delta
	if not cont:
		_reset_history(state)
	else:
		var w := wrapf(facing - _last_facing, -PI, PI) / delta
		var o_prev := _omega
		_omega = lerpf(_omega, w, 1.0 - exp(-delta * 14.0))
		_alpha = lerpf(_alpha, (_omega - o_prev) / delta, 1.0 - exp(-delta * 8.0))
		var a := (vel - _last_vel) / delta
		_acc = _acc.lerp(a, 1.0 - exp(-delta * 8.0))
	_last_time = time; _last_facing = facing; _last_vel = vel; _has_hist = true

	_apply_damage_state(parts, events)

	if not alive:
		_present_dead(state, events, cont, delta)
		return
	if _dead:
		_revive()

	var v_loc := rb.inverse() * vel
	v_loc.y = 0.0
	var act: Dictionary = _action_pose(state)

	# ---- hits shove the body (delivered over a few frames, the way a heavy frame takes a blow)
	for e in events:
		if e.get("type", "") == "hit":
			var d: Vector3 = rb.inverse() * (e.get("dir", Vector3.ZERO) as Vector3)
			var f: float = float(e.get("force", 1.0)) / maxf(cfg["mass"], 1.0)
			_kick_imp += Vector3(d.x, 0, d.z) * f * 0.36
			_kick_rimp += Vector3(d.z, 0, -d.x) * f * 0.22
			spark.emit(e.get("pos", pos), -(e.get("dir", Vector3.FORWARD) as Vector3))

	for L in legs:
		L.use = _leg_usable(L, parts)
	_gait(delta, cont, v_loc, act)
	var B := _body_transform(delta, cont, act, time, seed_i)

	for i in names.size():
		local_b[i] = Basis.IDENTITY
	var Binv := B.affine_inverse()
	for L in legs:
		_solve_leg(L, Binv)
	_solve_arms(state, Binv, act, parts, time, seed_i)
	_solve_head(state, Binv, delta, cont, act, time, seed_i)
	_extra_pose(state, act, delta)
	_flush(B)
	_solve_rams(parts)
	_lamps(state, act, time, seed_i)

func _extra_pose(_state: Dictionary, _act: Dictionary, _delta: float) -> void:
	pass

func _reset_history(state: Dictionary) -> void:
	_omega = 0.0; _alpha = 0.0; _acc = Vector3.ZERO
	_spr_pos_v = Vector3.ZERO; _spr_rot_v = Vector3.ZERO
	_kick = Vector3.ZERO; _kick_v = Vector3.ZERO; _kick_r = Vector3.ZERO; _kick_rv = Vector3.ZERO
	_kick_imp = Vector3.ZERO; _kick_rimp = Vector3.ZERO
	_head_v = Vector2.ZERO
	var vel: Vector3 = state.get("vel", Vector3.ZERO)
	var sp := Vector2(vel.x, vel.z).length()
	var T := _cycle_time(sp)
	_clock = fposmod(float(state.get("time", 0.0)) / T, 1.0)
	_has_hist = false
	_was_moving = sp > 0.06

## A value that follows its target at a limited rate, eased at both ends. No history: the target itself.
func _slew(i: int, target: float, rate: float) -> float:
	if not _cont: _sl[i] = target
	else: _sl[i] = move_toward(_sl[i], target, rate * _dt)
	var x := _sl[i]
	return x * x * (3.0 - 2.0 * x)

## Passes a value through unchanged while it moves smoothly. When it jumps (a state changed in one tick)
## the jump is absorbed and paid back over a few tenths of a second, so nothing ever snaps. With no
## history, or once paid back, the output is the input: the same pose either way.
func _inert(ch: int, x: float, thr: float, exact := false) -> float:
	if not _cont:
		_ix1[ch] = x; _ix2[ch] = x; _io[ch] = 0.0; _iv[ch] = 0.0
		return x
	var x1 := _ix1[ch]
	var vel := x1 - _ix2[ch]
	var o := _io[ch]; var ov := _iv[ch]
	if exact:
		o = 0.0; ov = 0.0
	else:
		var jump := x - (x1 + vel)
		if absf(jump) > thr:
			o -= jump
			x1 = x - vel
		if o != 0.0 or ov != 0.0:
			ov += (-INERT_L * INERT_L * o - 2.0 * INERT_L * ov) * _dt
			o += ov * _dt
			if absf(o) < 1e-6 and absf(ov) < 1e-5: o = 0.0; ov = 0.0
	_ix2[ch] = x1; _ix1[ch] = x; _io[ch] = o; _iv[ch] = ov
	return x + o

# =============================================================================== gait

func _cycle_time(speed: float) -> float:
	if speed < 0.02:
		return cfg["t_max"]
	# cadence rises with speed: long slow cycles at a creep, quick ones flat out
	return lerpf(cfg["t_max"], cfg["t_min"], clampf(speed / cfg["v_ref"], 0.0, 1.0))

func _gait_mix(speed: float) -> float:
	return smoothstep(0.55 * cfg["trot_speed"], cfg["trot_speed"], speed)

func _duty(speed: float) -> float:
	return lerpf(cfg["duty_walk"], cfg["duty_trot"], _gait_mix(speed))

func _leg_usable(L: Chain, parts: Dictionary) -> int:
	## 2 = bears weight, 1 = attached but limp (drags), 0 = gone
	var p = parts.get(L.group, null)
	if p == null: return 2
	if not p.get("attached", true): return 0
	return 2 if float(p.get("hp", 1.0)) > 0.34 else 1

func _gait(delta: float, cont: bool, v_loc: Vector3, act: Dictionary) -> void:
	var root := global_transform
	# the gait is set by the fastest the ground moves under any foot (turning on the spot is hard work too)
	var eff := 0.0
	var plan := 0.0                 # the same, a third of a second from now: the gait is chosen for where the speed is going
	var om := Vector3(0, _omega, 0)
	var a_loc := global_transform.basis.inverse() * _acc
	a_loc.y = 0.0
	var v_pl := (v_loc + a_loc * 0.35).limit_length(maxf(_lim_v, v_loc.length()))
	if v_pl.dot(v_loc) < 0.0: v_pl = Vector3.ZERO
	var w_cap := maxf(_lim_w, absf(_omega))
	var o_pl := clampf(_omega + _alpha * 0.35, -w_cap, w_cap)
	if o_pl * _omega < 0.0: o_pl = 0.0
	var o_cd := clampf(_omega + _alpha * 0.6, -w_cap, w_cap)
	if o_cd * _omega < 0.0: o_cd = 0.0
	var v_cd := (v_loc + a_loc * 0.6).limit_length(maxf(_lim_v, v_loc.length()))
	if v_cd.dot(v_loc) < 0.0: v_cd = Vector3.ZERO
	var cad := 0.0
	for L in legs:
		var oc := om.cross(L.home)
		eff = maxf(eff, (v_loc + oc).length())
		plan = maxf(plan, (v_pl + Vector3(0, o_pl, 0).cross(L.home)).length())
		cad = maxf(cad, (v_cd + Vector3(0, o_cd, 0).cross(L.home)).length())
	plan = maxf(plan, eff)
	cad = maxf(minf(cad, cfg["v_ref"]), plan)
	# cadence looks further ahead still: a machine told to go picks its feet up quickly from the first step
	var T := _cycle_time(cad)
	var duty := _duty(plan)
	var mix := _gait_mix(plan)
	var n_live := 0
	for L in legs:
		if L.use == 2: n_live += 1
	var tripod := n_live < legs.size()
	if tripod:
		duty = 0.72; mix = 0.0
	# no leg is asked for a longer stroke than it can make: when the ground runs fast under the feet, above all in a
	# turn (which sweeps the feet sideways under the body), the machine takes quicker, shorter steps
	var r_max := 0.0
	for L in legs: r_max = maxf(r_max, Vector2(L.home.x, L.home.z).length())
	var rot_part := clampf(absf(o_pl) * r_max / maxf(plan, 0.05), 0.0, 1.0)
	var budget: float = lerpf(cfg["stroke_max"], cfg["stroke_turn"], rot_part)
	if tripod: budget = minf(budget, cfg["stroke"])
	T = minf(T, budget / maxf(plan * duty, 0.01))
	T = clampf(T, 1.12 if tripod else cfg["t_floor"], cfg["t_max"])
	var moving := eff > 0.06
	if not moving and not tripod:
		# squaring up after a stop: the diagonal pairs step in two unhurried beats
		duty = 0.5; mix = 1.0; T = 0.84
	var swing_frac := 1.0 - duty
	if cont and moving and not _was_moving:
		_clock = 0.0                # setting off: the first pair lifts now, not when its turn comes round
		for L in legs: L.done = false
	_was_moving = moving
	var tol_p: float = cfg["idle_tol"] if moving else 0.004
	var tol_y := 0.22 if moving else 0.006
	var fo: Dictionary = act.get("feet", {})
	# does any foot need to move? (keeps the clock running while idle only until the stance is tidy)
	var untidy := false
	if cont and not moving:
		for L in legs:
			if L.use != 2: continue
			var e0: Vector3 = L.plant - root * L.home; e0.y = 0.0
			if L.swing or e0.length() > tol_p or absf(wrapf(L.plant_yaw - _facing, -PI, PI)) > tol_y:
				untidy = true
	if cont and (moving or untidy):
		_clock = fposmod(_clock + delta / T, 1.0)
	var k := 0
	var stride: float = maxf(cfg["stroke"], eff * duty * T)
	var n_stance := 0
	for L in legs:
		if L.use == 2 and not L.swing and not L.act: n_stance += 1
	for L in legs:
		var home := L.home
		L.drag = false; L.gone = false
		if L.use == 0:
			L.contact = false; L.swing = false; L.gone = true; L.act = false; L.use_prev = 0
			continue
		if L.use == 1 and not (cont and L.swing and L.use_prev == 2):
			# (a leg hit in mid-step finishes that step before it goes slack)
			# limp: the foot drags behind its home, never bears weight
			var want_d: Vector3 = root * (home - Vector3(v_loc.x, 0, v_loc.z).limit_length(1.0) * 0.28)
			if not cont:
				L.plant = want_d; L.limp_t = 9.0
			else:
				# the leg goes slack over a moment; it does not snap to a drag
				if L.contact and not L.swing and L.limp_t > 8.0 and L.use_prev == 2: L.limp_t = 0.0
				L.limp_t += delta
				L.plant = L.plant.lerp(want_d, 1.0 - exp(-delta * 3.2 * smoothstep(0.0, 0.6, L.limp_t)))
			L.plant.y = 0.0
			L.plant_yaw = lerp_angle(L.plant_yaw, _facing, 1.0 - exp(-delta * 2.0)) if cont else _facing
			L.pos = L.plant; L.yaw = L.plant_yaw; L.contact = true; L.drag = true; L.swing = false; L.act = false
			L.rpos = _root_inv * L.pos; L.use_prev = 1
			k += 1; continue
		L.use_prev = 2
		var off: float
		if tripod:
			off = float(k) / maxf(1.0, float(n_live))
		else:
			off = lerp_angle(L.off_walk * TAU, L.off_trot * TAU, mix) / TAU
		k += 1
		var phi := fposmod(_clock + off, 1.0)
		# an action may take a foot over (a stomp lifts and slams feet itself)
		if fo.has(L.id) and float(fo[L.id]["w"]) > 0.0:
			var o: Dictionary = fo[L.id]
			var w: float = o["w"]
			if not L.act or not cont:
				L.act_from = L.pos if cont else root * home
				L.act = true
			var tgt: Vector3 = root * (o["pos"] as Vector3)
			L.pos = L.act_from.lerp(tgt, w)
			L.yaw = L.plant_yaw if cont else _facing
			L.plant_yaw = L.yaw
			L.contact = w >= 1.0 and L.pos.y < 0.002
			L.swing = false; L.done = true
			L.plant = Vector3(L.pos.x, 0.0, L.pos.z)
			var land: bool = o.get("land", false)
			if land and not L.landed:
				footfall.emit(L.pos, cfg["mass"] * 1.6)
			L.landed = land
			L.rpos = _root_inv * L.pos
			continue
		if L.act:
			# released by the action: if the foot is in the air, it steps down from where it is
			L.act = false; L.landed = false
			if L.pos.y > 0.002:
				L.swing = true; L.sw_t = 0.0; L.sw_dur = 0.3; L.sw_y0 = L.pos.y
				L.sw_from = Vector3(L.pos.x, 0.0, L.pos.z); L.sw_from_yaw = L.yaw
				L.sw_to = root * home; L.sw_to_yaw = _facing; L.sw_hold = true
		# velocity of the ground under this foot, in root space
		var gv := v_loc + om.cross(home)
		var stroke := gv * duty * T
		stroke = stroke.limit_length(stride * 1.2)
		if not cont:
			# stateless seed: where a steadily walking machine would have this foot at this phase
			L.sw_y0 = 0.0
			if moving and phi < swing_frac:
				L.swing = true; L.sw_t = phi / swing_frac; L.sw_dur = swing_frac * T
				# lifted behind where the machine then was, landing ahead of where it will be
				var el_s: float = L.sw_t * L.sw_dur
				var rm_s: float = L.sw_dur - el_s
				var past := Transform3D(Basis(UP, _facing - _omega * el_s), root.origin - root.basis * (v_loc * el_s))
				var fut0 := Transform3D(Basis(UP, _facing + _omega * rm_s), root.origin + root.basis * (v_loc * rm_s))
				L.sw_from = past * (home - stroke * 0.5); L.sw_from_yaw = _facing - _omega * el_s
				L.sw_to = fut0 * (home + stroke * 0.5); L.sw_to_yaw = _facing + _omega * rm_s
				L.done = true
			else:
				var sig := (phi - swing_frac) / duty if moving else 0.5
				L.swing = false
				L.plant = root * (home + stroke * (0.5 - sig)); L.plant_yaw = _facing
		else:
			if phi >= swing_frac: L.done = false
			var e: Vector3 = L.plant - root * home; e.y = 0.0
			var el := e.length()
			if not L.swing:
				var blocked := false
				for M in legs:
					if M != L and M.swing and (tripod or M != L.diag): blocked = true
				var yaw_e := absf(wrapf(L.plant_yaw - _facing, -PI, PI))
				# a leg dragged near the end of its travel steps now, whatever the gait says, as long as two feet stay down
				var hd := L.rpos - L.H
				var strain := absf(atan2(L.h0.z * hd.x - L.h0.x * hd.z, L.h0.x * hd.x + L.h0.z * hd.z)) / L.lim_h.y
				var urgent: bool = el > maxf(0.25, eff * duty * T * 0.5 + 0.16) or yaw_e > 0.7 or strain > 0.78
				if not blocked or (urgent and n_stance >= 3):
					var need: bool = moving or el > tol_p or yaw_e > tol_y
					var window: bool = phi < swing_frac and not L.done
					if (window and need) or urgent:
						n_stance -= 1
						L.swing = true; L.sw_t = 0.0; L.done = true; L.sw_y0 = 0.0; L.sw_hold = false
						# a swing is never so hurried that the foot is thrown: its time grows with the ground it must cover
						var d_est: float = el + stride * 0.5 + plan * 0.3
						# ...but never longer than its turn in the cycle, and a late foot makes up a little time, so that
						# lateness dies away instead of being handed from pair to pair
						var sched: float = swing_frac * T
						var d_min: float = maxf(0.31, minf(sqrt(5.77 * d_est / 72.0), sched * 0.94))
						L.sw_dur = maxf(d_min, (swing_frac - phi) * T) if window else maxf(d_min, minf(sched * 0.8, 0.4))
						L.sw_from = L.plant; L.sw_from_yaw = L.plant_yaw
						L.sw_to = L.plant; L.sw_to_yaw = L.plant_yaw
			if L.swing:
				L.sw_t += delta / L.sw_dur
				if L.sw_t < 0.8 and not L.sw_hold:
					# keep re-planning the landing until late in the swing
					var rem: float = (1.0 - L.sw_t) * L.sw_dur
					# where the machine will be when this foot lands, and how fast it will be going by then
					var fut := Transform3D(Basis(UP, _facing + _omega * rem + _alpha * (0.5 * rem * rem)), root.origin + root.basis * (v_loc * rem + a_loc * (0.5 * rem * rem)))
					var v_f := (v_loc + a_loc * (rem + 0.3 * duty * T)).limit_length(maxf(_lim_v, v_loc.length()))
					if v_f.dot(v_loc) < 0.0: v_f = Vector3.ZERO
					var o_f := _omega + _alpha * (rem + 0.3 * duty * T)
					if o_f * _omega < 0.0: o_f = 0.0
					o_f = clampf(o_f, -w_cap, w_cap)
					var st_f := ((v_f + Vector3(0, o_f, 0).cross(home)) * duty * T).limit_length(stride * 1.2)
					var to_new: Vector3 = fut * (home + (st_f * 0.5 if moving else Vector3.ZERO))
					var g := 1.0 if L.sw_t < 0.5 else 1.0 - smoothstep(0.5, 0.8, L.sw_t)
					if L.sw_t > delta / L.sw_dur * 1.5:
						# the landing spot follows the plan, but only as fast as a plan can honestly change
						L.sw_tv += ((to_new - L.sw_to) * (400.0 * g) - L.sw_tv * 40.0) * delta
						L.sw_to += L.sw_tv * delta
					else:
						L.sw_to = to_new; L.sw_tv = Vector3.ZERO
					L.sw_to_yaw = lerp_angle(L.sw_to_yaw, _facing + _omega * rem, g)
				elif L.sw_t < 1.0:
					L.sw_tv -= L.sw_tv * minf(1.0, 40.0 * delta)
					L.sw_to += L.sw_tv * delta
				if L.sw_t >= 1.0:
					L.swing = false
					L.plant = L.sw_to; L.plant.y = 0.0; L.plant_yaw = L.sw_to_yaw
					footfall.emit(L.plant, cfg["mass"] / maxf(1.0, float(n_live) - 1.0))
		if L.swing:
			var t: float = clampf(L.sw_t, 0.0, 1.0)
			var s := t * t * t * (t * (6.0 * t - 15.0) + 10.0)          # travel: eased both ends
			var p: Vector3 = L.sw_from.lerp(L.sw_to, s)
			var wt := 1.12 * t / (1.12 * t + (1.0 - t))                 # peak a little early: lift, carry, long soft landing
			var q := wt * (1.0 - wt)
			var dd: float = (L.sw_to - L.sw_from).length()
			var quick: float = clampf(L.sw_dur * L.sw_dur / 0.1156, 0.45, 1.0)      # a hurried step is a low step
			p.y = 64.0 * q * q * q * cfg["step_height"] * quick * clampf(dd / (stride * 0.6), 0.12, 1.0) + L.sw_y0 * (1.0 - s)
			L.pos = p
			L.yaw = lerp_angle(L.sw_from_yaw, L.sw_to_yaw, s)
			L.contact = false
		else:
			L.pos = L.plant; L.yaw = L.plant_yaw; L.contact = true
		L.rpos = _root_inv * L.pos

# =============================================================================== body

func _body_transform(delta: float, cont: bool, act: Dictionary, time: float, seed_i: int) -> Transform3D:
	var shift := Vector3.ZERO
	var sup := 0
	var sag := Vector2.ZERO
	var c_foot := Vector3.ZERO; var all := Vector3.ZERO
	var sh: float = cfg["step_height"]
	for L in legs:
		var home := L.home
		all += home
		if L.gone:
			sag += Vector2(home.x, home.z).normalized()
		elif L.contact and not L.drag:
			sup += 1
			c_foot += Vector3(L.rpos.x, 0, L.rpos.z)
		else:
			var lift := 1.0 if L.drag else clampf(L.rpos.y / maxf(sh, 0.01), 0.0, 1.0)
			sag += Vector2(home.x, home.z).normalized() * lift
	if sup > 0:
		# the body moves over the centre of its supporting feet
		shift = ((c_foot / sup) - all / legs.size()) * cfg["body_shift"]
	var bs: float = cfg["body_sag"]
	var t_pos := Vector3(shift.x, -sag.length() * bs * 0.6, shift.z)
	# an unsupported corner drops: roll about Z for x, pitch about X for z
	var t_rot := Vector3(sag.y * bs * 1.1, 0.0, -sag.x * bs * 1.1)
	# lean into acceleration and into turns
	var gb := global_transform.basis
	t_rot.x += clampf(_acc.dot(gb.z) * cfg["lean_accel"], -0.09, 0.09)
	t_rot.z += clampf(-_acc.dot(gb.x) * cfg["lean_accel"], -0.09, 0.09)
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
		var give := 1.0 - exp(-delta * 16.0)
		_kick_v += _kick_imp * give; _kick_imp -= _kick_imp * give
		_kick_rv += _kick_rimp * give; _kick_rimp -= _kick_rimp * give
		var kw := 7.0; var kz := 0.42
		_kick_v += (-_kick * kw * kw - _kick_v * 2.0 * kz * kw) * delta
		_kick += _kick_v * delta
		_kick_rv += (-_kick_r * kw * kw - _kick_rv * 2.0 * kz * kw) * delta
		_kick_r += _kick_rv * delta
	var ap: Vector3 = act.get("body_pos", Vector3.ZERO)
	var ar: Vector3 = act.get("body_rot", Vector3.ZERO)
	var c0 := _ch_body
	ap = Vector3(_inert(c0, ap.x, THR_LIN), _inert(c0 + 1, ap.y, THR_LIN), _inert(c0 + 2, ap.z, THR_LIN))
	ar = Vector3(_inert(c0 + 3, ar.x, THR_ANG), _inert(c0 + 4, ar.y, THR_ANG), _inert(c0 + 5, ar.z, THR_ANG))
	var p: Vector3 = _spr_pos + _kick + ap
	var r: Vector3 = _spr_rot + _kick_r + ar
	var b := Basis(UP, r.y) * Basis(Vector3.RIGHT, r.x) * Basis(Vector3.BACK, r.z)
	# rotate about a point at hip height so the feet stay put
	var c := Vector3(0, legs[0].H.y if not legs.is_empty() else 0.5, 0)
	var B := Transform3D(b, p + c - b * c)
	# the body sits down as far as its most stretched leg needs: no leg is ever asked to over-reach
	var Binv := B.affine_inverse()
	var drop := 0.0
	for L in legs:
		if L.gone: continue
		var a := Binv * (L.rpos + Vector3(0, L.ank_h, 0)) - L.H
		var tx := sqrt(a.x * a.x + a.z * a.z) - L.p1.x
		var ty := a.y - L.p1.y
		var hi := L.hi * 0.992
		if tx * tx + ty * ty > hi * hi and ty < 0.0:
			var need := (-sqrt(hi * hi - tx * tx) - ty) if absf(tx) < hi else 0.3
			if need > drop: drop = need
	drop = minf(drop, 0.3) * 1.01
	if not cont:
		_drop = drop; _drop_v = 0.0
	else:
		_drop_v += ((drop - _drop) * 256.0 - _drop_v * 32.0) * delta
		_drop += _drop_v * delta
	B.origin.y -= _drop
	return B

# =============================================================================== inverse kinematics

func _solve_chain(C: Chain, target: Vector3) -> void:
	## Yaw about the vertical pin, then an analytic two-link solve in the limb's plane, bend held on the
	## rest side. Every joint stays inside its limits by construction; an unreachable target sets 'clamped'.
	var d := target - C.H
	var h0 := C.h0
	var r := sqrt(d.x * d.x + d.z * d.z)
	var th := 0.0
	var clamped := false
	var why := 0
	if r > 1e-4:
		th = atan2(h0.z * d.x - h0.x * d.z, h0.x * d.x + h0.z * d.z)
	if th < C.lim_h.x or th > C.lim_h.y:
		th = clampf(th, C.lim_h.x, C.lim_h.y); clamped = true; why |= 1
		var cs := cos(th); var sn := sin(th)
		r = maxf(0.05, d.x * (h0.x * cs + h0.z * sn) + d.z * (h0.z * cs - h0.x * sn))
	var tx := r - C.p1.x; var ty := d.y - C.p1.y
	var dist := sqrt(tx * tx + ty * ty)
	var g := atan2(ty, tx)
	if dist > C.hi: dist = C.hi; clamped = true; why |= 2
	elif dist < C.lo: dist = C.lo; clamped = true; why |= 4
	var L1 := C.L1; var L2 := C.L2
	var a1 := g + acos(clampf((L1 * L1 + dist * dist - L2 * L2) / (2.0 * L1 * dist), -1.0, 1.0))
	var d1 := wrapf(a1 - C.a1_0, -PI, PI)
	var a2: float
	if d1 < C.lim_u.x or d1 > C.lim_u.y:
		d1 = clampf(d1, C.lim_u.x, C.lim_u.y); clamped = true; why |= 8
		a1 = C.a1_0 + d1
		a2 = atan2(ty - L1 * sin(a1), tx - L1 * cos(a1))       # the second link still points at the target
	else:
		a2 = atan2(dist * sin(g) - L1 * sin(a1), dist * cos(g) - L1 * cos(a1))
	var rel := wrapf(a2 - C.a2_0 - d1, -PI, PI)
	if rel < C.lim_l.x or rel > C.lim_l.y:
		rel = clampf(rel, C.lim_l.x, C.lim_l.y); clamped = true; why |= 16
	C.th = th; C.d1 = d1; C.rel = rel; C.clamped = clamped; C.why = why

func _check_limits(C: Chain, th: float, d1: float, rel: float) -> void:
	if d1 < C.lim_u.x - 0.002 or d1 > C.lim_u.y + 0.002 or rel < C.lim_l.x - 0.002 or rel > C.lim_l.y + 0.002 or th < C.lim_h.x - 0.002 or th > C.lim_h.y + 0.002:
		n_limit += 1
		limit_at = "%s th=%.0f d1=%.0f rel=%.0f" % [names[C.u], rad_to_deg(th), rad_to_deg(d1), rad_to_deg(rel)]

func _solve_leg(L: Chain, Binv: Transform3D) -> void:
	var th: float; var d1: float; var rel: float
	var c := L.ch
	if L.gone:
		# stump: the upper link hangs
		th = _inert(c, 0.0, THR_ANG); d1 = _inert(c + 1, deg_to_rad(-38.0), THR_ANG); rel = _inert(c + 2, 0.0, THR_ANG)
		local_b[L.h] = Basis(UP, th); local_b[L.u] = Basis(L.n0, d1)
		return
	_solve_chain(L, Binv * (L.rpos + Vector3(0, L.ank_h, 0)))
	if L.clamped and L.use == 2:
		n_clamped += 1; clamp_at = "%s why=%d swing=%s act=%s rpos=%s to=%s t=%.2f dur=%.2f" % [L.id, L.why, L.swing, L.act, L.rpos, _root_inv * L.sw_to, L.sw_t, L.sw_dur]
	var exact := L.use == 2
	var thr := THR_ANG
	th = _inert(c, L.th, thr, exact); d1 = _inert(c + 1, L.d1, thr, exact); rel = _inert(c + 2, L.rel, thr, exact)
	if not exact:
		th = clampf(th, L.lim_h.x, L.lim_h.y); d1 = clampf(d1, L.lim_u.x, L.lim_u.y); rel = clampf(rel, L.lim_l.x, L.lim_l.y)
	_check_limits(L, th, d1, rel)
	var hb := Basis(UP, th); var ub := Basis(L.n0, d1); var lb := Basis(L.n0, rel)
	local_b[L.h] = hb; local_b[L.u] = ub; local_b[L.l] = lb
	# the foot stays flat on the ground whatever the body does
	local_b[L.e] = (hb * ub * lb).inverse() * (Binv.basis * Basis(UP, wrapf(L.yaw - _facing, -PI, PI)))

## Joint angles (yaw, upper, elbow, tool; radians from rest) that put the tool tip at 'tip' (body space)
## with the tool pitched 'pitch' above the horizontal. Always inside the limits.
func arm_ik(A: Chain, tip: Vector3, pitch: float) -> Vector4:
	var dh := tip - A.H; dh.y = 0.0
	var hd := dh.normalized() if dh.length() > 1e-4 else A.h0
	_solve_chain(A, tip - (hd * cos(pitch) + UP * sin(pitch)) * A.tool_len)
	if A.clamped:
		n_clamped += 1; clamp_at = "arm_%s why=%d" % [A.id, A.why]
	return Vector4(A.th, A.d1, A.rel, clampf((pitch - A.tool_a0) - (A.d1 + A.rel), A.lim_t.x, A.lim_t.y))

func arm_deg(th: float, d1: float, rel: float, tool: float) -> Vector4:
	return Vector4(deg_to_rad(th), deg_to_rad(d1), deg_to_rad(rel), deg_to_rad(tool))

func _pose_arm(A: Chain, j: Vector4) -> void:
	var c := A.ch
	var th := clampf(_inert(c, j.x, THR_ANG), A.lim_h.x, A.lim_h.y)
	var d1 := clampf(_inert(c + 1, j.y, THR_ANG), A.lim_u.x, A.lim_u.y)
	var rel := clampf(_inert(c + 2, j.z, THR_ANG), A.lim_l.x, A.lim_l.y)
	var tl := clampf(_inert(c + 3, j.w, THR_ANG), A.lim_t.x, A.lim_t.y)
	_check_limits(A, th, d1, rel)
	local_b[A.h] = Basis(UP, th); local_b[A.u] = Basis(A.n0, d1); local_b[A.l] = Basis(A.n0, rel); local_b[A.e] = Basis(A.n0, tl)

func _solve_arms(_state: Dictionary, _Binv: Transform3D, _act: Dictionary, _parts: Dictionary, _time: float, _seed: int) -> void:
	pass

func _solve_head(state: Dictionary, Binv: Transform3D, delta: float, cont: bool, act: Dictionary, time: float, seed_i: int) -> void:
	if head_yaw_i < 0: return
	var aw: float = clampf(state.get("aim_weight", 0.0), 0.0, 1.0)
	var want := Vector2.ZERO
	if aw > 0.0:
		var a: Vector3 = (Binv * (_root_inv * (state.get("aim", Vector3.ZERO) as Vector3))) - pivot[head_pitch_i]
		var rh := maxf(0.2, sqrt(a.x * a.x + a.z * a.z))
		# the lens sits off the pivot: turn so that the lens axis, not the pivot axis, passes through the aim point
		want = Vector2(atan2(a.x, a.z) - asin(clampf(eye_off.x / rh, -1.0, 1.0)), atan2(a.y - eye_off.y, rh))
	# calm: a slow survey, glance to glance (a pure function of time and seed, so it needs no history)
	var ph := float(seed_i % 31)
	var st := time / 1.7 + ph
	var slot := floorf(st)
	var idle := _glance(slot - 1.0, ph).lerp(_glance(slot, ph), sm(0.0, 0.3, st - slot))
	var hw := smoothstep(0.0, 0.7, aw)
	var ly := _lim_hy; var lp := _lim_hp
	var tgt := Vector2(clampf(want.x, ly.x, ly.y), clampf(want.y, lp.x, lp.y))
	if not cont:
		_head = tgt if hw > 0.0 else idle
		_head_v = Vector2.ZERO
	elif hw <= 0.0:
		# not aiming: the servo just rides along with the survey so that it starts from the right place
		_head_v = (idle - _head) / delta
		_head = idle
	else:
		# aiming: a servo with a rate and a torque limit; it leads a moving target so that it tracks without lag
		var tv := (tgt - _head_tp) / delta
		if tv.length() > 6.0: tv = Vector2.ZERO
		var w: float = cfg["head_w"]
		var acc := (tgt - _head) * w * w + (tv - _head_v) * 2.0 * 0.9 * w
		acc = acc.limit_length(cfg["head_acc"])
		_head_v = (_head_v + acc * delta).limit_length(cfg["head_rate"])
		_head += _head_v * delta
	_head_tp = tgt
	var hp_state = (state.get("parts", {}) as Dictionary).get("head", null)
	var out := idle.lerp(_head, hw) + (act.get("head", Vector2.ZERO) as Vector2) * (1.0 - hw)
	out.x = clampf(out.x, ly.x, ly.y); out.y = clampf(out.y, lp.x, lp.y)
	if hp_state != null and float(hp_state.get("hp", 1.0)) < 0.5:
		# a damaged head hunts: its aim wanders
		out += Vector2(sin(time * 7.3 + ph), sin(time * 5.1)) * 0.22 * (1.0 - float(hp_state.get("hp", 1.0)) * 2.0)
	local_b[head_yaw_i] = Basis(UP, out.x)
	local_b[head_pitch_i] = Basis(Vector3.RIGHT, -out.y)
	if aw >= 0.999:
		aim_err = rad_to_deg(Vector2(wrapf(want.x - out.x, -PI, PI), want.y - out.y).length())
		aim_reachable = want.x >= ly.x and want.x <= ly.y and want.y >= lp.x and want.y <= lp.y

func _glance(slot: float, ph: float) -> Vector2:
	var h1 := sin(slot * 12.9898 + ph * 78.233) * 43758.5453; h1 = h1 - floorf(h1)
	var h2 := sin(slot * 39.3468 + ph * 11.135) * 24634.6345; h2 = h2 - floorf(h2)
	return Vector2((h1 - 0.5) * 1.5, (h2 - 0.6) * 0.3)

var _groups: Array = []
var _lim_hy := Vector2(-PI, PI)
var _lim_hp := Vector2(-1.0, 1.0)

# =============================================================================== write the pose

func _flush(B: Transform3D) -> void:
	for i in names.size():
		if i == body_i:
			xf[i] = B
			node[i].transform = B
		else:
			var loc := Transform3D(local_b[i], rest_local[i])
			xf[i] = xf[parent[i]] * loc
			node[i].transform = loc

func _solve_rams(parts: Dictionary) -> void:
	for R in rams:
		var c: int = R["cyl"]; var ro: int = R["rod"]
		var pc := parent[c]; var pr := parent[ro]
		var a := xf[pc] * rest_local[c]
		var b := xf[pr] * rest_local[ro]
		var d := b - a
		var dir0: Vector3 = R["dir0"]
		if _detached.has(R["group"]):
			# the barrel hangs from its pin
			var down := xf[pc].basis.inverse() * Vector3.DOWN
			node[c].transform = Transform3D(Basis(Quaternion(dir0, down.normalized())), rest_local[c])
			continue
		var len := d.length()
		if len < R["dmin"] - 0.002 or len > R["dmax"] + 0.002:
			var p = parts.get(R["group"], null)
			if p == null or float(p.get("hp", 1.0)) > 0.34:
				n_ram_bad += 1
		var dl := (xf[pc].basis.inverse() * d).normalized()
		node[c].transform = Transform3D(Basis(Quaternion(dir0, dl)), rest_local[c])
		var dr := (xf[pr].basis.inverse() * (-d)).normalized()
		node[ro].transform = Transform3D(Basis(Quaternion(-dir0, dr)), rest_local[ro])
		xf[c] = xf[pc] * node[c].transform
		xf[ro] = xf[pr] * node[ro].transform

# =============================================================================== lamps

func lamp_mode(state: Dictionary) -> StringName:
	if not state.get("alive", true): return &"dead"
	var a: StringName = state.get("action", &"idle")
	if a == &"stagger": return &"stagger"
	if a == &"spawn": return &"stagger" if float(state.get("action_t", 0.0)) < 0.35 else &"calm"
	if a == &"shutdown": return &"stagger" if float(state.get("action_t", 0.0)) < 0.6 else &"dead"
	if a != &"idle":
		return state.get("action_phase", &"windup")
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
	lamp_mode_now = mode
	var parts: Dictionary = state.get("parts", {})
	for ln in lamps.keys():
		var L: Dictionary = lamps[ln]
		var col: Color = ce[0]; var en: float = float(ce[1]) * float(cfg["lamp_gain"])
		var ps = parts.get(group_of[L["i"]], null)
		if ps != null and float(ps.get("hp", 1.0)) < 0.5:
			var n := sin(time * 47.0 + float(L["i"])) * sin(time * 29.0)
			en *= 1.0 if n > -0.2 else 0.08
		en *= _lamp_gain(ln, mode, state, time)
		(L["mat"] as ShaderMaterial).set_shader_parameter("emission_color", col)
		(L["mat"] as ShaderMaterial).set_shader_parameter("emission_energy", en)
		(L["light"] as OmniLight3D).light_color = col
		(L["light"] as OmniLight3D).light_energy = en * cfg["lamp_spill"]

func _lamp_gain(_lamp: String, _mode: StringName, _state: Dictionary, _time: float) -> float:
	return 1.0

# =============================================================================== actions (per machine)

func _action_pose(_state: Dictionary) -> Dictionary:
	return {}

## Ticks since the action began (a float), from the phase and its progress, using the data file's timings.
func act_tick(state: Dictionary) -> float:
	var tk: Array = act_ticks.get(state.get("action", &"idle"), [1.0, 1.0, 1.0])
	var t: float = clampf(state.get("action_t", 0.0), 0.0, 1.0)
	match state.get("action_phase", &"windup"):
		&"windup": return t * (tk[0] - 1.0)
		&"active": return tk[0] + t * (tk[1] - 1.0)
	return tk[0] + tk[1] + t * (tk[2] - 1.0)

## 0 before a, 1 after b, eased at both ends with no jump in speed or acceleration.
static func sm(a: float, b: float, x: float) -> float:
	var t := clampf((x - a) / (b - a), 0.0, 1.0)
	return t * t * t * (t * (6.0 * t - 15.0) + 10.0)

static func ease_io(t: float) -> float:
	return t * t * (3.0 - 2.0 * t)

# =============================================================================== damage, debris, death

func part_state(parts: Dictionary, g: String) -> int:
	## 0 intact, 1 damaged, 2 detached
	var p = parts.get(g, null)
	if p == null: return 0
	if not p.get("attached", true): return 2
	return 1 if float(p.get("hp", 1.0)) < 0.67 else 0

func _apply_damage_state(parts: Dictionary, events: Array) -> void:
	var sig := 0
	for g in _groups:
		sig = sig * 3 + part_state(parts, g)
	if sig == _dmg_sig and events.is_empty():
		return
	_dmg_sig = sig
	var now := {}
	for g in _groups:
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
	rb.collision_layer = DEBRIS_LAYER; rb.collision_mask = WORLD_LAYER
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

func _present_dead(state: Dictionary, events: Array, cont: bool, delta: float) -> void:
	if _dead:
		# the wreck grinds to a stop: scraping steel loses its energy quickly
		_wreck_age += delta
		if _wreck != null and _wreck_age > 0.8 and not _wreck_frozen:
			var k := smoothstep(0.8, 2.6, _wreck_age)
			var fastest := 0.0
			for rb in _wreck.get_children():
				if rb is RigidBody3D:
					rb.linear_damp = lerpf(0.05, 4.0, k); rb.angular_damp = lerpf(0.6, 6.0, k)
					fastest = maxf(fastest, rb.linear_velocity.length() + rb.angular_velocity.length() * 0.3)
			_wreck_still = _wreck_still + delta if fastest < 0.06 else 0.0
			if _wreck_still > 0.4 or _wreck_age > 6.0:
				# settled: it is scrap now, and scrap does not twitch
				_wreck_frozen = true
				for rb in _wreck.get_children():
					if rb is RigidBody3D:
						rb.linear_velocity = Vector3.ZERO; rb.angular_velocity = Vector3.ZERO
						rb.freeze = true
		return
	_dead = true; _wreck_age = 0.0; _wreck_still = 0.0; _wreck_frozen = false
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
	_dead = false; _dmg_sig = -1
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
