extends SceneTree
## check_body.gd: does a body file plug into the play data for the same actor?
##
##   PLAY_BODY=<path to id.body.json> [PLAY_DATA=<path to play file>] godot --headless -s res://play/tools/check_body.gd
##
## Paths may be res:// or absolute. Without PLAY_DATA the play file is found from the body's id:
## res://play/data/machines/<id>.machine.json, then res://play/data/<id>.play.json.
## Fails (exit 1) on: a part, action or socket name one side has and the other lacks; a missing required key;
## a phase the game runs at less than half or more than double the length the body was authored for.
## With PLAY_SCENE=<body scene> it also measures foot slide: the body is driven through present() at steps from
## zero to one and a half times each gait's top speed, and in a turn at the feet rate, and the worst horizontal
## travel in one frame of any foot socket that is on the ground is reported. Limit PLAY_SLIDE_MM (default 25).
## Feet are the sockets listed under "feet" in the body file; each must be a node of that name in the scene.
## Body contract version 1.1 plus the gait and foot rulings. Settings come from the environment because command-line arguments are taken
## by another tool in this project.

const REQUIRED_TOP := ["id", "radius", "height", "mass", "max_speed", "turn_rate", "parts", "actions", "sockets"]
const REQUIRED_PART := ["hp", "armour", "weak", "shape"]
const REQUIRED_SHAPE := ["type", "size", "offset"]
const REQUIRED_ACTION := ["windup_ticks", "active_ticks", "recover_ticks", "reach", "arc_deg"]
const PHASES := ["windup_ticks", "active_ticks", "recover_ticks"]
const ALWAYS_PRESENT := ["spawn", "stagger", "shutdown"]      # idle needs no entry: it is the pose with no action
const SHAPE_SIZES := {"box": 3, "capsule": 2, "sphere": 1}

var fails: Array[String] = []
var notes: Array[String] = []
var f_node: Node3D = null
var f_body: Dictionary = {}
var f_play: Dictionary = {}
var started := false
var frames := 0
var c_parts := 0
var c_acts := 0
var c_socks := 0
var c_id := ""

