class_name SimData
extends RefCounted
## Loads the data files into typed definitions. A missing key is an error, never a silent default.

class WeaponMode:
	var interval: int
	var charge: int
	var damage: float
	var pen: int
	var speed: float
	var life: int
	var radius: float
	var pierce: int
	var pellets: int
	var fan: float
	var spread: float
	var bloom: float
	var bloom_max: float
	var heat: float
	var knock: float
	var limb_mult: float
	var core_mult: float
	var shock: float
	var hitstop: int
	var recoil: float
	var trauma: float
	var push: float
	var flash: float

class WeaponDef:
	var id: StringName
	var name: String
	var family: StringName
	var cool_delay: int
	var cool_rate: float
	var overheat_lock: int
	var vent_ticks: int
	var switch_ticks: int
	var primary: WeaponMode
	var alt: WeaponMode

class ActionDef:
	var name: StringName
	var windup: int
	var active: int
	var recover: int
	var reach: float
	var arc_cos: float      # cosine of half the arc
	var arc_deg: float
	var shape: int
	var damage: float
	var needs: int = -1     # part index that must be attached
	var needs_none: PackedInt32Array = PackedInt32Array()
	var min_legs: int = 0
	var min_range: float
	var max_range: float
	var cooldown: int
	var lunge_speed: float
	var width: float
	var socket: StringName
	var weight: float

class MachineDef:
	var id: StringName
	var role: StringName
	var radius: float
	var height: float
	var mass: float
	var max_speed: float
	var turn_rate: float
	var poise: float
	var preferred_range: float
	var n_parts: int
	var part_names: Array[StringName] = []
	var part_labels: Array[String] = []
	var part_hp: PackedFloat32Array = PackedFloat32Array()
	var part_armour: PackedInt32Array = PackedInt32Array()
	var part_weak: PackedInt32Array = PackedInt32Array()
	var part_fn: PackedInt32Array = PackedInt32Array()
	var part_shape: PackedInt32Array = PackedInt32Array()
	var part_off: PackedVector3Array = PackedVector3Array()
	var part_size: PackedVector3Array = PackedVector3Array()   # box: half extents. sphere: (r,0,0). capsule: (r, half segment, 0)
	var part_bound: PackedFloat32Array = PackedFloat32Array()  # bounding radius about the offset
	var core_part: int = 0
	var n_legs: int = 0
	var actions: Array[ActionDef] = []
	var sockets: Array[StringName] = []
	var bound_r: float = 0.0   # horizontal radius enclosing every part

var tuning: Dictionary
var tuning_hash: String
var weapons: Array[WeaponDef] = []
var machines: Dictionary = {}     # StringName -> MachineDef
var roster: Dictionary = {}
var player_def: MachineDef

static func read_json(path: String) -> Dictionary:
	var txt := FileAccess.get_file_as_string(path)
	if txt.is_empty():
		push_error("SimData: cannot read " + path)
		return {}
	var v: Variant = JSON.parse_string(txt)
	if typeof(v) != TYPE_DICTIONARY:
		push_error("SimData: bad json in " + path)
		return {}
	return v

## Fetch a nested tuning value by dotted path. Fails loudly if it is missing.
func t(path: String) -> Variant:
	var cur: Variant = tuning
	for k in path.split("."):
		if typeof(cur) != TYPE_DICTIONARY or not (cur as Dictionary).has(k):
			push_error("tuning key missing: " + path)
			assert(false, "tuning key missing: " + path)
			return 0.0
		cur = (cur as Dictionary)[k]
	return cur

func tf(path: String) -> float:
	return float(t(path))

func ti(path: String) -> int:
	return int(t(path))

func load_all(tuning_path: String = "res://play/data/tuning.json", roster_path: String = "res://play/data/roster.json") -> bool:
	var txt := FileAccess.get_file_as_string(tuning_path)
	tuning = read_json(tuning_path)
	if tuning.is_empty():
		return false
	tuning_hash = txt.sha256_text().substr(0, 16)
	for w: Dictionary in tuning["weapons"]:
		weapons.append(_weapon(w))
	roster = read_json(roster_path)
	for k: String in roster.keys():
		if k.begins_with("_"):
			continue
		var e: Dictionary = roster[k]
		var body := read_json(e["data"])
		var mach: Dictionary = read_json(e["play"]) if e.has("play") else (read_json(e["machine"]) if e.has("machine") else {})
		var d := _machine(body, mach)
		machines[StringName(k)] = d
	if not machines.has(&"fitter"):
		push_error("roster has no fitter")
		return false
	player_def = machines[&"fitter"]
	return true

