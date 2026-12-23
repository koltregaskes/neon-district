extends Node
## Material library: builds master-shader materials by name from art/materials.json and
## replaces the placeholder materials that generated meshes carry. Unknown names are lint errors.

const SHADER := preload("res://shaders/master.gdshader")
var defs := {}
var cache := {}
var unknown := {}
var noise: Texture2D

func _ready() -> void:
	defs = JSON.parse_string(FileAccess.get_file_as_string("res://art/materials.json"))["materials"]
	noise = _make_noise()

func _make_noise() -> Texture2D:
	# three decorrelated tiling value-noise channels, fixed seed
	var out := Image.create(256, 256, true, Image.FORMAT_RGB8)
	var chans := []
	for c in 3:
		var n := FastNoiseLite.new()
		n.seed = 1301 + c * 77
		n.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
		n.fractal_octaves = 5
		n.frequency = 0.012
		chans.append(n.get_seamless_image(256, 256, false, false, 0.25))
	for y in 256:
		for x in 256:
			out.set_pixel(x, y, Color(chans[0].get_pixel(x, y).r, chans[1].get_pixel(x, y).r, chans[2].get_pixel(x, y).r))
	out.generate_mipmaps()
	return ImageTexture.create_from_image(out)

func has(n: String) -> bool:
	return defs.has(n)

func get_mat(n: String) -> ShaderMaterial:
	if cache.has(n):
		return cache[n]
	var d: Dictionary = defs[n]
	var m := ShaderMaterial.new()
	m.shader = SHADER
	m.resource_name = n
	var base := "res://assets/ext/tex/%s/" % d["tex"]
	m.set_shader_parameter("albedo_tex", load(base + "albedo.jpg"))
	m.set_shader_parameter("normal_tex", load(base + "normal.jpg"))
	m.set_shader_parameter("arm_tex", load(base + "arm.jpg"))
	m.set_shader_parameter("noise_tex", noise)
	for k in d.keys():
		match k:
			"tex": pass
			"tint": m.set_shader_parameter("tint", Color(d[k]))
			"emission": m.set_shader_parameter("emission_color", Color(d[k]))
			_: m.set_shader_parameter(k, d[k])
	cache[n] = m
	return m

## Replace every surface material under root by library name. Returns the number of surfaces set.
func apply_tree(root: Node) -> int:
	var count := 0
	var nodes := root.find_children("*", "MeshInstance3D", true, false)
	if root is MeshInstance3D: nodes.append(root)
	for mi: MeshInstance3D in nodes:
		if mi.mesh == null: continue
		for s in mi.mesh.get_surface_count():
			var src := mi.mesh.surface_get_material(s)
			var n := src.resource_name if src else ""
			if defs.has(n):
				mi.set_surface_override_material(s, get_mat(n))
				count += 1
			elif n.begins_with("decal"):
				pass
			else:
				unknown[n] = String(mi.get_path())
	return count
