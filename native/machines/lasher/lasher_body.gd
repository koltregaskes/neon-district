extends MachineBody
## Lasher: four legs, a twistlock driver on the left arm and a cutting lance on the right.

func _configure() -> void:
	machine_id = "lasher"
	cfg.merge({"stroke": 0.62, "v_ref": 2.4, "t_min": 0.72, "t_max": 1.25, "step_height": 0.17, "mass": 900.0, "trot_speed": 1.3, "body_shift": 0.26}, true)

# Arm key poses in joint space (degrees from rest: yaw, upper, elbow, tool). Any blend of these is inside
# the joint limits, so the arms can never be asked for a pose the rams cannot make.
var KL := {}
var KR := {}
const COCK_TIP := Vector3(-0.50, 1.18, 1.77)      # lance drawn back, body space
const COCK_PITCH := -0.105
const THRUST := 1.58                              # tip distance ahead of the shoulder at full thrust

func _ready() -> void:
	super._ready()
	KL = {"rest": arm_deg(0, 0, 0, 0), "work": arm_deg(4.8, -39, 36, -10), "carry": arm_deg(6, 41, -38, 17),
		"guard": arm_deg(8.7, 36.6, -21, 34.6), "coil": arm_deg(8, 20, -35, 10), "strike": arm_deg(16, -12, -18, -18),
		"slam_up": arm_deg(25, 55, -10, 30), "slam_dn": arm_deg(15, -35, 30, -10),
		"stagger": arm_deg(5, -25, 10, -25), "limp": arm_deg(0, -40, 20, -40), "gone": arm_deg(0, -25, 0, 0)}
	KR = {"rest": arm_deg(0, 0, 0, 0), "work": arm_deg(-3, -30, 12.4, 27.7), "carry": arm_deg(-4, 45, -40, 25),
		"guard": arm_deg(-0.8, 3.3, 7.4, 45.3),
		"slam_up": arm_deg(-25, 40, -10, 20), "slam_dn": arm_deg(-20, 2, 8, 22),
		"stagger": arm_deg(-5, -20, 5, -30), "limp": arm_deg(0, -35, 20, -40), "gone": arm_deg(0, -25, 0, 0)}

func _work(time: float, seed_i: int) -> Vector2:
	## Calm: the lashing routine. The driver arm reaches down to a twistlock and turns it, the lance
	## dips to cut a rod, both come back up. A loop in time, offset per machine. Returns (reach, cut).
	var u := fposmod(time / 7.0 + float(seed_i % 17) / 17.0, 1.0)
	var reach := sm(0.0, 0.22, u) * (1.0 - sm(0.55, 0.75, u))
	var u2 := fposmod(u + 0.42, 1.0)
	var cut := sm(0.0, 0.2, u2) * (1.0 - sm(0.5, 0.68, u2))
	return Vector2(reach, cut)

func _solve_arms(state: Dictionary, Binv: Transform3D, act: Dictionary, parts: Dictionary, time: float, seed_i: int) -> void:
	var aw := _slew(0, clampf(state.get("aim_weight", 0.0), 0.0, 1.0), 2.6)
	var sp := (state.get("vel", Vector3.ZERO) as Vector3).length()
	var carry := _slew(1, smoothstep(0.15, 0.7, sp), 1.7)
	var w := _work(time, seed_i)
	var jl: Vector4 = (KL["rest"] as Vector4).lerp(KL["work"], w.x)
	var jr: Vector4 = (KR["rest"] as Vector4).lerp(KR["work"], w.y)
	jl.w += sin(time * 31.0) * 0.012 * w.x                       # the driver spinning a twistlock home
	jr.x += sin(time * 2.6) * 0.035 * w.y                        # the lance working along a cut
	# walking: tools tucked up clear of the ground
	jl = jl.lerp(KL["carry"], carry); jr = jr.lerp(KR["carry"], carry)
	# hostile: lance levelled at the target, driver raised as a guard
	var aim_b: Vector3 = Binv * (_root_inv * (state.get("aim", Vector3.ZERO) as Vector3))
	var aa := atan2(aim_b.x, aim_b.z)
	var ay := clampf(aa, -0.55, 0.55) * (1.0 - smoothstep(1.9, 2.8, absf(aa)))       # a target behind it is not worth pointing at
	var gl: Vector4 = KL["guard"]; gl.x += ay * 0.6
	var gr: Vector4 = KR["guard"]; gr.x += ay
	jl = jl.lerp(gl, aw); jr = jr.lerp(gr, aw)
	var a: Dictionary = act.get("arms", {})
	if not a.is_empty():
		var k: float = a["w"]
		jl = jl.lerp(a["l"], k); jr = jr.lerp(a["r"], k)
	for A in arms:
		var st := part_state(parts, A.group)
		var left := A.id == "l"
		if st == 2: _pose_arm(A, KL["gone"] if left else KR["gone"])
		elif st == 1 and float(parts[A.group].get("hp", 1.0)) <= 0.34: _pose_arm(A, KL["limp"] if left else KR["limp"])
		else: _pose_arm(A, jl if left else jr)

