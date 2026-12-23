extends SceneTree
## check_body.gd: does a body file plug into the play data for the same actor?
##
##   PLAY_BODY=<path to id.body.json> [PLAY_DATA=<path to play file>] godot --headless -s res://play/tools/check_body.gd
##
## Paths may be res:// or absolute. Without PLAY_DATA the play file is found from the body's id:
## res://play/data/machines/<id>.machine.json, then res://play/data/<id>.play.json.
## Fails (exit 1) on: a part, action or socket name one side has and the other lacks; a missing required key;
## a phase the game runs at less than half or more than double the length the body was authored for.
## Body contract version 1.1. Settings come from the environment because command-line arguments are taken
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

func _read(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var v: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	return v if v is Dictionary else {}

func _init() -> void:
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

	print("  parts %d, actions %d, sockets %d" % [parts.size(), acts.size(), socks.size()])
	for n in notes:
		print("  note: ", n)
	for f in fails:
		print("  FAIL: ", f)
	print("CHECK_BODY %s: %s (%d problems)" % [id, "FAIL" if fails.size() > 0 else "PASS", fails.size()])
	quit(1 if fails.size() > 0 else 0)