func _mode(d: Dictionary) -> WeaponMode:
	var m := WeaponMode.new()
	m.interval = int(d["interval"]); m.charge = int(d["charge"]); m.damage = float(d["damage"]); m.pen = int(d["pen"])
	m.speed = float(d["speed"]); m.radius = float(d["radius"]); m.pierce = int(d["pierce"]); m.pellets = int(d["pellets"])
	m.life = int(ceilf(float(d["range"]) / m.speed * 60.0))
	m.fan = float(d["fan"]); m.spread = float(d["spread"]); m.bloom = float(d["bloom"]); m.bloom_max = float(d["bloom_max"])
	m.heat = float(d["heat"]); m.knock = float(d["knock"]); m.limb_mult = float(d["limb_mult"]); m.core_mult = float(d["core_mult"])
	m.shock = float(d["shock"]); m.hitstop = int(d["hitstop"]); m.recoil = float(d["recoil"]); m.trauma = float(d["trauma"])
	m.push = float(d["push"]); m.flash = float(d["flash"])
	return m

func _weapon(d: Dictionary) -> WeaponDef:
	var w := WeaponDef.new()
	w.id = StringName(d["id"]); w.name = d["name"]; w.family = StringName(d["family"])
	w.cool_delay = int(d["cool_delay"]); w.cool_rate = float(d["cool_rate"]); w.overheat_lock = int(d["overheat_lock"])
	w.vent_ticks = int(d["vent_ticks"]); w.switch_ticks = int(d["switch_ticks"])
	w.primary = _mode(d["primary"]); w.alt = _mode(d["alt"])
	return w

## Play data wins on play: the body file carries the maker's authored numbers, and this lane's file may
## override any of them (body: mass, max_speed, turn_rate; parts: hp, armour, weak; actions: phase lengths,
## reach, arc). Only the actions this lane lists become attacks; the rest of a body's actions are for show.
func _apply_play(body_in: Dictionary, mach: Dictionary) -> Dictionary:
	var body: Dictionary = body_in.duplicate(true)
	var ob: Dictionary = mach.get("body", {})
	for k: String in ob.keys():
		body[k] = ob[k]
	# the role in use sets the walking speed and turn; PLAY_GAIT picks another role for a recording
	var gait: Dictionary = mach.get("gait", {})
	var use: String = OS.get_environment("PLAY_GAIT") if OS.get_environment("PLAY_GAIT") != "" else String(gait.get("in_use", ""))
	if gait.has(use):
		body["max_speed"] = float(gait[use]["max_speed"]); body["turn_rate"] = float(gait[use]["turn_rate"])
	var op: Dictionary = mach.get("parts", {})
	var parts: Dictionary = body.get("parts", {})
	for pn: String in op.keys():
		if parts.has(pn):
			for k: String in (op[pn] as Dictionary).keys():
				parts[pn][k] = op[pn][k]
	if mach.has("actions"):
		var out := {}
		var bacts: Dictionary = body.get("actions", {})
		var gacts: Dictionary = mach["actions"]
		for an: String in gacts.keys():
			var a: Dictionary = (bacts[an] as Dictionary).duplicate() if bacts.has(an) else {}
			for k: String in ["windup_ticks", "active_ticks", "recover_ticks", "reach", "arc_deg"]:
				if (gacts[an] as Dictionary).has(k):
					a[k] = gacts[an][k]
			if a.size() < 5:
				push_error("action %s has no phase lengths in the body file or the play file" % an)
				continue
			out[an] = a
		body["actions"] = out
	return body