func _action_pose(state: Dictionary) -> Dictionary:
	var a: StringName = state.get("action", &"idle")
	if a == &"idle": return {}
	var tk := act_tick(state)
	var time: float = state.get("time", 0.0)
	if a == &"lance": return _lance(state, tk, time)
	if a == &"slam": return _slam(tk, time)
	# one-phase actions are keyed on their progress alone, so they stretch to whatever length the game runs them at
	var u: float = clampf(state.get("action_t", 0.0), 0.0, 1.0)
	if a == &"stagger": return _stagger(u * 71.0, time, state.get("seed", 0))
	if a == &"ram": return _ram(tk)
	tk = u * (95.0 if a == &"spawn" else 119.0)
	if a == &"spawn": return _parked(1.0 - sm(18.0, 84.0, tk), sin(time * 31.0) * 0.012 * sm(10.0, 24.0, tk) * (1.0 - sm(30.0, 60.0, tk)))
	if a == &"shutdown": return _parked(sm(8.0, 104.0, tk), 0.0)
	return {}

func _ram(tk: float) -> Dictionary:
	## 50 ticks of wind-up, 16 active, 50 of recovery. With both tools gone it has only its weight left: it sits
	## back on its rear legs, drops its nose, and drives through behind its front frame.
	var back := sm(0.0, 34.0, tk)
	var drive := sm(38.0, 60.0, tk)
	var ret := sm(72.0, 115.0, tk)
	var A_pos := Vector3(0.0, -0.12, -0.26); var A_rot := Vector3(-0.07, 0.0, 0.0)
	var S_pos := Vector3(0.0, -0.20, 0.28); var S_rot := Vector3(0.13, 0.0, 0.0)
	var o := {}
	o["body_pos"] = (A_pos * back).lerp(S_pos, drive) * (1.0 - ret)
	o["body_rot"] = (A_rot * back).lerp(S_rot, drive) * (1.0 - ret)
	o["head"] = Vector2(0.0, -0.3) * back * (1.0 - ret)
	o["arms"] = {"w": sm(0.0, 16.0, tk) * (1.0 - ret), "l": KL["carry"], "r": KR["carry"]}
	# the charge is a bound: the front feet come off as it rears, the rear pair throw it forward and follow, and all
	# four are carried with the body until it stops, so no foot is ever dragged along the ground
	if tk > 38.0 and tk < 66.0:
		var feet := {}
		for L in legs:
			var front: bool = L.home.z > 0.0
			# every foot is riding with the body before the lunge starts: the rear pair leave last and barely lift
			var w := sm(38.0, 48.0, tk) if front else sm(44.0, 50.0, tk)
			var down := 1.0 - sm(58.0, 66.0, tk)
			var up := (0.13 * sm(38.0, 50.0, tk) if front else 0.015 + 0.20 * sm(50.0, 57.0, tk)) * down + 0.02
			var tuck := sm(50.0, 57.0, tk) * down
			var p := Vector3(L.home.x * (1.0 - 0.08 * tuck), up, L.home.z * (1.0 + (0.12 if front else -0.16) * tuck))
			feet[L.id] = {"pos": p, "w": w, "land": false}
		o["feet"] = feet
	return o

