extends Node3D
## Stand-in body: simple shapes built from a <id>.body.json, implementing version 1 of the body contract.
## It only shows what it is told. Poses are a pure function of the state; history is used only for
## flashes, springs and debris, all of which settle.

signal footfall(pos: Vector3, weight: float)
signal servo(part: StringName, effort: float)
signal spark(pos: Vector3, dir: Vector3)

@export var data_path: String = ""

const C_BODY := Color(0.62, 0.64, 0.66)
const C_LIMB := Color(0.44, 0.46, 0.5)
const C_TOOL := Color(0.75, 0.6, 0.12)
const C_WEAK := Color(1.0, 0.55, 0.08)
const C_PLAYER := Color(0.82, 0.84, 0.86)

var rig: Node3D
var part_nodes: Dictionary = {}       # name -> Node3D (pivot at the part's rest offset)
var part_mats: Dictionary = {}        # name -> StandardMaterial3D
var part_base: Dictionary = {}        # name -> Color
var part_rest: Dictionary = {}        # name -> Vector3
var part_flash: Dictionary = {}       # name -> seconds left
var part_weak: Dictionary = {}
var debris: Dictionary = {}           # name -> [node, velocity, spin, life]
var is_player := false
var gun: Node3D
var head: Node3D
var max_speed := 4.0
var collapse := 0.0
var kick := 0.0
var lurch := 0.0                      # 1 when a leg has just gone, decays: the machine drops, then re-plants
var lurch_side := 0.0
var frame_dt := 0.0                   # unscaled frame time when the game sends it, so thrown parts leave during a freeze
var last_step := 0.0
var actions: Dictionary = {}
var died_with: Dictionary = {}       # parts thrown off by the death itself
var debris_heat: Dictionary = {}     # name -> seconds of glow left

func _ready() -> void:
	var d: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(data_path))
	is_player = d["id"] == "fitter"
	max_speed = float(d["max_speed"])
	actions = d.get("actions", {})
	rig = Node3D.new()
	add_child(rig)
	var parts: Dictionary = d["parts"]
	for pn: String in parts.keys():
		var p: Dictionary = parts[pn]
		var sh: Dictionary = p["shape"]
		var off := Vector3(sh["offset"][0], sh["offset"][1], sh["offset"][2])
		var piv := Node3D.new()
		piv.name = pn
		piv.position = off
		rig.add_child(piv)
		var mi := MeshInstance3D.new()
		match String(sh["type"]):
			"box":
				var bm := BoxMesh.new(); bm.size = Vector3(sh["size"][0], sh["size"][1], sh["size"][2]); mi.mesh = bm
			"sphere":
				var sm := SphereMesh.new(); sm.radius = sh["size"][0]; sm.height = sh["size"][0] * 2.0; sm.radial_segments = 16; sm.rings = 8; mi.mesh = sm
			"capsule":
				var cm := CapsuleMesh.new(); cm.radius = sh["size"][0]; cm.height = sh["size"][1]; cm.radial_segments = 12; cm.rings = 4; mi.mesh = cm
		var col := C_BODY
		if is_player: col = C_PLAYER
		elif pn.begins_with("leg"): col = C_LIMB
		elif pn.begins_with("arm"): col = C_TOOL
		if p["weak"]: col = C_WEAK
		var m := StandardMaterial3D.new()
		m.albedo_color = col
		m.roughness = 0.55
		m.metallic = 0.3
		m.emission_enabled = true
		m.emission = col if p["weak"] else Color.BLACK
		m.emission_energy_multiplier = 1.6 if p["weak"] else 0.0
		mi.material_override = m
		piv.add_child(mi)
		part_nodes[pn] = piv; part_mats[pn] = m; part_base[pn] = col; part_rest[pn] = off; part_flash[pn] = 0.0; part_weak[pn] = bool(p["weak"])
		if pn.begins_with("leg"):
			# a strut from the chassis to the leg so it reads as a limb
			var st := MeshInstance3D.new()
			var sb := BoxMesh.new(); sb.size = Vector3(absf(off.x) - 0.45, 0.16, 0.16); st.mesh = sb
			st.position = Vector3(-signf(off.x) * (absf(off.x) - 0.45) * 0.5, 0.5, -signf(off.z) * 0.25)
			st.material_override = m
			piv.add_child(st)
		if pn.begins_with("arm"):
			var st2 := MeshInstance3D.new()
			var sb2 := BoxMesh.new(); sb2.size = Vector3(0.18, 0.18, 0.7); st2.mesh = sb2
			st2.position = Vector3(0, 0.1, -0.75)
			st2.material_override = m
			piv.add_child(st2)
	if is_player:
		var hm := MeshInstance3D.new()
		var hs := SphereMesh.new(); hs.radius = 0.17; hs.height = 0.34; hm.mesh = hs
		var hmat := StandardMaterial3D.new(); hmat.albedo_color = Color(1.0, 0.45, 0.05); hmat.emission_enabled = true; hmat.emission = Color(1.0, 0.4, 0.05); hmat.emission_energy_multiplier = 0.8
		hm.material_override = hmat
		hm.position = Vector3(0, 1.02, 0)
		part_nodes["torso"].add_child(hm)
		head = hm
		gun = Node3D.new()
		gun.position = Vector3(0.22, 0.35, 0.1)
		part_nodes["torso"].add_child(gun)
		var gm := MeshInstance3D.new()
		var gb := BoxMesh.new(); gb.size = Vector3(0.12, 0.16, 0.85); gm.mesh = gb
		var gmat := StandardMaterial3D.new(); gmat.albedo_color = Color(0.12, 0.13, 0.15); gmat.metallic = 0.6; gmat.roughness = 0.4
		gm.material_override = gmat
		gm.position = Vector3(0, 0, 0.3)
		gun.add_child(gm)
	else:
		head = part_nodes.get("head", null)
		if head:
			var eye := MeshInstance3D.new()
			var eb := BoxMesh.new(); eb.size = Vector3(0.3, 0.1, 0.12); eye.mesh = eb
			var em := StandardMaterial3D.new(); em.albedo_color = Color(0.1, 0.1, 0.1); em.emission_enabled = true; em.emission = Color(1.0, 0.2, 0.1); em.emission_energy_multiplier = 3.0
			eye.material_override = em
			eye.position = Vector3(0, 0, 0.27)
			head.add_child(eye)