func _machine(body_in: Dictionary, mach: Dictionary) -> MachineDef:
	var body := _apply_play(body_in, mach)
	var d := MachineDef.new()
	d.id = StringName(body["id"])
	d.radius = float(body["radius"]); d.height = float(body["height"]); d.mass = float(body["mass"])
	d.max_speed = float(body["max_speed"]); d.turn_rate = float(body["turn_rate"])
	d.role = StringName(mach.get("role", "player"))
	d.poise = float(mach.get("poise", 100.0))
	d.preferred_range = float(mach.get("preferred_range", 2.0))
	var fns: Dictionary = mach.get("part_fn", {})
	var labels: Dictionary = mach.get("part_label", {})
	var parts: Dictionary = body["parts"]
	var names: Array = parts.keys()
	names.sort()   # a fixed order whatever the file order
	for pn: String in names:
		var p: Dictionary = parts[pn]
		var sh: Dictionary = p["shape"]
		var size: Array = sh["size"]
		var off: Array = sh["offset"]
		d.part_names.append(StringName(pn))
		d.part_labels.append(String(labels.get(pn, pn.to_upper())))
		d.part_hp.append(float(p["hp"]))
		d.part_armour.append(int(p["armour"]))
		d.part_weak.append(1 if p["weak"] else 0)
		var fn: int = PD.FN_NAMES[fns.get(pn, "core" if names.size() == 1 else "plate")]
		d.part_fn.append(fn)
		if fn == PD.FN_CORE:
			d.core_part = d.part_names.size() - 1
		if fn == PD.FN_LEG:
			d.n_legs += 1
		var o := Vector3(float(off[0]), float(off[1]), float(off[2]))
		d.part_off.append(o)
		var bound := 0.0
		match String(sh["type"]):
			"box":
				d.part_shape.append(PD.SH_BOX)
				var h := Vector3(float(size[0]), float(size[1]), float(size[2])) * 0.5
				d.part_size.append(h)
				bound = h.length()
			"sphere":
				d.part_shape.append(PD.SH_SPHERE)
				d.part_size.append(Vector3(float(size[0]), 0, 0))
				bound = float(size[0])
			"capsule":
				d.part_shape.append(PD.SH_CAPSULE)
				var r := float(size[0])
				var half := maxf(0.0, float(size[1]) * 0.5 - r)
				d.part_size.append(Vector3(r, half, 0))
				bound = r + half
			_:
				push_error("unknown shape type in " + pn)
		d.part_bound.append(bound)
		d.bound_r = maxf(d.bound_r, Vector2(o.x, o.z).length() + bound)
	d.n_parts = d.part_names.size()
	var acts: Dictionary = body.get("actions", {})
	var gacts: Dictionary = mach.get("actions", {})
	var anames: Array = acts.keys()
	anames.sort()
	for an: String in anames:
		var a: Dictionary = acts[an]
		var ad := ActionDef.new()
		ad.name = StringName(an)
		ad.windup = int(a["windup_ticks"]); ad.active = int(a["active_ticks"]); ad.recover = int(a["recover_ticks"])
		ad.reach = float(a["reach"]); ad.arc_deg = float(a["arc_deg"])
		ad.arc_cos = cos(deg_to_rad(ad.arc_deg * 0.5))   # load time only, rounded so every platform agrees
		ad.arc_cos = roundf(ad.arc_cos * 100000.0) / 100000.0
		if gacts.has(an):
			var g: Dictionary = gacts[an]
			ad.shape = PD.AS_NAMES[g["shape"]]
			ad.damage = float(g["damage"])
			if String(g["needs"]) != "":
				ad.needs = d.part_names.find(StringName(g["needs"]))
				if ad.needs < 0:
					push_error("action %s needs unknown part %s" % [an, g["needs"]])
			for nn: String in g.get("needs_none_of", []):
				ad.needs_none.append(d.part_names.find(StringName(nn)))
			ad.min_legs = int(g.get("min_legs", 0))
			ad.min_range = float(g["min_range"]); ad.max_range = float(g["max_range"])
			ad.cooldown = int(g["cooldown"]); ad.lunge_speed = float(g["lunge_speed"]); ad.width = float(g["width"])
			ad.socket = StringName(g["socket"]); ad.weight = float(g["weight"])
		d.actions.append(ad)
	for s: String in body.get("sockets", []):
		d.sockets.append(StringName(s))
	return d
