extends Node3D
## Builds the grey test arena's visuals from the same data file the simulation reads.

var box_mats: Array[ShaderMaterial] = []
var floor_mat: ShaderMaterial

func build(arena: SimArena) -> void:
	var shader: Shader = load("res://play/dev/arenas/cutout.gdshader")
	var w := arena.max_x - arena.min_x
	var d := arena.max_z - arena.min_z
	var floor := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(w + 60.0, d + 60.0)
	floor.mesh = pm
	floor_mat = ShaderMaterial.new()
	floor_mat.shader = shader
	floor_mat.set_shader_parameter("base", Color(0.13, 0.135, 0.14))
	floor_mat.set_shader_parameter("line_col", Color(0.2, 0.21, 0.22))
	floor.material_override = floor_mat
	floor.position = Vector3((arena.min_x + arena.max_x) * 0.5, 0, (arena.min_z + arena.max_z) * 0.5)
	add_child(floor)
	# low kerb marking the bounds
	for s in 4:
		var kerb := MeshInstance3D.new()
		var kb := BoxMesh.new()
		var horiz := s < 2
		kb.size = Vector3(w + 0.6, 0.5, 0.3) if horiz else Vector3(0.3, 0.5, d + 0.6)
		kerb.mesh = kb
		var km := ShaderMaterial.new(); km.shader = shader
		km.set_shader_parameter("base", Color(0.3, 0.3, 0.31))
		kerb.material_override = km
		var cx := (arena.min_x + arena.max_x) * 0.5
		var cz := (arena.min_z + arena.max_z) * 0.5
		kerb.position = Vector3(cx, 0.25, arena.min_z - 0.15 if s == 0 else arena.max_z + 0.15) if horiz else Vector3(arena.min_x - 0.15 if s == 2 else arena.max_x + 0.15, 0.25, cz)
		add_child(kerb)
	for i in arena.n_boxes:
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(arena.bhx[i] * 2.0, arena.bh[i], arena.bhz[i] * 2.0)
		mi.mesh = bm
		mi.position = Vector3(arena.bx[i], arena.bh[i] * 0.5, arena.bz[i])
		mi.name = arena.box_names[i]
		var m := ShaderMaterial.new()
		m.shader = shader
		m.set_shader_parameter("base", Color(0.36, 0.37, 0.39) if arena.bh[i] > 1.6 else Color(0.33, 0.3, 0.26))
		m.set_shader_parameter("line_col", Color(0.46, 0.47, 0.5))
		mi.material_override = m
		add_child(mi)
		box_mats.append(m)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-52, -38, 0)
	sun.light_energy = 1.5
	sun.light_color = Color(1.0, 0.96, 0.9)
	sun.shadow_enabled = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	sun.directional_shadow_max_distance = 70.0
	add_child(sun)
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.03, 0.035, 0.045)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.45, 0.5, 0.6)
	env.ambient_light_energy = 0.55
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	env.tonemap_exposure = 1.1
	env.glow_enabled = true
	env.glow_intensity = 0.7
	env.glow_bloom = 0.05
	env.glow_hdr_threshold = 1.1
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)

## The game calls this every frame. holes: screen position and camera distance of each thing that must stay
## in view (the player first). cut is one value per box, 0 solid .. 1 cut.
func set_cutout(holes: PackedVector3Array, hole_count: int, radius: float, aspect: float, cut: PackedFloat32Array) -> void:
	for i in box_mats.size():
		var m := box_mats[i]
		m.set_shader_parameter("cut", cut[i])
		if cut[i] > 0.001:
			m.set_shader_parameter("holes", holes)
			m.set_shader_parameter("hole_count", hole_count)
			m.set_shader_parameter("cut_radius", radius)
			m.set_shader_parameter("aspect", aspect)