func _parked(k: float, shake: float) -> Dictionary:
	## Parked: belly low between its feet, tools folded to rest, head bowed. Start-up rises out of it (with a
	## shudder as the pumps take the weight); shut-down settles into it.
	var o := {}
	o["body_pos"] = Vector3(0.0, -0.27 * k + shake, -0.04 * k)
	o["body_rot"] = Vector3(0.05 * k, 0.0, shake * 0.8)
	o["head"] = Vector2(0.0, -0.55) * k
	o["arms"] = {"w": k, "l": KL["rest"], "r": KR["rest"]}
	return o

func _lance(state: Dictionary, tk: float, time: float) -> Dictionary:
	## 38 ticks of wind-up, 10 active, 44 of recovery. The machine coils back and to its lance side, holds,
	## then throws its whole weight down the lance: the thrust starts in the last ticks of the wind-up and
	## reaches full stretch inside the active window.
	var aim: Vector3 = _root_inv * (state.get("aim", global_transform * Vector3(0, 1, 3)) as Vector3)
	var ay := clampf(atan2(aim.x, aim.z), -0.5, 0.5)
	var coil := sm(0.0, 22.0, tk)
	var lb := sm(22.0, 45.0, tk)                                  # the body goes first
	var la := sm(25.0, 45.0, tk)                                  # the arm follows through it
	var ov := sin(PI * clampf((tk - 41.0) / 14.0, 0.0, 1.0)); ov = ov * ov * 0.06
	var back := sm(54.0, 90.0, tk)
	var hold := sm(10.0, 20.0, tk) * (1.0 - sm(21.0, 26.0, tk))
	var A_pos := Vector3(0.05, -0.10, -0.26); var A_rot := Vector3(-0.07, -0.10 + ay * 0.5, 0.03)
	var S_pos := Vector3(-0.03, -0.06, 0.38); var S_rot := Vector3(0.08, 0.08 + ay * 0.5, -0.02)
	var o := {}
	o["body_pos"] = (A_pos * coil).lerp(S_pos, lb + ov) * (1.0 - back) + Vector3(sin(time * 43.0), 0, sin(time * 37.0)) * 0.004 * hold
	o["body_rot"] = (A_rot * coil).lerp(S_rot, lb + ov) * (1.0 - back) + Vector3(sin(clampf((tk - 56.0) / 30.0, 0.0, 1.0) * PI) * 0.025, 0, 0)
	o["head"] = Vector2(0, -0.12) * coil * (1.0 - lb)
	var Ar: Chain = arms[1] if arms[1].id == "r" else arms[0]
	var rot := Basis(UP, ay)
	var tc: Vector3 = Ar.H + rot * (COCK_TIP - Ar.H)
	var ts: Vector3 = Vector3(Ar.H.x, clampf(aim.y, 0.95, 1.45), Ar.H.z) + rot * Vector3(0, 0, THRUST)
	var jr := arm_ik(Ar, tc.lerp(ts, minf(1.0, la + ov * 0.5)), lerpf(COCK_PITCH, 0.0, la))
	var gr: Vector4 = KR["guard"]; gr.x += ay
	jr = gr.lerp(jr, sm(0.0, 22.0, tk))
	var jl: Vector4 = (KL["guard"] as Vector4).lerp(KL["coil"], coil).lerp(KL["strike"], la)
	o["arms"] = {"w": sm(0.0, 10.0, tk) * (1.0 - sm(62.0, 91.0, tk)), "l": jl, "r": jr}
	return o

static func _fall(u: float) -> float:
	## Slow to start, fastest just before the end, then a short hard stop.
	if u <= 0.0: return 0.0
	if u >= 1.0: return 1.0
	var a := pow(u, 2.4)
	return a / (a + pow(1.0 - u, 1.5))