func _ease(t: float) -> float:
	return t * t * (3.0 - 2.0 * t)

func present(state: Dictionary, events: Array, delta: float) -> void:
	var pos: Vector3 = state["pos"]
	var facing: float = state["facing"]
	var action: StringName = state["action"]
	var phase: StringName = state["action_phase"]
	var at: float = state["action_t"]
	var alive: bool = state["alive"]
	var vel: Vector3 = state["vel"]
	var time: float = state["time"]
	var sd: int = state["seed"]
	var parts: Dictionary = state["parts"]
	position = pos
	rotation.y = facing
	frame_dt = float(state.get("frame_dt", delta))
	# ---- one-shot events: flashes, debris, recoil
	for e: Dictionary in events:
		match String(e["type"]):
			"hit":
				part_flash[e["part"]] = 1.0      # one drawn frame for an ordinary hit, so a stream of hits never paints the machine white
				spark.emit(e["pos"], e["dir"])
			"detach":
				_detach(e["part"], e["dir"], e["force"])
				if String(e["part"]).begins_with("leg_") and part_rest.has(e["part"]):
					lurch = 1.0
					lurch_side = signf((part_rest[e["part"]] as Vector3).x)
			"fire":
				kick = 1.0
			"die":
				for pn: String in part_nodes.keys():
					part_flash[pn] = 2.0
					# whatever is still bolted on, apart from the chassis, is thrown clear
					if not is_player and pn != "body" and parts.has(pn) and parts[pn]["attached"] and not debris_live(pn):
						_detach(pn, e["dir"], float(e["force"]) + 0.6)
						died_with[pn] = true
	kick = maxf(0.0, kick - delta * 14.0)
	# ---- whole-body pose
	var speed := Vector2(vel.x, vel.z).length()
	var gait := (pos.x * 1.7 + pos.z * 1.9)
	var move_amt := clampf(speed / maxf(max_speed, 0.1), 0.0, 1.0)
	var y := 0.0
	var pitch := 0.0
	var roll := 0.0
	var fwd := 0.0
	var squash := 1.0
	if is_player:
		y = absf(sin(gait * 2.2)) * 0.05 * move_amt
		pitch = move_amt * 0.12
		if action == &"dodge":
			var k := sin(at * PI) if phase == &"active" else 0.0
			pitch = 0.2 + k * 0.9
			squash = 1.0 - k * 0.3
			y = -k * 0.1
		if not alive:
			pitch = -1.45
			y = 0.1
	else:
		y = sin(gait * 1.5) * 0.04 * move_amt
		roll = sin(gait * 0.75) * 0.03 * move_amt
		# missing legs: sag towards the gaps
		for pn: String in part_nodes.keys():
			if pn.begins_with("leg") and not parts[pn]["attached"]:
				var r: Vector3 = part_rest[pn]
				roll += -signf(r.x) * 0.11
				pitch += signf(r.z) * 0.09
				y -= 0.13
		match action:
			&"spawn":
				y -= (1.0 - _ease(at)) * 1.1
			&"stagger":
				pitch += sin(time * 41.0 + sd) * 0.05 - 0.16 * (1.0 - at)
				roll += sin(time * 53.0 + sd * 2.0) * 0.05
				y -= 0.12 * (1.0 - at)
			&"shutdown":
				y -= 0.5 * _ease(at)
				pitch += 0.2 * _ease(at)
			&"idle":
				pass
			_:
				if phase == &"windup":
					var w := _ease(at)
					pitch -= 0.16 * w
					fwd = -0.35 * w
					y += 0.1 * w
				elif phase == &"active":
					pitch += 0.2
					fwd = 0.5
					y -= 0.08
				elif phase == &"recover":
					pitch += 0.2 * (1.0 - _ease(at))
					fwd = 0.5 * (1.0 - _ease(at))
		if not alive:
			y = -0.62
			pitch = 0.16 + float(sd % 7) * 0.02
			roll = (float(sd % 5) - 2.0) * 0.07
	# dead bodies drop on a spring so the fall has weight, then rest
	var target_c := 0.0 if alive else 1.0
	collapse = lerpf(collapse, target_c, 1.0 - exp(-delta * 9.0))
	var c := collapse if not alive else 0.0
	if not alive:
		rig.position = Vector3(0, y * c, 0)
		rig.rotation = Vector3(pitch * c, 0, roll * c)
	else:
		# losing a leg: a sharp drop towards the gap, an overshoot back, then the settled sag above takes over
		lurch = maxf(0.0, lurch - delta * 2.6)
		var lk := lurch * lurch * sin(lurch * 9.0)
		rig.position = Vector3(0, y - 0.22 * lurch * lurch, fwd)
		rig.rotation = Vector3(pitch + 0.12 * lk, 0, roll + 0.28 * lk * lurch_side)
	rig.scale = Vector3(1.0 / sqrt(squash), squash, 1.0 / sqrt(squash))
	# ---- parts
	for pn: String in part_nodes.keys():
		var node: Node3D = part_nodes[pn]
		var ps: Dictionary = parts[pn]
		var on: bool = ps["attached"] and not died_with.has(pn)
		node.visible = on
		if not on:
			continue
		var rest: Vector3 = part_rest[pn]
		var p := rest
		var rx := 0.0
		if not is_player and alive:
			if pn.begins_with("leg"):
				var ph := gait * 1.5 + (0.0 if (rest.x > 0.0) == (rest.z > 0.0) else PI)
				p.y += maxf(0.0, sin(ph)) * 0.16 * move_amt
				p.z += cos(ph) * 0.12 * move_amt
			elif pn.begins_with("arm") and action != &"idle" and actions.has(String(action)):
				# the tool this action uses rears back, then drives out
				var uses_left := action == &"slam"
				if (pn == "arm_l") == uses_left or action == &"ram":
					if phase == &"windup":
						var w2 := _ease(at)
						p.y += 0.55 * w2; p.z -= 0.5 * w2; rx = -0.7 * w2
					elif phase == &"active":
						p.z += 0.9; p.y -= 0.2; rx = 0.35
					elif phase == &"recover":
						var r2 := 1.0 - _ease(at)
						p.z += 0.9 * r2; p.y -= 0.2 * r2; rx = 0.35 * r2
		node.position = p
		node.rotation.x = rx
		# colour: flash white on a hit, darken as health drops
		var m: StandardMaterial3D = part_mats[pn]
		var base: Color = part_base[pn]
		var hp: float = ps["hp"]
		var fl: float = part_flash[pn]
		var col := base.lerp(Color(0.1, 0.07, 0.06), (1.0 - hp) * 0.55)
		if not alive:
			col = col.darkened(0.55)
		if fl > 0.0:
			part_flash[pn] = fl - 1.0
			m.albedo_color = Color(1, 1, 1)
			m.emission = Color(1, 1, 1)
			m.emission_energy_multiplier = 1.4
		else:
			m.albedo_color = col
			if part_weak[pn] and alive:
				m.emission = C_WEAK
				m.emission_energy_multiplier = 1.2 + 0.6 * sin(time * 6.0)
			elif hp < 0.5 and alive and not is_player:
				m.emission = Color(1.0, 0.25, 0.05)
				m.emission_energy_multiplier = (0.5 - hp) * 1.2 * (0.6 + 0.4 * sin(time * 17.0 + rest.x * 9.0))
			else:
				m.emission_energy_multiplier = 0.0
	# ---- aim: the head (machines) or the gun (player) looks at the aim point
	var aim: Vector3 = state["aim"]
	var aw: float = state["aim_weight"]
	if is_player and gun != null:
		var local: Vector3 = to_local(aim) - ((part_rest["torso"] as Vector3) + gun.position)
		var pitch_a := atan2(local.y, maxf(0.3, Vector2(local.x, local.z).length()))
		gun.rotation.x = -pitch_a * aw
		gun.position.z = 0.1 - kick * 0.12
	elif head != null and head.visible and alive:
		var l2: Vector3 = to_local(aim) - (part_rest["head"] as Vector3)
		head.rotation.y = atan2(l2.x, l2.z) * aw
	# ---- debris
	for pn2: String in debris.keys():
		var dd: Array = debris[pn2]
		var n: Node3D = dd[0]
		if not n.visible:
			continue
		var v: Vector3 = dd[1]
		# a thrown part keeps at least half speed through a freeze, so it is clear of the body within three frames
		var ddt := maxf(delta, frame_dt * 0.5)
		v.y -= 18.0 * ddt
		n.position += v * ddt
		n.rotation += (dd[2] as Vector3) * ddt
		if n.position.y < 0.18 and v.y < 0.0:
			n.position.y = 0.18
			v = Vector3(v.x * 0.55, -v.y * 0.32, v.z * 0.55)
			dd[2] = (dd[2] as Vector3) * 0.5
			if absf(v.y) < 0.8:
				v.y = 0.0
				dd[2] = Vector3.ZERO
			else:
				footfall.emit(n.position, 0.5)
		dd[1] = v
		var heat: float = debris_heat.get(pn2, 0.0)
		if heat > 0.0:
			heat = maxf(0.0, heat - delta)
			debris_heat[pn2] = heat
			(dd[4] as StandardMaterial3D).emission_energy_multiplier = 3.0 * heat / 0.7
		dd[3] = float(dd[3]) - delta
		if float(dd[3]) < 0.0:
			n.visible = false

