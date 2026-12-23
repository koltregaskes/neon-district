extends Node3D
## The fitter's body. It shows whatever state it is handed and feeds nothing back.
##   present(state, events, delta) is called once per rendered frame (body contract, version 1).
## Cosmetic signals for a later sound and effects lane; the simulation ignores them.
signal footfall(pos: Vector3, weight: float)
signal servo(part: StringName, effort: float)
signal spark(pos: Vector3, dir: Vector3)

const Solver := preload("res://hero/body/fitter_solver.gd")
const MODEL := "res://assets/gen/hero_fitter.glb"
const RIG := "res://hero/data/fitter.rig.json"
const MOTION := "res://hero/data/fitter.motion.json"
const GAIT := "res://hero/data/fitter.gait.json"

var solver := Solver.new()
var parts := {}
var lamp: SpotLight3D
var gun_lamp: SpotLight3D
var pack_lamp: OmniLight3D
var chest_lamp: OmniLight3D
var _planted := [true, true]

static func load_json(p: String) -> Dictionary:
	return JSON.parse_string(FileAccess.get_file_as_string(p))

func _ready() -> void:
	solver.setup(load_json(RIG), load_json(MOTION), load_json(GAIT))
	var inst: Node3D = (load(MODEL) as PackedScene).instantiate()
	# the model is a tree of rigid parts; the solver gives every part a world transform, so they are held flat here
	for mi: MeshInstance3D in inst.find_children("*", "MeshInstance3D", true, false):
		mi.get_parent().remove_child(mi)
		mi.owner = null
		add_child(mi)
		parts[String(mi.name)] = mi
	inst.free()
	if has_node("/root/Mat"):
		var lib := get_node("/root/Mat")
		var add = JSON.parse_string(FileAccess.get_file_as_string("res://hero/materials.add.json"))
		if add is Dictionary:
			for k in add["materials"]:
				if not lib.defs.has(k):
					lib.defs[k] = add["materials"][k]
		lib.apply_tree(self)
	lamp = SpotLight3D.new()
	lamp.light_color = Color(1.0, 0.93, 0.8)
	lamp.light_energy = 14.0
	lamp.spot_range = 14.0
	lamp.spot_angle = 21.0
	lamp.spot_angle_attenuation = 0.7
	lamp.spot_attenuation = 1.1
	lamp.shadow_enabled = true
	lamp.light_volumetric_fog_energy = 1.6
	add_child(lamp)
	# the weapon's own lamp: a tight cool beam along the bore, so the aim reads on the floor and in the haze
	gun_lamp = SpotLight3D.new()
	gun_lamp.light_color = Color(0.72, 0.9, 1.0)
	gun_lamp.light_energy = 9.0
	gun_lamp.spot_range = 16.0
	gun_lamp.spot_angle = 9.0
	gun_lamp.spot_angle_attenuation = 0.6
	gun_lamp.spot_attenuation = 1.0
	gun_lamp.shadow_enabled = true
	gun_lamp.light_volumetric_fog_energy = 2.4
	add_child(gun_lamp)
	# the pack's amber markers: a small warm pool behind the heels, so the back is found in the dark
	pack_lamp = OmniLight3D.new()
	pack_lamp.light_color = Color(1.0, 0.56, 0.12)
	pack_lamp.light_energy = 0.8
	pack_lamp.omni_range = 2.6
	pack_lamp.omni_attenuation = 1.4
	pack_lamp.light_volumetric_fog_energy = 1.2
	add_child(pack_lamp)
	# the chest status light: a faint cool spill over the arms and weapon, so the figure keeps a shape in the dark
	chest_lamp = OmniLight3D.new()
	chest_lamp.light_color = Color(0.55, 0.9, 1.0)
	chest_lamp.light_energy = 0.7
	chest_lamp.omni_range = 1.5
	chest_lamp.omni_attenuation = 1.2
	add_child(chest_lamp)
	present({"pos": global_position, "facing": global_rotation.y}, [], 0.0)

func present(state: Dictionary, events: Array, delta: float) -> void:
	solver.solve(state, events, delta)
	for n in parts:
		(parts[n] as Node3D).global_transform = solver.xf[n]
	var head: Transform3D = solver.xf["head"]
	lamp.global_transform = Transform3D(head.basis * Basis(Vector3.UP, PI) * Basis(Vector3.RIGHT, deg_to_rad(-21.0)), solver.info["lamp"])
	var bore: Vector3 = solver.info["bore"]
	var mz: Vector3 = solver.info["muzzle"]
	gun_lamp.look_at_from_position(mz + bore * 0.03, mz + bore, Vector3.UP if absf(bore.y) < 0.99 else Vector3.RIGHT)
	var pk: Transform3D = solver.xf["backpack"]
	var tz: Vector3 = (solver.xf["torso"] as Transform3D).basis.z
	pack_lamp.global_position = pk.origin - tz * 0.42 - Vector3.UP * 0.15
	var tr: Transform3D = solver.xf["torso"]
	chest_lamp.global_position = tr.origin + tz * 0.42 + Vector3.UP * 0.22
	for i in 2:
		var f = solver.feet[i]
		if f.planted and not _planted[i]:
			footfall.emit(f.contact, clampf(0.4 + solver._rw * 0.6, 0.0, 1.0))
		_planted[i] = f.planted

## Used by the look-development harness: a standing aim pose rather than the rest pose.
func lookdev_pose() -> void:
	present({"pos": Vector3.ZERO, "facing": 0.0, "aim": Vector3(0, 1.0, 12), "aim_weight": 1.0, "time": 0.0}, [], 0.0)
