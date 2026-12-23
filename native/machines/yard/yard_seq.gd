class_name YardSeq
extends RefCounted
## Scripted state sequences for the machine yard: a tiny deterministic puppet "simulation" that
## produces exactly what the real one will hand a body (body contract v1), at 60 ticks a second.

const DT := 1.0 / 60.0
var frames: Array = []            # each: {"state": Dictionary, "events": Array}
var body: Dictionary
var pos := Vector3.ZERO
var vel := Vector3.ZERO
var facing := 0.0
var omega := 0.0
var time := 0.0
var parts := {}
var alive := true
var aim_mode := "none"            # none | ahead | point | orbit
var aim_point := Vector3.ZERO
var aim_w := 0.0
var aim_w_target := 0.0
var seed_i := 7
var accel := 3.5
var turn_accel := 5.0
var _pending: Array = []

func _init(body_json: Dictionary, seed_value := 7) -> void:
	body = body_json
	seed_i = seed_value
	for g in body["parts"].keys():
		parts[g] = {"hp": 1.0, "attached": true}

func _aim() -> Vector3:
	var f := Basis(Vector3.UP, facing)
	match aim_mode:
		"point": return aim_point
		"orbit": return pos + Vector3(sin(time * 0.9) * 5.0, 1.0, cos(time * 0.9) * 5.0)
		"sweep": return pos + f * Vector3(sin(time * 1.3) * 4.0, 1.0 + sin(time * 0.7) * 0.6, 5.0)
	return pos + f * Vector3(0, 1.0, 6.0)

func _emit(action := &"idle", phase := &"windup", t := 0.0) -> void:
	var p := {}
	for g in parts.keys(): p[g] = parts[g].duplicate()
	frames.append({"state": {"pos": pos, "vel": vel, "facing": facing, "aim": _aim(), "aim_weight": aim_w, "action": action,
		"action_phase": phase, "action_t": t, "parts": p, "alive": alive, "seed": seed_i, "time": time}, "events": _pending})
	_pending = []

func _step(v_cmd: Vector3, w_cmd: float) -> void:
	var world_cmd := Basis(Vector3.UP, facing) * v_cmd
	vel = vel.move_toward(world_cmd, accel * DT)
	omega = move_toward(omega, w_cmd, turn_accel * DT)
	pos += vel * DT
	facing = wrapf(facing + omega * DT, -PI, PI)
	aim_w = move_toward(aim_w, aim_w_target, DT * 3.0)
	time += DT

## Move for 'secs' with a commanded velocity in the machine's own frame (x left, z forward) and turn rate.
func go(secs: float, v_local := Vector3.ZERO, w := 0.0) -> YardSeq:
	for i in int(round(secs * 60.0)):
		_step(v_local, w)
		_emit()
	return self

func hostile(on: bool, mode := "ahead", point := Vector3.ZERO) -> YardSeq:
	aim_w_target = 1.0 if on else 0.0
	aim_mode = mode; aim_point = point
	return self

func act(name: String, v_local := Vector3.ZERO) -> YardSeq:
	var a: Dictionary = body["actions"][name]
	for ph in [[&"windup", int(a["windup_ticks"])], [&"active", int(a["active_ticks"])], [&"recover", int(a["recover_ticks"])]]:
		for i in ph[1]:
			# a lunge is driven the way a fight drives it: full speed for the active ticks, nothing either side
			var lunge := float(a.get("lunge_speed", 0.0))
			if lunge > 0.0:
				vel = Basis(Vector3.UP, facing) * Vector3(0, 0, lunge) if ph[0] == &"active" else Vector3.ZERO
				_step(vel * Basis(Vector3.UP, facing), 0.0)
			else:
				_step(v_local, 0.0)
			_emit(StringName(name), ph[0], float(i) / float(maxi(1, ph[1] - 1)) if ph[1] > 1 else 1.0)
	return self

func hit(part: String, dir: Vector3, force: float, hp := -1.0) -> YardSeq:
	if hp >= 0.0: parts[part]["hp"] = hp
	_pending.append({"type": "hit", "part": part, "pos": pos + Vector3(0, 1, 0), "dir": dir, "force": force})
	return self

func detach(part: String, dir: Vector3, force: float) -> YardSeq:
	parts[part] = {"hp": 0.0, "attached": false}
	_pending.append({"type": "detach", "part": part, "dir": dir, "force": force})
	return self

func die(dir: Vector3, force: float) -> YardSeq:
	alive = false
	_pending.append({"type": "die", "dir": dir, "force": force})
	return self

func rest(secs: float) -> YardSeq:
	## Dead or not, time passes with no commands.
	for i in int(round(secs * 60.0)):
		if alive: _step(Vector3.ZERO, 0.0)
		else: time += DT
		_emit()
	return self

# ------------------------------------------------------------------ the catalogue

static func names_for(body_json: Dictionary) -> Array:
	var out := ["idle", "walk_slow", "walk_mid", "walk_fast", "turn_place", "arc", "start_stop", "strafe", "reverse", "aim_track", "stagger", "gate", "show"]
	for a in body_json["actions"].keys():
		if a != "stagger": out.append("act_" + a)
	for g in body_json["parts"].keys():
		if g != "body": out.append("lose_" + g)
	for d in ["front", "back", "left", "right"]:
		out.append("die_" + d)
	out.append("die_walking")
	return out

