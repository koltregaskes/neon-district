extends MachineBody
## Lasher: four legs, a twistlock driver on the left arm and a cutting lance on the right.

func _configure() -> void:
	machine_id = "lasher"
	cfg.merge({"stroke": 0.62, "step_height": 0.22, "mass": 900.0, "trot_speed": 1.9, "body_shift": 0.26}, true)

const N_L := Vector3(0.38, 0.878, 1.738)      # rest tool tips, body space
const N_R := Vector3(-0.38, 0.609, 1.9195)

func _work_pose(time: float, seed_i: int) -> Array:
	## Calm: the lashing routine. The driver arm reaches down to a twistlock and turns it, the lance
	## dips to cut a rod, both come back up. A loop in time, offset per machine.
	var T := 7.0
	var u := fposmod(time / T + float(seed_i % 17) / 17.0, 1.0)
	var reach := ease_io(clampf(u / 0.22, 0.0, 1.0)) * (1.0 - ease_io(clampf((u - 0.55) / 0.2, 0.0, 1.0)))
	var u2 := fposmod(u + 0.42, 1.0)
	var cut := ease_io(clampf(u2 / 0.2, 0.0, 1.0)) * (1.0 - ease_io(clampf((u2 - 0.5) / 0.18, 0.0, 1.0)))
	var buzz := sin(time * 31.0) * 0.004 * reach
	var l := N_L + Vector3(0.10, -0.42, 0.16) * reach + Vector3(0, buzz, 0)
	var r := N_R + Vector3(-0.06, -0.22, 0.20) * cut + Vector3(sin(time * 2.6) * 0.07, 0, 0) * cut
	return [l, -0.98 - 0.25 * reach, r, -0.98 + 0.25 * cut, reach, cut]

func _solve_arms(state: Dictionary, B: Transform3D, Binv: Transform3D, act: Dictionary, parts: Dictionary, inv_root: Transform3D, time: float, seed_i: int) -> void:
	var aw: float = clampf(state.get("aim_weight", 0.0), 0.0, 1.0)
	var sp := (state.get("vel", Vector3.ZERO) as Vector3).length()
	var carry := smoothstep(0.15, 0.7, sp)
	var w := _work_pose(time, seed_i)
	var tl: Vector3 = w[0]; var pl: float = w[1]; var tr: Vector3 = w[2]; var pr: float = w[3]
	# walking: tools tucked up clear of the ground
	tl = tl.lerp(Vector3(0.44, 1.06, 1.50), carry); pl = lerpf(pl, -0.62, carry)
	tr = tr.lerp(Vector3(-0.44, 1.02, 1.62), carry); pr = lerpf(pr, -0.50, carry)
	# hostile: lance levelled at the target, driver raised as a guard
	var aim_b: Vector3 = Binv * (inv_root * (state.get("aim", Vector3.ZERO) as Vector3))
	var ay := clampf(atan2(aim_b.x, aim_b.z), -0.55, 0.55)
	var guard_l := Basis(UP, ay * 0.6) * Vector3(0.50, 1.42, 1.60)
	var guard_r := Basis(UP, ay) * Vector3(-0.40, 1.22, 2.02)
	tl = tl.lerp(guard_l, aw); pl = lerpf(pl, -0.25, aw)
	tr = tr.lerp(guard_r, aw); pr = lerpf(pr, -0.06, aw)
	var a: Dictionary = act.get("arms", {})
	if not a.is_empty():
		var k: float = a["w"]
		tl = tl.lerp(a["l"], k); pl = lerpf(pl, a["pl"], k)
		tr = tr.lerp(a["r"], k); pr = lerpf(pr, a["pr"], k)
	for A in arms:
		if part_state(parts, A["group"]) == 2:
			local_b[A["u"]] = Basis(A["n0"], deg_to_rad(-25.0))
			continue
		var limp := part_state(parts, A["group"]) == 1
		if A["id"] == "l":
			_arm_to(A, tl if not limp else N_L + Vector3(0, -0.25, -0.1), pl if not limp else -1.3)
		else:
			_arm_to(A, tr if not limp else N_R + Vector3(0, -0.2, -0.15), pr if not limp else -1.3)

