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
	present({"pos": global_position, "facing": global_rotation.y}, [], 0.0)

func present(state: Dictionary, events: Array, delta: float) -> void:
	solver.solve(state, events, delta)
	for n in parts:
		(parts[n] as Node3D).global_transform = solver.xf[n]
	var head: Transform3D = solver.xf["head"]
	lamp.global_transform = Transform3D(head.basis * Basis(Vector3.UP, PI) * Basis(Vector3.RIGHT, deg_to_rad(-21.0)), solver.info["lamp"])
	for i in 2:
		var f = solver.feet[i]
		if f.planted and not _planted[i]:
			footfall.emit(f.contact, clampf(0.4 + solver._rw * 0.6, 0.0, 1.0))
		_planted[i] = f.planted

## Used by the look-development harness: a standing aim pose rather than the rest pose.
func lookdev_pose() -> void:
	present({"pos": Vector3.ZERO, "facing": 0.0, "aim": Vector3(0, 1.0, 12), "aim_weight": 1.0, "time": 0.0}, [], 0.0)