func _read(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var v: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	return v if v is Dictionary else {}

func _initialize() -> void:
	var body_path := OS.get_environment("PLAY_BODY")
	if body_path == "":
		print("CHECK_BODY usage: PLAY_BODY=<id.body.json> [PLAY_DATA=<play file>] godot --headless -s res://play/tools/check_body.gd")
		quit(2); return
	var body := _read(body_path)
	if body.is_empty():
		print("CHECK_BODY FAIL: cannot read ", body_path); quit(1); return
	var id := String(body.get("id", ""))
	var data_path := OS.get_environment("PLAY_DATA")
	if data_path == "":
		for c: String in ["res://play/data/machines/%s.machine.json" % id, "res://play/data/%s.play.json" % id]:
			if FileAccess.file_exists(c):
				data_path = c
	var play := _read(data_path)
	if play.is_empty():
		print("CHECK_BODY FAIL: no play data for id '%s' (looked for %s)" % [id, data_path if data_path != "" else "machines/<id>.machine.json and <id>.play.json"]); quit(1); return
	print("CHECK_BODY body %s against play data %s" % [body_path, data_path])

	for k: String in REQUIRED_TOP:
		if not body.has(k):
			fails.append("body file lacks required key '%s'" % k)
	if String(play.get("id", "")) != id:
		fails.append("ids differ: body '%s', play '%s'" % [id, play.get("id", "")])
	var parts: Dictionary = body.get("parts", {})
	var acts: Dictionary = body.get("actions", {})
	var socks: Array = body.get("sockets", [])
	for pn: String in parts.keys():
		var p: Dictionary = parts[pn]
		for k: String in REQUIRED_PART:
			if not p.has(k):
				fails.append("part '%s' lacks required key '%s'" % [pn, k])
		var sh: Dictionary = p.get("shape", {})
		for k: String in REQUIRED_SHAPE:
			if not sh.has(k):
				fails.append("part '%s' shape lacks required key '%s'" % [pn, k])
		var st := String(sh.get("type", ""))
		if sh.has("type") and not SHAPE_SIZES.has(st):
			fails.append("part '%s' has unknown shape type '%s' (box, capsule or sphere)" % [pn, st])
		elif SHAPE_SIZES.has(st) and sh.has("size") and (sh["size"] as Array).size() != SHAPE_SIZES[st]:
			fails.append("part '%s' %s size needs %d numbers (box: full extents x y z; capsule: radius, height, upright; sphere: radius)" % [pn, st, SHAPE_SIZES[st]])
	for an: String in acts.keys():
		for k: String in REQUIRED_ACTION:
			if not (acts[an] as Dictionary).has(k):
				fails.append("action '%s' lacks required key '%s'" % [an, k])

	# part names: every part the play data talks about must exist in the body, and the reverse
	var play_parts := {}
	for sect: String in ["parts", "part_fn", "part_label"]:
		for pn: String in (play.get(sect, {}) as Dictionary).keys():
			play_parts[pn] = true
	var pacts: Dictionary = play.get("actions", {})
	for an: String in pacts.keys():
		var a: Dictionary = pacts[an]
		if String(a.get("needs", "")) != "":
			play_parts[String(a["needs"])] = true
		for nn: String in a.get("needs_none_of", []):
			play_parts[nn] = true
		var sk := String(a.get("socket", ""))
		if sk != "" and not socks.has(sk):
			fails.append("socket '%s' (used by action '%s' in the play data) is not in the body file" % [sk, an])
	if not play_parts.is_empty():
		for pn: String in play_parts.keys():
			if not parts.has(pn):
				fails.append("part '%s' is in the play data but not in the body file" % pn)
		for pn: String in parts.keys():
			if not play_parts.has(pn):
				fails.append("part '%s' is in the body file but not in the play data" % pn)
	else:
		notes.append("the play data names no parts for this actor, so part names were not compared")
	for sk: String in play.get("sockets", []):
		if not socks.has(sk):
			fails.append("socket '%s' is in the play data but not in the body file" % sk)

	# action names and phase lengths
	var wanted := {}        # name -> {phase: ticks} the game really uses
	for an: String in pacts.keys():
		wanted[an] = pacts[an]
	var pres: Dictionary = play.get("presents", {})
	for an: String in pres.keys():
		wanted[an] = pres[an]
	for an: String in ALWAYS_PRESENT:
		if not acts.has(an):
			fails.append("action '%s' is required of every body and is not in the body file" % an)
	for an: String in wanted.keys():
		if not acts.has(an):
			fails.append("action '%s' is in the play data but not in the body file" % an)
			continue
		for ph: String in PHASES:
			if not (wanted[an] as Dictionary).has(ph) or not (acts[an] as Dictionary).has(ph):
				continue
			var used := float(wanted[an][ph]); var made := float(acts[an][ph])
			if made <= 0.0 and used <= 0.0:
				continue
			if made <= 0.0 or used < made * 0.5 or used > made * 2.0:
				fails.append("action '%s' %s: the game runs it for %d, the body was authored for %d (allowed %d to %d)" % [an, ph.trim_suffix("_ticks"), int(used), int(made), int(ceil(made * 0.5)), int(made * 2.0)])
	for an: String in acts.keys():
		if not wanted.has(an) and not ALWAYS_PRESENT.has(an) and an != "idle":
			fails.append("action '%s' is in the body file but not in the play data" % an)

	# movement: play's numbers win; say so when they differ
	var pb: Dictionary = play.get("body", {})
	for k: String in ["max_speed", "turn_rate", "mass"]:
		if pb.has(k) and body.has(k) and not is_equal_approx(float(pb[k]), float(body[k])):
			notes.append("%s: the game uses %s, the body was authored for %s" % [k, str(pb[k]), str(body[k])])
	if pb.has("max_speed") and body.has("max_speed") and float(pb["max_speed"]) > float(body["max_speed"]) * 1.5:
		fails.append("max_speed: the game moves it at %s, more than one and a half times the authored %s, so feet will slide" % [str(pb["max_speed"]), str(body["max_speed"])])

	_check_gaits(body, play)
	_check_feet(body, play)

	c_parts = parts.size(); c_acts = acts.size(); c_socks = socks.size(); c_id = id
	started = true

func _process(_delta: float) -> bool:
	if not started:
		return false
	frames += 1
	if frames < 2:
		return false
	if f_node != null:
		_measure_feet()
	_finish()
	return true

func _finish() -> void:
	print("  parts %d, actions %d, sockets %d" % [c_parts, c_acts, c_socks])
	for n in notes:
		print("  note: ", n)
	for f in fails:
		print("  FAIL: ", f)
	print("CHECK_BODY %s: %s (%d problems)" % [c_id, "FAIL" if fails.size() > 0 else "PASS", fails.size()])
	quit(1 if fails.size() > 0 else 0)


# ---- gaits: play picks its speeds inside a gait the body declares; nobody stretches a walk

func _gaits(body: Dictionary) -> Dictionary:
	if body.has("gaits"):
		return body["gaits"]
	return {"default": {"max_speed": body.get("max_speed", 0.0), "turn_rate": body.get("turn_rate", 0.0)}}

func _play_motion(body: Dictionary, play: Dictionary) -> Dictionary:
	# what the game really asks of the feet: gait name, speed, and the rate the feet must follow in a turn
	var pb: Dictionary = play.get("body", {})
	var speed := float(pb.get("max_speed", body.get("max_speed", 0.0)))
	var turn := float(pb.get("turn_rate", body.get("turn_rate", 0.0)))
	var tn: Dictionary = play.get("turning", {})
	if tn.has("feet_turn_rate"):
		turn = float(tn["feet_turn_rate"])
	var gname := ""
	var g: Dictionary = play.get("gait", {})
	if g.has("in_use") and g.has(String(g["in_use"])):
		var u: Dictionary = g[String(g["in_use"])]
		gname = String(u.get("gait", "")); speed = float(u.get("max_speed", speed)); turn = float(u.get("turn_rate", turn))
	return {"gait": gname, "speed": speed, "turn": turn}

func _check_gaits(body: Dictionary, play: Dictionary) -> void:
	var gaits := _gaits(body)
	var m := _play_motion(body, play)
	var speed: float = m["speed"]; var turn: float = m["turn"]; var gname: String = m["gait"]
	if body.has("gaits") and gname != "" and not gaits.has(gname):
		fails.append("gait '%s' is chosen in the play data but the body declares only %s" % [gname, str(gaits.keys())])
		return
	var fits := ""
	for gn: String in gaits.keys():
		var gd: Dictionary = gaits[gn]
		if gname != "" and gaits.has(gname) and gn != gname:
			continue
		if speed >= float(gd.get("min_speed", 0.0)) and speed <= float(gd.get("max_speed", 0.0)) * 1.5:
			fits = gn
			if turn > float(gd.get("turn_rate", 0.0)) * 1.0001:
				fails.append("turn: the feet are asked to turn at %s rad/s, gait '%s' declares %s" % [str(turn), gn, str(gd.get("turn_rate", 0.0))])
			break
	if fits == "":
		fails.append("speed: the game moves it at %s m/s, which no declared gait covers (%s; each gait covers its min_speed to one and a half times its max_speed)" % [str(speed), JSON.stringify(gaits)])

# ---- feet: measured, not compared

func _check_feet(body: Dictionary, play: Dictionary) -> void:
	var scene_path := OS.get_environment("PLAY_SCENE")
	if scene_path == "":
		notes.append("foot slide not measured (set PLAY_SCENE to the body scene to measure it)")
		return
	var feet: Array = body.get("feet", [])
	if feet.is_empty():
		fails.append("the body file has no 'feet' list of ground-contact sockets, so foot slide cannot be measured")
		return
	var ps: PackedScene = load(scene_path)
	if ps == null:
		fails.append("cannot load the body scene " + scene_path); return
	f_node = ps.instantiate()
	f_body = body; f_play = play
	root.add_child(f_node)

func _measure_feet() -> void:
	var node := f_node
	var body := f_body
	var play := f_play
	var feet: Array = body.get("feet", [])
	if not node.has_method("present"):
		fails.append("the body scene root has no present(state, events, delta)"); return
	var foot_nodes: Array[Node3D] = []
	for fnm: String in feet:
		var fnode := node.find_child(fnm, true, false) as Node3D
		if fnode == null:
			fails.append("foot socket '%s' is not a node in the scene" % fnm); return
		foot_nodes.append(fnode)
	var limit_mm := float(OS.get_environment("PLAY_SLIDE_MM")) if OS.has_environment("PLAY_SLIDE_MM") else 25.0
	var ground := float(body.get("foot_ground_y", 0.03))
	var m := _play_motion(body, play)
	var gaits := _gaits(body)
	var part_state := {}
	for pn: String in (body.get("parts", {}) as Dictionary).keys():
		part_state[pn] = {"hp": 1.0, "attached": true}
	var dt := 1.0 / 60.0
	var worst := 0.0; var worst_at := ""
	var cases: Array = []       # [label, speed, turn rate]
	for gn: String in gaits.keys():
		var top := float(gaits[gn].get("max_speed", 0.0))
		var lo := float(gaits[gn].get("min_speed", 0.0))
		for k in 7:
			var sp := lerpf(lo, top * 1.5, float(k) / 6.0)
			cases.append(["%s at %.2f m/s" % [gn, sp], sp, 0.0])
		cases.append(["%s turning at %.2f rad/s" % [gn, float(gaits[gn].get("turn_rate", 0.0))], top * 0.5, float(gaits[gn].get("turn_rate", 0.0))])
	cases.append(["as played: %.2f m/s" % float(m["speed"]), float(m["speed"]), 0.0])
	cases.append(["as played: turning at %.2f rad/s" % float(m["turn"]), float(m["speed"]) * 0.5, float(m["turn"])])
	for c: Array in cases:
		var pos := Vector3.ZERO; var yaw := 0.0; var t := 0.0
		var prev: Array[Vector3] = []
		var case_worst := 0.0
		for f in 150:
			var fwd := Vector3(sin(yaw), 0.0, cos(yaw))
			var st := {"pos": pos, "vel": fwd * float(c[1]), "facing": yaw, "aim": pos + fwd * 8.0, "aim_weight": 0.0, "action": &"idle",
				"action_phase": &"active", "action_t": 0.0, "parts": part_state, "alive": true, "seed": 1, "time": t, "frame_dt": dt}
			node.call("present", st, [], dt)
			var now: Array[Vector3] = []
			for fnode in foot_nodes:
				now.append(fnode.global_position)
			if f >= 30 and prev.size() == now.size():       # the first half second lets the gait settle
				for j in now.size():
					if now[j].y <= ground and prev[j].y <= ground:
						var d := Vector2(now[j].x - prev[j].x, now[j].z - prev[j].z).length() * 1000.0
						case_worst = maxf(case_worst, d)
			prev = now
			pos += fwd * float(c[1]) * dt; yaw += float(c[2]) * dt; t += dt
		print("  feet: %-34s worst slide %.1f mm in a frame" % [c[0], case_worst])
		if case_worst > worst:
			worst = case_worst; worst_at = c[0]
	node.queue_free()
	if worst > limit_mm:
		fails.append("foot slide: %.1f mm in one frame (%s), limit %.1f mm" % [worst, worst_at, limit_mm])
	else:
		notes.append("foot slide worst %.1f mm in one frame (%s), limit %.1f mm" % [worst, worst_at, limit_mm])