func _action_pose(state: Dictionary) -> Dictionary:
	var a: StringName = state.get("action", &"idle")
	var ph: StringName = state.get("action_phase", &"windup")
	var t: float = clampf(state.get("action_t", 0.0), 0.0, 1.0)
	var time: float = state.get("time", 0.0)
	if a == &"lance":
		return _lance(state, ph, t, time)
	if a == &"slam":
		return _slam(ph, t, time)
	if a == &"stagger":
		return _stagger(ph, t, time, state.get("seed", 0))
	return {}

func _mix(A: Dictionary, S: Dictionary, k: float) -> Dictionary:
	var o := {}
	o["body_pos"] = (A["body_pos"] as Vector3).lerp(S["body_pos"], k)
	o["body_rot"] = (A["body_rot"] as Vector3).lerp(S["body_rot"], k)
	o["head"] = (A.get("head", Vector2.ZERO) as Vector2).lerp(S.get("head", Vector2.ZERO), k)
	var aa: Dictionary = A["arms"]; var sa: Dictionary = S["arms"]
	o["arms"] = {"w": lerpf(aa["w"], sa["w"], k), "l": (aa["l"] as Vector3).lerp(sa["l"], k), "r": (aa["r"] as Vector3).lerp(sa["r"], k),
		"pl": lerpf(aa["pl"], sa["pl"], k), "pr": lerpf(aa["pr"], sa["pr"], k)}
	return o

func _neutral() -> Dictionary:
	return {"body_pos": Vector3.ZERO, "body_rot": Vector3.ZERO, "head": Vector2.ZERO,
		"arms": {"w": 0.0, "l": Vector3(0.50, 1.42, 1.60), "r": Vector3(-0.40, 1.22, 2.02), "pl": -0.25, "pr": -0.06}}

func _lance(state: Dictionary, ph: StringName, t: float, time: float) -> Dictionary:
	var inv := global_transform.affine_inverse()
	var aim: Vector3 = inv * (state.get("aim", global_transform * Vector3(0, 1, 3)) as Vector3)
	var ay := clampf(atan2(aim.x, aim.z), -0.5, 0.5)
	var N := _neutral()
	# anticipation: the whole machine coils back and to its lance side, lance cocked high
	var A := {"body_pos": Vector3(0.05, -0.10, -0.30), "body_rot": Vector3(-0.075, -0.17 + ay * 0.5, 0.03), "head": Vector2(0, -0.12),
		"arms": {"w": 1.0, "l": Vector3(0.58, 1.20, 1.42), "r": Vector3(-0.50, 1.62, 1.72), "pl": -0.55, "pr": 0.42}}
	# strike: lunge, lance driven flat through the aim point
	var sh := Vector3(-0.38, 1.245, 0.915)
	var d := (Vector3(aim.x, clampf(aim.y, 0.6, 1.5), aim.z) - sh)
	var dir := Basis(UP, ay) * Vector3(0, clampf(d.y / maxf(d.length(), 0.1), -0.35, 0.2), 1).normalized()
	var S := {"body_pos": Vector3(-0.03, -0.06, 0.46), "body_rot": Vector3(0.085, 0.13 + ay * 0.5, -0.02), "head": Vector2(0, -0.05),
		"arms": {"w": 1.0, "l": Vector3(0.62, 1.05, 1.25), "r": sh + dir * 1.78, "pl": -0.8, "pr": asin(dir.y)}}
	match ph:
		&"windup":
			var k := ease_out(t, 2.4)
			var o := _mix(N, A, k)
			o["arms"]["w"] = ease_out(t, 3.0)
			# held tension: a tremor that grows as the strike nears
			o["body_pos"] += Vector3(sin(time * 43.0), 0, sin(time * 37.0)) * 0.004 * t * t
			return o
		&"active":
			return _mix(A, S, snap(t, 6.0, 9.0))
		_:
			var o := _mix(S, N, ease_io(ease_out(t, 1.6)))
			o["arms"]["w"] = 1.0 - ease_io(clampf((t - 0.25) / 0.75, 0.0, 1.0))
			# spent: the nose dips and comes back
			o["body_rot"].x += sin(t * PI) * 0.03 * (1.0 - t)
			return o

