extends SceneTree
## Headless numeric checks: runs every scripted sequence through the solver and measures the poses that come
## out (not the solver's own opinion of them). Writes out/hero/measure.json and exits 1 if any floor is broken.
##   godot --headless --path native -s res://hero/tests/measure.gd [-- --only=name]

const Solver := preload("res://hero/body/fitter_solver.gd")
const Seq := preload("res://hero/treadmill/sequences.gd")
const DT := 1.0 / 60.0
const CONTACT := 0.005

var rig: Dictionary
var motion: Dictionary
var fl: Dictionary

func _json(p: String) -> Dictionary:
	return JSON.parse_string(FileAccess.get_file_as_string(p))

func _new_solver() -> Solver:
	var s := Solver.new()
	s.setup(rig, motion, _json("res://hero/data/fitter.gait.json"))
	return s

func _init() -> void:
	rig = _json("res://hero/data/fitter.rig.json")
	motion = _json("res://hero/data/fitter.motion.json")
	fl = _json("res://hero/tests/floor.json")
	var only := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--only="):
			only = a.trim_prefix("--only=")
	var report := {"sequences": {}, "floor": fl}
	var worst := {}
	var all_ok := true
	var n_frames := 0
	var t_solve := 0
	var cold_log: Array = []
	for name in Seq.names():
		if only != "" and name != only:
			continue
		var frames: Array = Seq.build(name)
		var s := _new_solver()
		var t0 := Time.get_ticks_usec()
		var m := _measure(s, frames, 0)
		t_solve += Time.get_ticks_usec() - t0
		n_frames += frames.size()
		# determinism: the same sequence again must give the same poses
		var m2 := _measure(_new_solver(), frames, 0)
		m["deterministic"] = 1.0 if m["hash"] == m2["hash"] else 0.0
		# no history: start at arbitrary frames; every check must still hold from the first pose
		var cold_bad := 0.0
		var cold_runs := 0
		var k := 17
		while k < frames.size() - 30:
			var mc := _measure(_new_solver(), frames.slice(k, mini(k + 90, frames.size())), k)
			for key in ["slide_mm_frame", "penetration_mm", "float_mm", "joint_gap_mm", "aim_err_deg", "knee_min_deg", "pop_cm"]:
				if not _ok(key, mc[key]):
					cold_bad += 1.0
					cold_log.append("%s from %d: %s %.2f %s" % [name, k, key, mc[key], str(mc.get(key.replace("_cm", "").replace("_mm_frame", "").replace("_deg", "").replace("_err", "") + "_at", ""))])
			cold_runs += 1
			k += 53
		m["cold_start_failures"] = cold_bad
		m["cold_start_runs"] = cold_runs
		report["sequences"][name] = m
		for key in m:
			if m[key] is float or m[key] is int:
				if not worst.has(key) or _worse(key, m[key], worst[key]):
					worst[key] = m[key]
	report["worst"] = worst
	report["cold_log"] = cold_log
	report["frames"] = n_frames
	report["solve_us_per_frame"] = float(t_solve) / maxf(n_frames, 1) * 0.5   # measure() also does the measuring; solve share is timed below
	# clean timing of solve() alone
	var frames2: Array = Seq.build("gate2")
	var s2 := _new_solver()
	var t1 := Time.get_ticks_usec()
	for rep in 5:
		for fr in frames2:
			s2.solve(fr["state"], fr["events"], DT)
	report["solve_us_per_frame"] = float(Time.get_ticks_usec() - t1) / (frames2.size() * 5)
	worst["solve_us_per_frame"] = report["solve_us_per_frame"]
	print("%-22s %12s %12s  %s" % ["check", "measured", "floor", "result"])
	for key in fl:
		if key.begins_with("_"):
			continue
		if not worst.has(key):
			print("%-22s %12s %12s  FAIL (nothing measured)" % [key, "-", str(fl[key])])
			all_ok = false
			continue
		var ok := _ok(key, worst[key])
		all_ok = all_ok and ok
		print("%-22s %12.4f %12s  %s" % [key, worst[key], str(fl[key]), "pass" if ok else "FAIL"])
	report["pass"] = all_ok
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://out/hero"))
	var f := FileAccess.open("res://out/hero/measure.json", FileAccess.WRITE)
	f.store_string(JSON.stringify(report, " "))
	f.close()
	print("MEASURE frames=", n_frames, " pass=", all_ok)
	quit(0 if all_ok else 1)