func _detach(pn: String, dir: Vector3, force: float) -> void:
	if not part_nodes.has(pn):
		return
	var src: Node3D = part_nodes[pn]
	var dd: Array
	if debris.has(pn):
		dd = debris[pn]
	else:
		var copy := src.duplicate() as Node3D
		copy.top_level = true
		add_child(copy)
		var dm := StandardMaterial3D.new()
		dm.albedo_color = (part_base[pn] as Color).darkened(0.15)
		dm.roughness = 0.7
		dm.emission_enabled = true
		dm.emission = Color(1.0, 0.55, 0.15)
		dm.emission_energy_multiplier = 0.0
		dd = [copy, Vector3.ZERO, Vector3.ZERO, 0.0, dm]
		debris[pn] = dd
		for c in copy.get_children():
			if c is MeshInstance3D:
				(c as MeshInstance3D).material_override = dm
	var n: Node3D = dd[0]
	n.global_transform = src.global_transform
	n.visible = true
	var out := (src.global_position - global_position)
	out.y = 0.0
	out = out.normalized() if out.length() > 0.05 else Vector3.ZERO
	var d2 := Vector3(dir.x, 0, dir.z).normalized() if Vector2(dir.x, dir.z).length() > 0.05 else Vector3.ZERO
	dd[1] = (out * 3.0 + d2 * 2.5) * (0.7 + force * 0.5) + Vector3(0, 4.5 + force, 0)
	var h := float(hash(pn) % 100) / 100.0
	dd[2] = Vector3(6.0 + h * 5.0, 3.0 * (h - 0.5), 4.0 - h * 7.0)
	dd[3] = 600.0        # it lies where it fell until the body is reused
	debris_heat[pn] = 0.7
	for i in 5:
		spark.emit(src.global_position, (out + Vector3(0, 1, 0)).normalized())

## Hide everything left over from a previous use, so a pooled body starts clean.
func debris_live(pn: String) -> bool:
	return debris.has(pn) and (debris[pn][0] as Node3D).visible

func reset_body() -> void:
	died_with.clear()
	debris_heat.clear()
	for pn: String in debris.keys():
		(debris[pn][0] as Node3D).visible = false
	for pn2: String in part_flash.keys():
		part_flash[pn2] = 0.0
	collapse = 0.0
	kick = 0.0
	lurch = 0.0