func _slam(tk: float, time: float) -> Dictionary:
	## 54 ticks of wind-up, 10 active, 64 of recovery. The machine rears, front feet off the ground and
	## arms thrown up, hangs there, then drops everything it has. The feet land four ticks into the
	## active window and stay where they land; it walks them home while it recovers.
	var rear := sm(4.0, 40.0, tk)
	var fall := _fall((tk - 47.0) / 11.0)
	var kb := sm(47.0, 60.0, tk)
	var sink := sin(PI * clampf((tk - 55.0) / 18.0, 0.0, 1.0)); sink = sink * sink
	var back := sm(70.0, 122.0, tk)
	var hold := sm(24.0, 40.0, tk) * (1.0 - sm(44.0, 49.0, tk))
	var A_pos := Vector3(0, 0.17, -0.32); var A_rot := Vector3(-0.30, 0, 0)
	var S_pos := Vector3(0, -0.10, 0.22); var S_rot := Vector3(0.09, 0, 0)
	var o := {}
	o["body_pos"] = (A_pos * rear).lerp(S_pos, kb) * (1.0 - back) + Vector3(0, -0.05 * sink, 0) + Vector3(sin(time * 41.0), 0, 0) * 0.005 * hold
	o["body_rot"] = (A_rot * rear).lerp(S_rot, kb) * (1.0 - back) + Vector3(0.03 * sink, 0, 0)
	o["head"] = Vector2(0, 0.25 * rear * (1.0 - kb) - 0.2 * kb * (1.0 - back))
	var ka := sm(44.0, 70.0, tk)                                  # the arms come down a beat behind the body
	var jl: Vector4 = (KL["guard"] as Vector4).lerp(KL["slam_up"], rear).lerp(KL["slam_dn"], ka)
	var jr: Vector4 = (KR["guard"] as Vector4).lerp(KR["slam_up"], rear).lerp(KR["slam_dn"], ka)
	o["arms"] = {"w": sm(0.0, 16.0, tk) * (1.0 - sm(84.0, 126.0, tk)), "l": jl, "r": jr}
	if tk < 60.0:
		var up := Vector3(1.17, 0.40, 1.22); var dn := Vector3(1.20, 0.0, 1.50)
		var p := up.lerp(dn, fall)
		var w := sm(6.0, 40.0, tk)
		var land := tk >= 58.0
		o["feet"] = {"fl": {"pos": p, "w": w, "land": land}, "fr": {"pos": Vector3(-p.x, p.y, p.z), "w": w, "land": land}}
	return o

func _stagger(tk: float, time: float, seed_i: int) -> Dictionary:
	## 8, 30, 34 ticks. Knocked off its line: the body drops and twists away, tools sag, then it gathers itself.
	var side := 1.0 if (seed_i % 2) == 0 else -1.0
	var k := sm(0.0, 16.0, tk) * (1.0 - sm(40.0, 71.0, tk))
	var wob := sin(time * 17.0) * 0.03 * sm(8.0, 18.0, tk) * (1.0 - sm(22.0, 40.0, tk))
	var o := {}
	o["body_pos"] = Vector3(0.06 * side, -0.17, -0.12) * (k + wob)
	o["body_rot"] = Vector3(0.10, 0.05 * side, 0.09 * side) * (k + wob)
	o["head"] = Vector2(0.3 * side, -0.45) * k
	o["arms"] = {"w": sm(0.0, 26.0, tk) * (1.0 - sm(40.0, 71.0, tk)), "l": KL["stagger"], "r": KR["stagger"]}
	return o

func _lamp_gain(lamp: String, mode: StringName, state: Dictionary, time: float) -> float:
	if lamp == "lamp_beacon":
		# rotating beacon: a sweep when calm, steady otherwise
		if mode == &"calm": return 0.25 + 0.75 * pow(maxf(0.0, sin(time * 3.0)), 6.0)
		return 1.0
	if lamp == "lamp_lance":
		var a: StringName = state.get("action", &"idle")
		if a == &"lance": return 1.6
		if mode == &"calm": return 0.35 + 0.65 * _work(time, state.get("seed", 0)).y
		return 0.8
	return 1.0