## floor.json: {"key": ["max", x]} or ["min", x] or ["eq", x]
func _ok(key: String, v) -> bool:
	if not fl.has(key):
		return true
	var kind: String = fl[key][0]
	var lim: float = fl[key][1]
	match kind:
		"max": return float(v) <= lim
		"min": return float(v) >= lim
		"eq": return is_equal_approx(float(v), lim)
	return false

func _worse(key: String, a, b) -> bool:
	if fl.has(key) and fl[key][0] == "min":
		return float(a) < float(b)
	return float(a) > float(b)

func _measure(s: Solver, frames: Array, _offset: int) -> Dictionary:
	var m := {"slide_mm_frame": 0.0, "slide_mm_stance": 0.0, "penetration_mm": 0.0, "float_mm": 0.0, "joint_gap_mm": 0.0,
		"aim_err_deg": 0.0, "aim_frames": 0, "knee_min_deg": 999.0, "knee_max_deg": 0.0, "elbow_min_deg": 999.0, "elbow_max_deg": 0.0,
		"wrist_max_deg": 0.0, "twist_max_deg": 0.0, "pop_cm": 0.0, "hand_gap_mm": 0.0, "stance_frames": 0, "airborne_walk_frames": 0,
		"hand_drift_mm": 0.0, "nan": 0.0}
	var prev := {}
	var prev2 := {}
	var prev_pts := {}
	var acc_slide := {"l": 0.0, "r": 0.0}
	var hrel := {}
	var h := 0
	var steady := 0
	for fi in frames.size():
		var st: Dictionary = frames[fi]["state"]
		s.solve(st, frames[fi]["events"], DT)
		var xf: Dictionary = s.xf
		var gy: float = st["pos"].y
		var contact_any := false
		for i in 2:
			var sd: String = Solver.SIDE[i]
			var ft: Transform3D = xf["foot_" + sd]
			var pts := {"heel": ft * s.heel[i], "toe": ft * s.toe[i]}
			var low := minf(pts["heel"].y, pts["toe"].y) - gy
			m["penetration_mm"] = maxf(m["penetration_mm"], -low * 1000.0)
			var touching := false
			for pn in pts:
				var key: String = sd + pn
				var p: Vector3 = pts[pn]
				if p.y - gy < CONTACT:
					touching = true
					if prev_pts.has(key) and prev_pts[key].y - gy < CONTACT:
						var d := Vector2(p.x - prev_pts[key].x, p.z - prev_pts[key].z).length() * 1000.0
						if d > m["slide_mm_frame"]:
							m["slide_at"] = "%s frame %d" % [key, fi + _offset]
						m["slide_mm_frame"] = maxf(m["slide_mm_frame"], d)
						acc_slide[sd] += d
				prev_pts[key] = p
			if touching:
				contact_any = true
				m["stance_frames"] += 1
			else:
				m["slide_mm_stance"] = maxf(m["slide_mm_stance"], acc_slide[sd])
				acc_slide[sd] = 0.0
			if s.info["planted_" + sd]:
				m["float_mm"] = maxf(m["float_mm"], low * 1000.0)
			# joints: the parts must meet at their pivots
			var up: Transform3D = xf["leg_%s_upper" % sd]
			var lo: Transform3D = xf["leg_%s_lower" % sd]
			m["joint_gap_mm"] = maxf(m["joint_gap_mm"], (up * s.thigh[i] - lo.origin).length() * 1000.0)
			m["joint_gap_mm"] = maxf(m["joint_gap_mm"], (lo * s.shin[i] - ft.origin).length() * 1000.0)
			var au: Transform3D = xf["arm_%s_upper" % sd]
			var af: Transform3D = xf["arm_%s_fore" % sd]
			var hd: Transform3D = xf["hand_" + sd]
			m["joint_gap_mm"] = maxf(m["joint_gap_mm"], (au * s.uarm[i] - af.origin).length() * 1000.0)
			m["hand_gap_mm"] = maxf(m["hand_gap_mm"], (af * s.farm[i] - hd.origin).length() * 1000.0)
			m["joint_gap_mm"] = maxf(m["joint_gap_mm"], ((xf["torso"] as Transform3D) * s.sh_off[i] - au.origin).length() * 1000.0)
			m["joint_gap_mm"] = maxf(m["joint_gap_mm"], ((xf["pelvis"] as Transform3D) * s.hip_off[i] - up.origin).length() * 1000.0)
			# knee: flexion measured from the transforms; negative if the knee is behind the hip-ankle line
			var td := up.basis * s.thigh[i]
			var sdv := lo.basis * s.shin[i]
			var flex := rad_to_deg(td.angle_to(sdv))
			var fwd: Vector3 = (xf["pelvis"] as Transform3D).basis.z.lerp(ft.basis.z, 0.5)
			var kside := (lo.origin - up.origin.lerp(ft.origin, 0.5)).dot(fwd)
			if flex > 3.0 and kside < 0.0:
				flex = -flex
			m["knee_min_deg"] = minf(m["knee_min_deg"], flex)
			m["knee_max_deg"] = maxf(m["knee_max_deg"], flex)
			var eflex := rad_to_deg((au.basis * s.uarm[i]).angle_to(af.basis * s.farm[i]))
			m["elbow_min_deg"] = minf(m["elbow_min_deg"], eflex)
			m["elbow_max_deg"] = maxf(m["elbow_max_deg"], eflex)
			m["wrist_max_deg"] = maxf(m["wrist_max_deg"], rad_to_deg((af.basis * s.farm[i]).angle_to(hd.basis * s.farm[i])))
			# hands on the weapon: each hand's grip point must stay at the same place on the weapon
			var gp: Vector3 = (xf["weapon"] as Transform3D).affine_inverse() * (hd * s.grip_off[i])
			if hrel.has(sd):
				m["hand_drift_mm"] = maxf(m["hand_drift_mm"], (gp - hrel[sd]).length() * 1000.0)
			else:
				hrel[sd] = gp
		if not contact_any and Vector3(st["vel"].x, 0, st["vel"].z).length() < 2.0:
			m["airborne_walk_frames"] += 1
		var pv: Transform3D = xf["pelvis"]
		var tv: Transform3D = xf["torso"]
		m["twist_max_deg"] = maxf(m["twist_max_deg"], absf(rad_to_deg(wrapf(tv.basis.get_euler(EULER_ORDER_YXZ).y - pv.basis.get_euler(EULER_ORDER_YXZ).y, -PI, PI))))
		if s.info["in_limits"]:
			var wx: Transform3D = xf["weapon"]
			var mz: Vector3 = wx * s.muzzle_off
			var ae := rad_to_deg(wx.basis.z.angle_to(st["aim"] - mz))
			if ae > m["aim_err_deg"]:
				m["aim_at"] = "frame %d" % (fi + _offset)
			m["aim_err_deg"] = maxf(m["aim_err_deg"], ae)
			m["aim_frames"] += 1
		# pops: second difference of every part's position relative to the actor root. The upper body follows the
		# aim, so it is judged only while the aim input itself is steady (no jump, target not at the feet).
		steady = steady + 1 if s.info["aim_steady"] else 0
		for n in xf:
			var t: Transform3D = xf[n]
			if not (is_finite(t.origin.x) and is_finite(t.origin.y) and is_finite(t.origin.z) and is_finite(t.basis.x.x) and is_finite(t.basis.y.y) and is_finite(t.basis.z.z)):
				m["nan"] += 1.0
			var rel: Vector3 = t.origin - st["pos"]
			if prev.has(n) and prev2.has(n):
				var pc: float = (rel - 2.0 * prev[n] + prev2[n]).length() * 100.0
				var lower: bool = n.begins_with("leg_") or n.begins_with("foot_") or n == "pelvis"
				if lower or steady >= 3:
					if pc > m["pop_cm"]:
						m["pop_at"] = "%s frame %d" % [n, fi + _offset]
					m["pop_cm"] = maxf(m["pop_cm"], pc)
			if prev.has(n):
				prev2[n] = prev[n]
			prev[n] = rel
			h = hash([h, n, snappedf(t.origin.x, 1e-6), snappedf(t.origin.y, 1e-6), snappedf(t.origin.z, 1e-6), snappedf(t.basis.x.x, 1e-6), snappedf(t.basis.y.y, 1e-6), snappedf(t.basis.z.x, 1e-6)])
	m["hash"] = h
	m["frames"] = frames.size()
	return m
