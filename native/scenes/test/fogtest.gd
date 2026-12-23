extends Node3D
# Isolates a renderer fault: invalid fog cells at the origin of shadow-casting lights.
func _ready() -> void:
	var a: Dictionary = Capture.args
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.01, 0.01, 0.02)
	env.volumetric_fog_enabled = true
	env.volumetric_fog_density = 0.008
	env.volumetric_fog_temporal_reprojection_enabled = not a.has("notemporal")
	env.glow_enabled = false
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	var we := WorldEnvironment.new(); we.environment = env; add_child(we)
	var cam := Camera3D.new(); add_child(cam); cam.position = Vector3(10, 12, 14); cam.look_at(Vector3(0, 3, 0)); cam.fov = 30
	var fl := kit_floor()
	for i in 3:
		var l := SpotLight3D.new(); add_child(l)
		l.position = Vector3(-5 + i * 5, 6, 0); l.look_at(l.position + Vector3(0, -1, -0.15), Vector3.FORWARD)
		l.light_energy = 7.0; l.spot_range = 16; l.spot_angle = 60
		l.shadow_enabled = i != 1
		l.light_volumetric_fog_energy = float(a.get("fog", "0.35"))
		if a.has("near"): l.set("spot_shadow_near", 0.3) if false else null
	var o := OmniLight3D.new(); add_child(o); o.position = Vector3(0, 2, 4); o.shadow_enabled = true; o.light_energy = 3; o.omni_range = 8
	if a.has("att"): o.omni_attenuation = 1.4

func kit_floor() -> Node3D:
	var o: Node3D = load("res://assets/gen/deck_4x4.glb").instantiate()
	add_child(o); o.scale = Vector3(8, 1, 8); Mat.apply_tree(o)
	return o
func get_shots() -> Dictionary: return {"t": {}}
func apply_shot(_n: String) -> void: pass