static func build(name: String, body_json: Dictionary, seed_value := 7) -> YardSeq:
	var s := YardSeq.new(body_json, seed_value)
	var vmax: float = body_json["max_speed"]
	var F := Vector3(0, 0, 1)
	var actions: Array = body_json["actions"].keys()
	actions.erase("stagger")
	match name:
		"idle": s.go(8.0)
		"walk_slow": s.go(1.0).go(7.0, F * vmax * 0.25).go(2.5)
		"walk_mid": s.go(0.5).go(7.0, F * vmax * 0.55).go(2.5)
		"walk_fast": s.go(0.5).go(7.0, F * vmax).go(3.0)
		"turn_place": s.go(0.5).go(4.0, Vector3.ZERO, body_json["turn_rate"] * 0.7).go(1.5).go(4.0, Vector3.ZERO, -body_json["turn_rate"]).go(2.5)
		"arc": s.go(0.5).go(8.0, F * vmax * 0.5, 0.55).go(2.0)
		"start_stop":
			for i in 4: s.go(1.6, F * vmax * 0.9).go(1.4)
			s.go(1.5)
		"strafe": s.go(0.5).go(4.0, Vector3(vmax * 0.35, 0, 0)).go(1.0).go(4.0, Vector3(-vmax * 0.35, 0, 0)).go(2.5)
		"reverse": s.go(0.5).go(4.0, -F * vmax * 0.4).go(2.5)
		"aim_track":
			s.go(1.0).hostile(true, "orbit").go(9.0, F * vmax * 0.3).hostile(true, "sweep").go(5.0).hostile(false).go(2.0)
		"stagger":
			s.go(1.0, F * vmax * 0.4).hit("body", Vector3(0.6, 0, -0.8), 2200.0).act("stagger").go(1.5).hit("body", Vector3(-1, 0, 0), 3000.0).act("stagger").go(2.5)
		"show":
			# every action once, for a ten-second clip: walk, turn, slam, lance, charge, stagger, shut down
			s.go(0.2).go(1.0, F * vmax * 0.6).go(0.9, F * vmax * 0.3, float(body_json["turn_rate"]) * 0.7)
			s.hostile(true, "ahead").go(0.9)
			s.act("slam").act("lance").act("ram").act("stagger").go(0.3).act("shutdown")
		"gate":
			# walk, turn, strike, lose a leg and carry on, collapse: ten seconds
			s.go(0.3).go(1.9, F * vmax * 0.55).go(1.4, F * vmax * 0.3, minf(1.5, float(body_json["turn_rate"])))
			s.hostile(true, "ahead").go(0.5)
			s.act(actions[0])
			s.hit("leg_fr", Vector3(-0.7, 0, -0.7), 1800.0, 0.25).go(0.35, F * 0.2)
			s.detach("leg_fr", Vector3(-0.8, 0.2, 0.4), 2600.0).go(2.3, F * vmax * 0.35)
			s.hit("pack", Vector3(0, 0, 1), 2600.0, 0.2).go(0.25, F * vmax * 0.3)
			s.die(Vector3(0.3, 0, 1), 2400.0).rest(1.5)
		_:
			if name.begins_with("act_"):
				var a := name.trim_prefix("act_")
				# starting up opens a machine's life and shutting down ends it: neither is entered from or left to a stand
				if a == "spawn": return s.act(a).go(3.0)
				if a == "shutdown": return s.go(1.5).act(a)
				s.go(0.8).hostile(true, "point", Vector3(1.0, 1.0, 5.0)).go(0.8).act(a).go(1.2)
				s.hostile(true, "point", Vector3(-1.6, 1.0, 4.0)).go(0.6).act(a).go(0.4)
				s.hostile(false).go(2.5)
			elif name.begins_with("lose_"):
				var g := name.trim_prefix("lose_")
				# a machine that has lost a leg is driven within what its data file says it can still do
				var turn_after := 1.0
				var crip := 0.5
				if g.begins_with("leg_"):
					crip = minf(0.5, float(body_json.get("degraded", {}).get("leg_lost", {}).get("max_speed", 1.0)))
				if g.begins_with("leg_"):
					turn_after = minf(1.0, float(body_json["turn_rate"]) * float(body_json.get("degraded", {}).get("leg_lost", {}).get("turn_rate", 1.0)))
				s.go(0.5).go(2.5, F * vmax * 0.5)
				s.hit(g, Vector3(0.5, 0, -0.8), 1500.0, 0.6).go(1.5, F * vmax * 0.5)
				s.hit(g, Vector3(-0.5, 0, -0.8), 1500.0, 0.25).go(2.5, F * vmax * crip)
				s.detach(g, Vector3(0.6, 0.3, -0.5), 2400.0).go(4.0, F * vmax * minf(crip, 0.45)).go(1.0, Vector3.ZERO, turn_after).go(2.5)
			elif name == "die_walking":
				s.go(0.3).go(2.5, F * vmax * 0.8).die(Vector3(0, 0, -1), 3000.0).rest(7.0)
			elif name.begins_with("die_"):
				var d: Vector3 = {"front": Vector3(0, 0, -1), "back": Vector3(0, 0, 1), "left": Vector3(-1, 0, 0), "right": Vector3(1, 0, 0)}[name.trim_prefix("die_")]
				s.go(1.0).die(d, 2600.0).rest(7.0)
			else:
				push_error("unknown sequence " + name)
	return s