func _slam(ph: StringName, t: float, time: float) -> Dictionary:
	var N := _neutral()
	var A := {"body_pos": Vector3(0, 0.17, -0.32), "body_rot": Vector3(-0.30, 0, 0), "head": Vector2(0, 0.25),
		"arms": {"w": 1.0, "l": Vector3(0.75, 1.95, 1.25), "r": Vector3(-0.75, 1.95, 1.30), "pl": 0.5, "pr": 0.5}}
	var S := {"body_pos": Vector3(0, -0.13, 0.30), "body_rot": Vector3(0.11, 0, 0), "head": Vector2(0, -0.2),
		"arms": {"w": 1.0, "l": Vector3(0.62, 0.95, 1.55), "r": Vector3(-0.62, 0.80, 1.70), "pl": -0.9, "pr": -0.8}}
	var up_l := Vector3(1.00, 1.02, 1.42); var up_r := Vector3(-1.00, 1.02, 1.42)
	var dn_l := Vector3(0.88, 0.0, 1.78); var dn_r := Vector3(-0.88, 0.0, 1.78)
	var o: Dictionary
	var feet := {}
	match ph:
		&"windup":
			var k := ease_io(ease_out(t, 1.8))
			o = _mix(N, A, k)
			o["arms"]["w"] = k
			var lift := ease_io(clampf((t - 0.12) / 0.7, 0.0, 1.0))
			o["body_pos"] += Vector3(sin(time * 41.0), 0, 0) * 0.005 * t * t
			feet = {"fl": {"pos": up_l, "w": lift}, "fr": {"pos": up_r, "w": lift}}
		&"active":
			var fall := minf(1.0, pow(t / 0.45, 2.0))
			o = _mix(A, S, snap(clampf(t / 0.9, 0.0, 1.0), 5.0, 8.0) if t > 0.0 else 0.0)
			feet = {"fl": {"pos": up_l.lerp(dn_l, fall), "w": 1.0, "land": fall >= 1.0}, "fr": {"pos": up_r.lerp(dn_r, fall), "w": 1.0, "land": fall >= 1.0}}
		_:
			o = _mix(S, N, ease_io(t))
			o["arms"]["w"] = 1.0 - ease_io(t)
			var hold := 1.0 if t < 0.02 else 0.0
			feet = {"fl": {"pos": dn_l, "w": hold, "land": true}, "fr": {"pos": dn_r, "w": hold, "land": true}}
	o["feet"] = feet
	return o

func _stagger(ph: StringName, t: float, time: float, seed_i: int) -> Dictionary:
	var side := 1.0 if (seed_i % 2) == 0 else -1.0
	var S := {"body_pos": Vector3(0.06 * side, -0.17, -0.12), "body_rot": Vector3(0.10, 0.05 * side, 0.09 * side), "head": Vector2(0.3 * side, -0.45),
		"arms": {"w": 1.0, "l": N_L + Vector3(0.05, -0.30, -0.12), "r": N_R + Vector3(-0.05, -0.22, -0.18), "pl": -1.25, "pr": -1.2}}
	var N := _neutral()
	var k := 0.0
	match ph:
		&"windup": k = snap(t, 5.0, 7.0)
		&"active": k = 1.0 + sin(time * 23.0) * 0.05 * (1.0 - t)
		_: k = 1.0 - ease_io(t)
	var o := _mix(N, S, k)
	o["arms"]["w"] = clampf(k, 0.0, 1.0)
	return o

func _lamp_gain(lamp: String, mode: StringName, state: Dictionary, time: float) -> float:
	if lamp == "lamp_beacon":
		# rotating beacon: a sweep when calm, a hard strobe when hostile
		if mode == &"calm": return 0.25 + 0.75 * pow(maxf(0.0, sin(time * 3.0)), 6.0)
		return 1.0
	if lamp == "lamp_lance":
		var a: StringName = state.get("action", &"idle")
		if a == &"lance": return 1.6
		if mode == &"calm": return 0.35 + 0.65 * _work_pose(time, state.get("seed", 0))[5]
		return 0.8
	return 1.0
