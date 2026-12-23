extends Node3D
## Quay 9 service deck: the street-corner look sample. Built in code from kit modules, fixed seed.

const GEN := "res://assets/gen/%s.glb"
const EXT := "res://assets/ext/model/%s/%s.gltf"
var rng := RandomNumberGenerator.new()
var cam: Camera3D
var attrs: CameraAttributesPractical
var env: Environment
var modules_used := {}
var actors := {}

func kit(n: String, pos := Vector3.ZERO, yaw := 0.0, parent: Node = null) -> Node3D:
	var ps: PackedScene = load(GEN % n)
	if ps == null:
		push_error("missing kit module " + n); return Node3D.new()
	var o: Node3D = ps.instantiate()
	(parent if parent else self).add_child(o)
	o.position = pos
	o.rotation.y = deg_to_rad(yaw)
	Mat.apply_tree(o)
	modules_used[n] = true
	o.set_meta("module", n)
	return o

func prop(n: String, pos := Vector3.ZERO, yaw := 0.0, scl := 1.0) -> Node3D:
	var ps: PackedScene = load(EXT % [n, n])
	if ps == null:
		push_error("missing prop " + n); return Node3D.new()
	var o: Node3D = ps.instantiate()
	add_child(o)
	o.position = pos
	o.rotation.y = deg_to_rad(yaw)
	o.scale = Vector3.ONE * scl
	modules_used[n] = true
	o.set_meta("module", n)
	return o

func omni(pos: Vector3, col: Color, energy: float, rng_m: float, shadow := false, fog := 1.0) -> OmniLight3D:
	var l := OmniLight3D.new()
	l.position = pos; l.light_color = col; l.light_energy = energy; l.omni_range = rng_m
	l.shadow_enabled = shadow; l.light_volumetric_fog_energy = fog
	l.omni_attenuation = 1.4
	l.light_specular = 1.0
	add_child(l)
	return l

func spot(pos: Vector3, target: Vector3, col: Color, energy: float, rng_m: float, angle := 45.0, shadow := true, fog := 1.0) -> SpotLight3D:
	var l := SpotLight3D.new()
	add_child(l)
	l.position = pos; l.light_color = col; l.light_energy = energy; l.spot_range = rng_m; l.spot_angle = angle
	l.spot_angle_attenuation = 0.6
	l.shadow_enabled = shadow; l.light_volumetric_fog_energy = fog
	l.shadow_blur = 1.5
	var up := Vector3.UP if absf((target - pos).normalized().y) < 0.98 else Vector3.FORWARD
	l.look_at(target, up)
	return l

func signboard(n: String, pos: Vector3, yaw: float, light := 1.0) -> Node3D:
	var s := kit("sign_" + n, pos, yaw)
	var info: Dictionary = Mat.signs.get(n, {}) if not Mat.signs.is_empty() else {}
	if info.is_empty():
		Mat.special("sign_" + n); info = Mat.signs[n]
	var c := Color(info["color"][0], info["color"][1], info["color"][2])
	c = c.lerp(Color.from_hsv(c.h, minf(1.0, c.s * 1.5), 1.0), 0.7)
	var fwd := Vector3(sin(deg_to_rad(yaw)), 0, cos(deg_to_rad(yaw)))
	var area: float = float(info["w"]) * float(info["h"])
	var l := spot(pos + fwd * 0.35, pos + fwd * 6.0 + Vector3(0, -3.5, 0), c, (3.4 + area * 1.3) * light, 10.0, 70.0, false, 1.2)
	l.spot_attenuation = 1.2
	omni(pos + fwd * 0.6, c, 1.4 * light, 4.5, false, 0.6)
	return s

func _ready() -> void:
	rng.seed = 90210
	_environment()
	_deck()
	_block_west()
	_block_east()
	_plaza()
	_lower_level()
	_overhead()
	_key_lights()
	_skyline()
	_dressing()
	_debris()
	_rain()
	_actors()
	if Capture.args.has("faction") and actors.has("machine") and actors.has("player"): _faction_test()
	_camera()
	apply_shot("establish")
	if Capture.args.has("noglow"): env.glow_enabled = false
	if Capture.args.has("nofog"): env.volumetric_fog_enabled = false
	if Capture.args.has("nossr"): env.ssr_enabled = false
	if Capture.args.has("nossil"): env.ssil_enabled = false; env.ssao_enabled = false
	if Capture.args.has("nodof"): attrs.dof_blur_far_enabled = false; attrs.dof_blur_near_enabled = false
	if Capture.args.has("noshadow"):
		for l in find_children("*", "Light3D", true, false): l.shadow_enabled = false
	# Prototype, opt-in: it changes the main view's fog brightness on the software device and needs checking on a GPU.
	if Capture.args.has("planar"):
		var pr := PlanarReflection.new()
		add_child(pr)
		pr.set_environment(env)
		pr.amount = float(Capture.args.get("planar", "1.0"))
		for mn in ["deck", "asphalt", "asphalt_worn"]:
			if Mat.cache.has(mn): pr.materials.append(Mat.cache[mn])
		for c in get_children():
			if c is Node3D and c.has_meta("module"):
				var mn: String = c.get_meta("module")
				if c.global_position.y < -0.5: PlanarReflection.set_layers(c, PlanarReflection.BELOW_LAYER)
				elif mn in ["deck_4x4", "road_4x4", "deck_plate_4", "deck_drain_4", "deck_edge_4", "deck_steel_4", "deck_hatch_4", "crane_rail_4"]: PlanarReflection.set_layers(c, PlanarReflection.GROUND_LAYER)
	print("CORNER modules=", modules_used.size(), " unknown_materials=", Mat.unknown)
	if Capture.args.has("lint"):
		var r := SceneLint.check(self)
		for b in r["bad"].slice(0, 40): print("LINT FAIL ", b)
		var ok: bool = r["bad"].is_empty() and Mat.unknown.is_empty()
		print("LINT ", "ok" if ok else "FAILED", " meshes=", r["meshes"], " surfaces=", r["surfaces"], " vfx_emitters=", r["vfx"], " problems=", r["bad"].size(), " unknown_materials=", Mat.unknown.size())
		for sn in SHOTS:
			apply_shot(sn)
			print("LINT shot=", sn, " distinct_modules_in_frame=", _modules_in_frame())
		get_tree().quit(0 if ok else 4)

func _environment() -> void:
	env = Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.012, 0.016, 0.026)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.1, 0.2, 0.3)
	env.ambient_light_energy = 0.1
	env.reflected_light_source = Environment.REFLECTION_SOURCE_BG
	if not Capture.args.has("nosky"):
		# overcast night sky lit from below by the port: gives puddles something to mirror where SSR misses
		var g := Gradient.new()
		g.offsets = PackedFloat32Array([0.0, 0.42, 0.5, 0.56, 0.7, 1.0])
		g.colors = PackedColorArray([Color(0.02, 0.03, 0.05), Color(0.05, 0.07, 0.11), Color(0.5, 0.3, 0.14), Color(0.2, 0.22, 0.3), Color(0.07, 0.1, 0.16), Color(0.03, 0.04, 0.07)])
		var gt := GradientTexture2D.new()
		gt.gradient = g; gt.width = 64; gt.height = 256
		gt.fill_from = Vector2(0, 1); gt.fill_to = Vector2(0, 0)
		var pm := PanoramaSkyMaterial.new()
		pm.panorama = gt; pm.energy_multiplier = 0.45
		var sky := Sky.new()
		sky.sky_material = pm; sky.radiance_size = Sky.RADIANCE_SIZE_128
		sky.process_mode = Sky.PROCESS_MODE_QUALITY
		env.sky = sky
		env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	env.tonemap_exposure = 0.92
	env.tonemap_white = 6.0
	env.ssao_enabled = true
	env.ssao_radius = 1.2
	env.ssao_intensity = 2.2
	env.ssao_power = 1.6
	env.ssil_enabled = true
	env.ssil_radius = 6.0
	env.ssil_intensity = 1.2
	env.ssr_enabled = true
	env.ssr_max_steps = 96
	env.ssr_fade_in = 0.1
	env.ssr_fade_out = 2.0
	env.ssr_depth_tolerance = 0.3
	env.glow_enabled = true
	env.glow_intensity = 0.7
	env.glow_bloom = 0.06
	env.glow_hdr_threshold = 1.5
	env.glow_hdr_scale = 1.6
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_SCREEN
	env.set_glow_level(1, 0.3); env.set_glow_level(2, 0.6); env.set_glow_level(3, 0.9); env.set_glow_level(4, 0.8); env.set_glow_level(5, 0.6); env.set_glow_level(6, 0.4)
	env.volumetric_fog_enabled = true
	env.volumetric_fog_density = FOG_BASE
	env.volumetric_fog_albedo = Color(0.6, 0.8, 1.0)
	env.volumetric_fog_emission = Color(0.012, 0.03, 0.045)
	env.volumetric_fog_emission_energy = 1.0
	env.volumetric_fog_anisotropy = 0.55
	env.volumetric_fog_length = 160.0
	env.volumetric_fog_detail_spread = 2.0
	env.volumetric_fog_ambient_inject = 0.0
	env.volumetric_fog_temporal_reprojection_enabled = true
	env.fog_enabled = true
	env.fog_light_color = Color(0.004, 0.02, 0.024)
	env.fog_density = 0.0035
	env.fog_sky_affect = 1.0
	env.fog_height = -4.0
	env.fog_height_density = 0.03
	env.adjustment_enabled = true
	env.adjustment_contrast = 1.24
	env.adjustment_saturation = 1.32
	var we := WorldEnvironment.new()
	we.environment = env
	var comp := Compositor.new()
	comp.compositor_effects = [SanitizeEffect.new()]
	we.compositor = comp
	add_child(we)
	# cold sky glow from the cloud base: the only non-local light
	var moon := DirectionalLight3D.new()
	add_child(moon)
	moon.rotation_degrees = Vector3(-62, -140, 0)
	moon.light_color = Color(0.45, 0.6, 0.9)
	moon.light_energy = 0.12
	moon.shadow_enabled = true
	moon.directional_shadow_max_distance = 120.0
	moon.light_volumetric_fog_energy = 0.4

func _deck() -> void:
	# plaza x[-24,16] z[-8,8], branch street x[-4,8] z[-32,-8]
	for ix in range(-6, 4):
		for iz in range(-2, 2):
			var p := Vector3(ix * 4 + 2, 0, iz * 4 + 2)
			var m := "deck_4x4"
			if iz == -1 or iz == 0:
				# the junction is quay deck, not a road: steel plate, drain runs and worn asphalt bays in a fixed patchwork
				var h := posmod(ix * 5 + iz * 11, 7)
				m = ["deck_plate_4", "deck_steel_4", "deck_steel_4", "deck_drain_4", "deck_hatch_4", "deck_4x4", "road_4x4"][h]
			elif (ix * 7 + iz * 3) % 5 == 0: m = "deck_plate_4"
			elif ix % 3 == 0: m = "deck_drain_4"
			kit(m, p, 90 if (ix + iz) % 2 == 0 and m != "deck_drain_4" else 0)
		if ix < -1 or ix > 1:
			kit("kerb_4", Vector3(ix * 4 + 2, 0, -4.0), 0)
		kit("kerb_4", Vector3(ix * 4 + 2, 0, 4.0), 0)
	for iz in range(-8, -2):
		for ix in range(-1, 2):
			kit("road_4x4" if ix >= 0 else ("deck_plate_4" if iz % 2 == 0 else "deck_4x4"), Vector3(ix * 4 + 2, 0, iz * 4 + 2), 0)
		kit("kerb_4", Vector3(0.0, 0, iz * 4 + 2), 90)
	# gantry crane rails let into the deck along the junction
	for ix in range(-6, 4):
		for rz in [-3.1, 3.1]:
			kit("crane_rail_4", Vector3(ix * 4 + 2, 0.0, rz), 0)
	# gantry crane legs standing on the rails west of the junction
	for rz in [-3.1, 3.1]:
		kit("crane_leg", Vector3(-8.6, 0.0, rz), 0)
	# south and east edges with railings
	for ix in range(-6, 4):
		kit("deck_edge_4", Vector3(ix * 4 + 2, 0, 8), 180)
		if ix != -1:
			kit("railing_4", Vector3(ix * 4 + 2, 0.12, 8.12), 0)
	for iz in range(-2, 2):
		kit("deck_edge_4", Vector3(16, 0, iz * 4 + 2), -90)
		kit("railing_4", Vector3(16.12, 0.12, iz * 4 + 2), 90)
	# stairs down from the gap in the south railing
	kit("stairs", Vector3(-2, -3, 10.2), 180)
	# deck markings
	_decal("line", Vector3(-4, 0.004, 5.2), 0, 40.0, 0.12)
	_decal("dash", Vector3(-4, 0.004, -5.4), 0, 40.0, 0.12)
	_decal("walkway", Vector3(-10, 0.004, 6.2), 0, 3.6, 0.55)
	_decal("num0", Vector3(2, 0.004, -3.0), 0, 2.2, 2.4)
	_decal("arrow", Vector3(2, 0.004, -11.0), 90, 3.2, 1.5)
	_decal("keepclear", Vector3(-1.0, 0.004, -9.3), 0, 4.2, 0.7)
	_decal("chevrons", Vector3(11, 0.004, 0), 90, 9.0, 0.9)
	_decal("noplant", Vector3(-14, 0.004, -5.0), 0, 5.2, 0.7)
	_decal("hazard", Vector3(-4, 0.004, 7.5), 0, 38.0, 0.35)

func _decal(n: String, pos: Vector3, yaw: float, w: float, h: float) -> void:
	var d := Decal.new()
	var rects: Dictionary = _decal_rects()
	var r: Array = rects[n]
	if _atlas == null:
		_atlas = (load("res://assets/gen/decals.png") as Texture2D).get_image()
		_atlas.decompress()
	var tw := 2048.0
	var img := _atlas.get_region(Rect2i(int(r[0] * tw), int((1.0 - r[3]) * tw), int((r[2] - r[0]) * tw), int((r[3] - r[1]) * tw)))
	img.generate_mipmaps()
	d.texture_albedo = ImageTexture.create_from_image(img)
	d.size = Vector3(w, 0.4, h)
	d.position = pos
	d.rotation.y = deg_to_rad(yaw)
	d.albedo_mix = 0.8
	d.upper_fade = 0.1; d.lower_fade = 0.1
	add_child(d)

var _rects := {}
var _atlas: Image
func _decal_rects() -> Dictionary:
	if _rects.is_empty():
		_rects = JSON.parse_string(FileAccess.get_file_as_string("res://assets/gen/decals.json"))
	return _rects

const COLS := ["green", "red", "blue", "orange", "white", "teal", "rust"]

func _stack(base: Vector3, yaw: float, levels: int, start_level := 0) -> void:
	for l in range(start_level, levels):
		var c: String = COLS[rng.randi() % COLS.size()]
		var jitter := Vector3(rng.randf_range(-0.06, 0.06), 0, rng.randf_range(-0.05, 0.05))
		kit("container_" + c, base + Vector3(0, l * 2.59, 0) + jitter, yaw + (180.0 if rng.randf() < 0.3 else 0.0))

func _block_west() -> void:
	# shop row along the plaza's north side, z = -8 (fronts face +Z), containers stacked above
	var xs := [-7.2, -13.5, -19.8]
	for i in xs.size():
		var x: float = xs[i]
		var shop := kit("container_shop", Vector3(x, 0.02, -9.3), 0)
		omni(Vector3(x, 2.1, -9.2), Color(1.0, 0.82, 0.6), 3.0, 7.0, false, 1.2)
		spot(Vector3(x, 2.35, -7.6), Vector3(x, 0, -6.2), Color(1.0, 0.78, 0.5), 5.0, 8.0, 70.0, i != 2, 1.0)
		spot(Vector3(x + 2.2, 0.3, -7.5), Vector3(x + 1.6, 9.0, -8.0), [Color(0.1, 0.9, 1.0), Color(1.0, 0.2, 0.6), Color(0.6, 0.3, 1.0)][i], 5.0, 14.0, 50.0, false, 1.2)
		_stack(Vector3(x, 0.02, -9.3), 0, 4 if i != 1 else 5, 1)
	# second row behind, taller, for depth
	for i in 4:
		_stack(Vector3(-6.5 - i * 6.3, 0, -12.2), 0, 6 + (i % 2))
	for i in 4:
		_stack(Vector3(-6.5 - i * 6.3, 0, -15.0), 0, 8 - (i % 3))
	# signage on the stacks
	signboard("lowtide", Vector3(-13.5, 6.4, -8.0), 0)
	signboard("brinespark", Vector3(-7.2, 3.9, -8.0), 0)
	signboard("noodles", Vector3(-10.4, 3.9, -7.85), 0)
	signboard("tea", Vector3(-19.8, 4.1, -8.0), 0)
	signboard("hotel", Vector3(-16.8, 7.6, -7.9), 0)
	signboard("pharmacy", Vector3(-22.6, 3.4, -7.9), 0)
	signboard("union", Vector3(-19.5, 8.6, -8.0), 0, 0.7)
	# air-con, ducts and pipes on the facades
	for p in [Vector3(-9.0, 3.2, -8.0), Vector3(-15.6, 3.3, -8.0), Vector3(-11.8, 5.9, -8.0), Vector3(-21.3, 6.2, -8.0), Vector3(-8.2, 8.5, -8.0), Vector3(-17.9, 5.7, -8.0)]:
		prop("exterior_aircon_unit", p, 0)
	prop("modular_airduct_rectangular_01", Vector3(-5.2, 2.7, -8.2), 0)
	prop("security_camera_01", Vector3(-4.6, 4.8, -8.0), 30)
	# east face of the block lines the branch street: warehouse bays facing +X at x = -4
	kit("wall_door", Vector3(-4.0, 0, -14.0), 90)
	kit("wall_warehouse", Vector3(-4.0, 0, -22.0), 90)
	kit("wall_door", Vector3(-4.0, 0, -30.0), 90)
	signboard("kestrel", Vector3(-3.7, 5.6, -14.6), 90)
	signboard("berth", Vector3(-3.7, 3.3, -19.0), 90, 0.6)
	signboard("diesel", Vector3(-3.7, 5.2, -29.5), 90)
	prop("rollershutter_door", Vector3(-3.85, 0, -24.0), 90)
	prop("industrial_wall_lamp", Vector3(-3.7, 3.6, -10.4), 90)
	spot(Vector3(-3.3, 3.6, -10.4), Vector3(-1.5, 0, -10.6), Color(1.0, 0.86, 0.66), 6.0, 9.0, 55.0, true)

func _block_east() -> void:
	# container yard: ends face the plaza (+Z) so doors and codes show
	for i in 3:
		for j in 3:
			_stack(Vector3(11.2 + i * 2.75, 0, -11.6 - j * 6.4), 90, 3 + ((i * 2 + j) % 3))
	kit("piperack_8", Vector3(12.5, 0, -8.6), 0)
	kit("tank", Vector3(21.0, 0, -12.0), 20)
	signboard("toolhire", Vector3(12.6, 6.3, -8.3), 0)
	signboard("warn", Vector3(12.0, 3.9, -8.05), 0, 0.5)
	signboard("coldstore", Vector3(8.35, 5.2, -22.0), -90, 0.0)

func _plaza() -> void:
	# lamp posts: warm white pools with shadows
	for p in [Vector3(-16, 0, 6.6), Vector3(-2.5, 0, 6.6), Vector3(10.5, 0, 6.6), Vector3(7.0, 0, -18.0)]:
		kit("light_pole", p, 0)
		spot(p + Vector3(0, 6.7, 0), p + Vector3(0, 0, -1.2), Color(1.0, 0.9, 0.78), 9.0, 18.0, 64.0, true, 0.6)
	for x in [-3.6, 7.6]:
		for z in [-8.6, -10.4]:
			kit("bollard", Vector3(x, 0, z), 0)
	kit("column_truss", Vector3(-4.6, 0, -6.9), 0)
	kit("column_truss", Vector3(8.6, 0, -6.9), 0)
	kit("canopy", Vector3(-20.0, 0, 3.0), 90)
	omni(Vector3(-20.0, 2.9, 3.0), Color(0.9, 0.95, 1.0), 2.0, 7.0, false)
	kit("vent_stack", Vector3(13.6, 0, 5.2), 0)
	kit("prop_cabinet", Vector3(-22.6, 0, -6.6), 0)
	kit("prop_cabinet", Vector3(9.4, 0, -7.6), -90)
	# scanned set dressing
	var dress := [
		["concrete_road_barrier", Vector3(4.0, 0, 3.6), 12.0], ["concrete_road_barrier", Vector3(6.7, 0, 4.2), -6.0], ["concrete_road_barrier_02", Vector3(-9.0, 0, 4.6), 3.0],
		["Barrel_01", Vector3(-5.6, 0, -6.2), 0.0], ["Barrel_02", Vector3(-6.4, 0, -5.7), 40.0], ["barrel_03", Vector3(-5.9, 0, -5.0), 10.0],
		["portable_generator", Vector3(-11.5, 0, -5.9), 15.0], ["portable_welding_cart", Vector3(-1.6, 0, -6.6), -20.0], ["propane_tank", Vector3(-0.7, 0, -6.9), 0.0],
		["hand_truck", Vector3(-8.7, 0, -6.6), 70.0], ["plastic_crate_01", Vector3(-17.0, 0, -6.8), 5.0], ["plastic_crate_02", Vector3(-17.5, 0, -6.2), 30.0],
		["wooden_crate_01", Vector3(10.2, 0, -5.4), 12.0], ["wooden_crate_02", Vector3(11.4, 0, -5.9), -8.0], ["old_military_crate", Vector3(10.6, 0.0, -4.2), 33.0],
		["metal_trash_can", Vector3(-12.6, 0, -6.9), 0.0], ["fire_hydrant", Vector3(-3.4, 0, 6.0), 0.0], ["old_tyre", Vector3(12.6, 0, 3.4), 0.0],
		["utility_box_01", Vector3(-23.4, 0, 0.5), 90.0], ["power_box_01", Vector3(-23.5, 0, 2.2), 90.0], ["metal_tool_chest", Vector3(1.6, 0, -6.9), 0.0],
		["tool_cart", Vector3(0.2, 0, -5.9), 25.0], ["industrial_storage_cart", Vector3(-21.0, 0, 4.4), 80.0], ["metal_jerrycan", Vector3(-11.0, 0, -4.9), 50.0],
		["plastic_jerrycan", Vector3(-10.6, 0, -5.2), 10.0], ["cardboard_box_01", Vector3(-16.2, 0, -6.4), 20.0], ["WetFloorSign_01", Vector3(-13.0, 0, -4.6), 200.0],
		["korean_fire_extinguisher_01", Vector3(-9.8, 0, -6.9), 0.0], ["old_military_compressor", Vector3(13.4, 0, -4.0), -70.0], ["ladder_sectioned_01", Vector3(9.2, 0, -6.4), 0.0],
		["water_manhole_cover", Vector3(-6.0, 0.005, 1.0), 0.0], ["water_manhole_cover", Vector3(5.0, 0.005, -14.0), 0.0], ["industrial_pastic_container", Vector3(14.2, 0, -1.2), 10.0],
		["covered_car", Vector3(3.6, 0, -24.0), 4.0], ["steel_frame_shelves_01", Vector3(-22.9, 0, 5.4), 90.0], ["small_lpg_tank", Vector3(-19.0, 0, 5.6), 0.0],
		["concrete_road_barrier", Vector3(-15.0, 0, 3.4), 4.0],
		["lifebuoy", Vector3(15.9, 0.9, 5.0), -90.0], ["flood_lights", Vector3(13.0, 0, 6.6), 200.0],
	]
	for d in dress:
		prop(d[0], d[1], d[2])
	kit("pallet_load", Vector3(-7.6, 0, 5.6), 8); kit("pallet_load", Vector3(-6.2, 0, 5.9), -4); kit("pallet", Vector3(-9.2, 0, 5.8), 20)
	kit("pallet_load", Vector3(11.8, 0, 1.6), 30); kit("pallet", Vector3(12.9, 0.0, 0.2), -12); kit("pallet", Vector3(12.9, 0.13, 0.25), 6)
	kit("cable_reel", Vector3(-18.6, 0, -5.6), 20); kit("cable_reel", Vector3(8.9, 0, 3.0), 75)
	for c in [Vector3(-2.4, 0, 3.9), Vector3(-0.9, 0, 4.4), Vector3(0.9, 0, 4.2), Vector3(5.3, 0, -3.6), Vector3(-12.2, 0, -3.6)]:
		kit("cone", c, rng.randf() * 360.0)
	kit("container_rust", Vector3(-17.5, 0, 5.4), 4)
	kit("container_teal", Vector3(-17.3, 2.59, 5.5), 2)
	spot(Vector3(13.0, 1.9, 6.4), Vector3(6.0, 0.0, 1.0), Color(0.75, 0.9, 1.0), 12.0, 18.0, 40.0, true, 3.0)

func _lower_level() -> void:
	# service lanes 9 m below the deck, south and east of it: tracks, carriers, sodium light, pipes
	var y := -9.0
	for i in range(-5, 6):
		kit("rail_track_8", Vector3(i * 8.0, y, 15.0), 0)
		kit("rail_track_8", Vector3(i * 8.0, y, 20.5), 0)
		kit("rail_track_8", Vector3(i * 8.0, y, 27.0), 0)
	var ground := kit("deck_4x4", Vector3(0, y - 0.25, 24.0), 0)
	ground.scale = Vector3(30, 1, 9)
	var a1 := kit("agv", Vector3(-9.0, y + 0.2, 15.0), 0)
	kit("container_orange", Vector3(-9.0, y + 1.32, 15.0), 0)
	var a2 := kit("agv", Vector3(9.5, y + 0.2, 20.5), 180)
	kit("container_blue", Vector3(9.5, y + 1.32, 20.5), 0)
	kit("agv", Vector3(24.0, y + 0.2, 15.0), 0)
	actors["agv1"] = a1; actors["agv2"] = a2
	omni(Vector3(-5.2, y + 1.2, 15.0), Color(0.2, 0.9, 1.0), 3.0, 8.0, false, 2.0)
	omni(Vector3(5.7, y + 1.2, 20.5), Color(0.2, 0.9, 1.0), 3.0, 8.0, false, 2.0)
	for i in range(-3, 4):
		var x := i * 9.0 + 2.0
		kit("column_truss", Vector3(x, y, 11.4), 0)
		omni(Vector3(x, y + 6.2, 12.6), Color(1.0, 0.55, 0.16), 4.4, 12.0, i % 2 == 0, 1.4)
		kit("piperack_8", Vector3(x + 4.0, y, 31.0), 0)
	for i in range(-2, 3):
		_stack(Vector3(i * 6.4, y, 33.5), 0, 2 + (absi(i) % 2))
	# east side
	for j in range(-2, 3):
		kit("rail_track_8", Vector3(22.0, y, j * 8.0), 90)
		omni(Vector3(19.5, y + 5.0, j * 8.0 + 3.0), Color(1.0, 0.55, 0.16), 2.6, 10.0, false, 1.2)
	# more traffic and cargo below, with cool work lights against the sodium
	for c in [["red", Vector3(-22.0, 15.0, 0.0)], ["green", Vector3(0.5, 27.0, 0.0)], ["white", Vector3(17.0, 27.0, 0.0)], ["teal", Vector3(-14.0, 20.5, 0.0)]]:
		kit("agv", Vector3(c[1].x, y + 0.2, c[1].y), 0)
		kit("container_" + c[0], Vector3(c[1].x, y + 1.32, c[1].y), 0)
		omni(Vector3(c[1].x + 3.8, y + 1.2, c[1].y), Color(0.2, 0.9, 1.0), 2.4, 7.0, false, 1.6)
	for i in range(-3, 4):
		_stack(Vector3(i * 9.0 - 2.5, y, 23.8), 90, 1 + (absi(i * 3) % 3))
		kit("light_pole", Vector3(i * 9.0 + 6.0, y, 17.7), 180)
		spot(Vector3(i * 9.0 + 6.0, y + 6.7, 17.7), Vector3(i * 9.0 + 6.0, y, 19.0), Color(0.75, 0.9, 1.0), 6.0, 14.0, 60.0, i == 0, 0.8)
		kit("neon_cyan" if i % 2 == 0 else "neon_amber", Vector3(i * 9.0 + 2.0, y + 7.6, 11.0), 0)
	for i in range(-4, 5):
		kit("beacon_post", Vector3(i * 6.0, y, 17.6), 0)
		kit("beacon_post", Vector3(i * 6.0 + 3.0, y, 24.2), 0)
	var fv := FogVolume.new()
	fv.size = Vector3(110, 7, 60)
	fv.position = Vector3(5, y + 2.5, 22)
	var fm := FogMaterial.new()
	fm.density = 0.014
	fm.albedo = Color(0.9, 0.8, 0.7)
	fm.edge_fade = 0.4
	fv.material = fm
	add_child(fv)

func _debris() -> void:
	# rule-driven small clutter over the junction: dense along kerbs and around fixed plant, thinner in the open, clear of the actors
	var keep := [Vector3(-3.4, 0, -1.6), Vector3(2.6, 0, 1.4)]
	var small := ["cardboard_box_01", "metal_jerrycan", "plastic_jerrycan", "old_tyre", "plastic_crate_01", "metal_toolbox", "small_lpg_tank"]
	var placed := 0
	for i in 420:
		var p := Vector3(rng.randf_range(-22.0, 14.0), 0.0, rng.randf_range(-7.5, 7.5))
		var edge := minf(absf(absf(p.z) - 4.0), absf(absf(p.z) - 7.6))
		var want := 0.22 + 0.7 * exp(-edge * 1.4)
		if rng.randf() > want: continue
		var clear := true
		for k in keep:
			if p.distance_to(k) < 1.5: clear = false
		if not clear: continue
		var r := rng.randf()
		if r < 0.3:
			var o := kit("litter", p, rng.randf_range(0, 360))
			o.scale = Vector3.ONE * rng.randf_range(0.45, 0.95)
		elif r < 0.38:
			kit("ground_cables", p, rng.randf_range(0, 360)).scale = Vector3.ONE * rng.randf_range(0.5, 1.0)
		elif edge < 1.2:
			var n: String = small[rng.randi() % small.size()]
			var o2 := prop(n, p, rng.randf_range(0, 360))
			if rng.randf() < 0.35 and n != "old_tyre": o2.rotation.x = PI * 0.5; o2.position.y = 0.12
		else:
			kit("litter", p, rng.randf_range(0, 360)).scale = Vector3.ONE * rng.randf_range(0.5, 1.0)
		placed += 1
	# fine grit in drifts: swept against kerbs and plant by wind and wheels, thin in the open
	for c in 34:
		var cc := Vector3(rng.randf_range(-22.0, 14.0), 0.0, rng.randf_range(-7.5, 7.5))
		var spread := rng.randf_range(0.6, 1.8)
		for i in rng.randi_range(5, 12):
			var gp := cc + Vector3(rng.randfn(0.0, spread), 0.0, rng.randfn(0.0, spread * 0.6))
			if absf(gp.z) > 7.8 or gp.x < -23.5 or gp.x > 15.5: continue
			var g := kit("grit", gp, rng.randf_range(0, 360))
			g.scale = Vector3.ONE * rng.randf_range(0.6, 1.3)
			placed += 1
	for i in 70:
		kit("grit", Vector3(rng.randf_range(-23.0, 15.0), 0.0, rng.randf_range(-7.8, 7.8)), rng.randf_range(0, 360)).scale = Vector3.ONE * rng.randf_range(0.5, 0.9)
	print("DEBRIS placed=", placed)

func _steam(pos: Vector3, col := Color(0.8, 0.86, 0.95), amount := 48) -> void:
	var p := GPUParticles3D.new()
	p.amount = amount
	p.lifetime = 5.0
	p.preprocess = 5.0
	p.randomness = 1.0
	p.visibility_aabb = AABB(Vector3(-4, -1, -4), Vector3(8, 10, 8))
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = 0.25
	pm.direction = Vector3(0.25, 1, 0.1)
	pm.spread = 14.0
	pm.initial_velocity_min = 0.5; pm.initial_velocity_max = 1.1
	pm.gravity = Vector3(0.12, 0.05, 0.05)
	pm.scale_min = 0.7; pm.scale_max = 1.5
	var sc := Curve.new(); sc.add_point(Vector2(0, 0.25)); sc.add_point(Vector2(1, 1.0))
	var sct := CurveTexture.new(); sct.curve = sc; pm.scale_curve = sct
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 0.15, 0.6, 1.0])
	g.colors = PackedColorArray([Color(1, 1, 1, 0), Color(1, 1, 1, 0.5), Color(1, 1, 1, 0.22), Color(1, 1, 1, 0)])
	var gt := GradientTexture1D.new(); gt.gradient = g; pm.color_ramp = gt
	pm.angle_min = 0.0; pm.angle_max = 360.0
	p.process_material = pm
	var q := QuadMesh.new(); q.size = Vector2(3.4, 3.4)
	var m := StandardMaterial3D.new()
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
	m.albedo_color = Color(col.r, col.g, col.b, 0.2)
	m.albedo_texture = _puff()
	m.vertex_color_use_as_albedo = true
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.billboard_keep_scale = true
	m.proximity_fade_enabled = true; m.proximity_fade_distance = 1.2
	m.distance_fade_mode = BaseMaterial3D.DISTANCE_FADE_PIXEL_ALPHA
	m.distance_fade_min_distance = 5.0; m.distance_fade_max_distance = 12.0
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.backlight_enabled = true; m.backlight = Color(0.6, 0.6, 0.6)
	q.material = m
	p.draw_pass_1 = q
	p.position = pos
	p.fixed_fps = 60
	add_child(p)

var _puff_tex: ImageTexture
func _puff() -> ImageTexture:
	if _puff_tex: return _puff_tex
	var n := 128
	var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
	var r := RandomNumberGenerator.new(); r.seed = 77
	var blobs := []
	for i in 9:
		blobs.append(Vector3(r.randf_range(0.3, 0.7), r.randf_range(0.3, 0.7), r.randf_range(0.14, 0.3)))
	for y in n:
		for x in n:
			var a := 0.0
			var u := Vector2(x, y) / float(n)
			for b in blobs:
				var d: float = u.distance_to(Vector2(b.x, b.y)) / b.z
				a += maxf(0.0, 1.0 - d * d) * 0.45
			a *= smoothstep(0.5, 0.25, u.distance_to(Vector2(0.5, 0.5)))
			img.set_pixel(x, y, Color(1, 1, 1, clampf(a, 0.0, 1.0)))
	_puff_tex = ImageTexture.create_from_image(img)
	return _puff_tex

func _grunge() -> void:
	var tex := {}
	for n in ["stain0", "stain1", "stain2", "stain3", "tyre0", "tyre1", "tyre2", "patch0", "patch1", "patch2", "scuff0", "scuff1", "scuff2"]:
		tex[n] = ImageTexture.create_from_image(Image.load_from_file(ProjectSettings.globalize_path("res://assets/gen/grunge/%s.png" % n)))
	var g := RandomNumberGenerator.new(); g.seed = 5150
	var place := func(n: String, pos: Vector3, yaw: float, sz: Vector2, mix: float) -> void:
		var d := Decal.new()
		d.texture_albedo = tex[n]
		d.size = Vector3(sz.x, 0.5, sz.y)
		d.position = pos
		d.rotation.y = deg_to_rad(yaw)
		d.albedo_mix = mix
		d.upper_fade = 0.05; d.lower_fade = 0.05
		add_child(d)
	# tyre tracks along the plant lane and up the branch street
	for i in 16:
		place.call("tyre%d" % (i % 3), Vector3(g.randf_range(-22, 14), 0.05, g.randf_range(-2.8, 2.8)), 90.0 + g.randf_range(-7, 7), Vector2(2.2, g.randf_range(7, 12)), g.randf_range(0.35, 0.7))
	for i in 7:
		place.call("tyre%d" % (i % 3), Vector3(g.randf_range(0.8, 6.5), 0.05, g.randf_range(-30, -9)), g.randf_range(-6, 6), Vector2(2.2, g.randf_range(7, 11)), g.randf_range(0.35, 0.7))
	place.call("tyre1", Vector3(2.5, 0.05, -5.5), 38.0, Vector2(2.2, 9.0), 0.6)
	for i in 96:
		var pz := g.randf_range(-7.5, 7.5)
		place.call("stain%d" % (i % 4), Vector3(g.randf_range(-23, 15), 0.05, pz), g.randf_range(0, 360), Vector2.ONE * g.randf_range(0.5, 2.6), g.randf_range(0.5, 0.9))
	for i in 12:
		place.call("stain%d" % (i % 4), Vector3(g.randf_range(-3.5, 7.5), 0.05, g.randf_range(-31, -8)), g.randf_range(0, 360), Vector2.ONE * g.randf_range(0.9, 2.8), g.randf_range(0.45, 0.85))
	for i in 20:
		place.call("patch%d" % (i % 3), Vector3(g.randf_range(-22, 14), 0.05, g.randf_range(-7, 7)), [0.0, 90.0][i % 2] + g.randf_range(-2, 2), Vector2(g.randf_range(2.0, 4.5), g.randf_range(1.6, 3.4)), g.randf_range(0.3, 0.5))
	for i in 70:
		place.call("scuff%d" % (i % 3), Vector3(g.randf_range(-22, 14), 0.05, g.randf_range(-7.5, 7.5)), g.randf_range(0, 360), Vector2.ONE * g.randf_range(0.8, 2.6), g.randf_range(0.3, 0.6))

func _dressing() -> void:
	_grunge()
	# low haze hugging the deck, so fog is thick at the ankles and clear at height
	var hz := FogVolume.new()
	hz.size = Vector3(60, 2.2, 46)
	hz.position = Vector3(-4, 1.0, -8)
	var hm := FogMaterial.new()
	hm.density = 0.022
	hm.albedo = Color(0.8, 0.88, 1.0)
	hm.edge_fade = 0.6
	hm.height_falloff = 1.5
	hz.material = hm
	add_child(hz)
	# neon tubing tracing the shop fronts and upper container edges
	var ncol := ["cyan", "magenta", "amber", "green", "magenta", "cyan"]
	var xs := [-7.2, -13.5, -19.8]
	for i in xs.size():
		var x: float = xs[i]
		kit("neon_" + ncol[i], Vector3(x - 1.0, 2.72, -8.0), 0)
		kit("neon_" + ncol[i + 3], Vector3(x + 0.6, 5.3 + (i % 2) * 2.59, -8.0), 0)
		omni(Vector3(x - 1.0, 2.7, -7.5), [Color(0.1, 0.9, 1.0), Color(1.0, 0.15, 0.7), Color(1.0, 0.6, 0.15)][i], 1.6, 5.0, false, 1.5)
	kit("neon_green", Vector3(-3.82, 3.0, -17.0), 90)
	kit("neon_red", Vector3(-3.82, 3.0, -27.0), 90)
	kit("neon_amber", Vector3(-3.82, 8.2, -22.0), 90)
	omni(Vector3(-3.2, 3.0, -17.0), Color(0.2, 1.0, 0.4), 1.8, 6.0, false, 1.5)
	omni(Vector3(-3.2, 3.0, -27.0), Color(1.0, 0.12, 0.1), 1.8, 6.0, false, 1.5)
	# festoon strings over the shop fronts and across the branch street
	kit("festoon_warm", Vector3(-17.0, 4.5, -6.4), 0)
	kit("festoon_warm", Vector3(-7.0, 4.5, -6.2), 4)
	kit("festoon_cool", Vector3(-11.0, 5.2, -2.5), 32)
	kit("festoon_warm", Vector3(2.0, 5.4, -12.5), 0)
	kit("festoon_cool", Vector3(2.0, 5.8, -20.5), 3)
	kit("festoon_warm", Vector3(2.0, 5.2, -27.5), -3)
	for p in [Vector3(-17.0, 3.6, -6.4), Vector3(-7.0, 3.6, -6.2), Vector3(2.0, 4.4, -12.5), Vector3(2.0, 4.3, -27.5)]:
		omni(p, Color(1.0, 0.7, 0.36), 2.2, 9.0, false, 1.0)
	omni(Vector3(-11.0, 4.2, -2.5), Color(0.3, 0.85, 1.0), 1.6, 8.0, false, 1.0)
	omni(Vector3(2.0, 4.8, -20.5), Color(0.3, 0.85, 1.0), 2.0, 9.0, false, 1.0)
	# vending machines, crates, gas racks along the fronts
	for v in [["vending_a", Vector3(-10.4, 0.02, -7.5), 0.0, Color(0.85, 0.92, 1.0)], ["vending_b", Vector3(-16.7, 0.02, -7.5), 0.0, Color(1.0, 0.62, 0.25)], ["vending_a", Vector3(9.3, 0.02, -7.3), -8.0, Color(0.85, 0.92, 1.0)], ["vending_b", Vector3(-3.45, 0.02, -19.6), 90.0, Color(1.0, 0.62, 0.25)]]:
		kit(v[0], v[1], v[2])
		var f := Vector3(sin(deg_to_rad(v[2])), 0, cos(deg_to_rad(v[2])))
		omni(v[1] + f * 0.9 + Vector3(0, 1.2, 0), v[3], 1.5, 4.5, false, 0.8)
	kit("crate_stack", Vector3(-9.1, 0.02, -7.35), 0)
	kit("crate_stack", Vector3(-15.3, 0.02, -7.3), 8)
	kit("crate_stack", Vector3(-21.9, 0.02, -7.2), 178)
	kit("crate_stack", Vector3(7.2, 0.02, -13.2), 92)
	kit("gas_rack", Vector3(-3.55, 0.02, -12.4), 90)
	kit("gas_rack", Vector3(14.2, 0.02, -7.3), 0)
	kit("ground_cables", Vector3(-12.0, 0.02, -5.6), 14)
	kit("ground_cables", Vector3(4.6, 0.02, 5.6), -8)
	kit("ground_cables", Vector3(2.4, 0.02, -15.0), 84)
	kit("ground_cables", Vector3(-19.0, 0.02, 5.4), 6)
	# lit windows on the warehouse bays, masts on the roofs
	for z in [-19.6, -24.4]:
		kit("window_lit", Vector3(-3.86, 6.4, z), 90)
	kit("window_lit", Vector3(-3.86, 6.4, -31.0), 90)
	kit("mast", Vector3(-7.2, 10.38, -9.3), 0)
	kit("mast", Vector3(-19.8, 10.38, -9.3), 70)
	kit("mast", Vector3(-12.8, 18.15, -12.2), 30)
	kit("mast", Vector3(11.2, 7.79, -11.6), 110)
	# amber route markers along the plant lane, rubbish in the corners
	for ix in range(-5, 4):
		for z in [-4.35, 4.35]:
			if (ix + (1 if z > 0 else 0)) % 2 == 0:
				kit("beacon_post", Vector3(ix * 4.0 + 1.0, 0.02, z), 0)
	for l in [[Vector3(-5.0, 0.02, -7.3), 20.0], [Vector3(-12.2, 0.02, -7.5), 200.0], [Vector3(-23.0, 0.02, -6.6), 70.0], [Vector3(-1.2, 0.02, -9.6), 130.0], [Vector3(7.4, 0.02, -8.6), 310.0], [Vector3(13.0, 0.02, 6.9), 45.0], [Vector3(-9.0, 0.02, 7.2), 160.0], [Vector3(6.8, 0.02, -24.0), 95.0]]:
		kit("litter", l[0], l[1])
	# steam off the vent, a drain and the noodle stall
	_steam(Vector3(-10.4, 2.6, -8.6), Color(1.0, 0.92, 0.85), 22)
	_steam(Vector3(-9.0, 0.1, 5.6))
	_steam(Vector3(6.0, 0.1, -11.0))
	_steam(Vector3(-18.0, 0.1, 6.0), Color(0.8, 0.86, 0.95), 20)

func _overhead() -> void:
	# catwalk bridge over the branch street mouth, beams and cables: the layer above the play plane
	for i in 3:
		kit("catwalk_4", Vector3(-2 + i * 4.0, 8.0, -7.0), 0)
	kit("beam_8", Vector3(2.0, 7.6, -6.9), 0)
	kit("cable_span", Vector3(2.0, 8.6, -5.0), 8)
	kit("cable_span", Vector3(-10.0, 9.4, -3.0), 80)
	kit("cable_span", Vector3(1.0, 9.0, -16.0), 5)
	signboard("arrow", Vector3(2.0, 6.7, -6.7), 0, 0.7)
	signboard("quay9", Vector3(2.0, 9.6, -6.4), 0, 0.8)
	kit("billboard_frame", Vector3(-12.5, 12.98, -12.0), 0)

func _key_lights() -> void:
	# yard floodlight towers behind the blocks: back light that rakes the wet deck and cuts shafts through the rain
	kit("flood_tower", Vector3(-30.0, 0, -22.0), 50)
	var k := spot(Vector3(-29.5, 22.0, -21.5), Vector3(-2.0, 0, -1.0), Color(0.3, 0.9, 0.85), 16.0, 80.0, 24.0, true, 0.5)
	k.shadow_blur = 2.0
	k.spot_angle_attenuation = 2.2
	kit("flood_tower", Vector3(22.0, 0, -36.0), -30)
	spot(Vector3(21.7, 22.0, -35.6), Vector3(3.0, 0, -12.0), Color(1.0, 0.82, 0.62), 45.0, 70.0, 22.0, true, 0.9)
	# work floods on the gantry: hard light across the junction so structure throws graphic shadows on the deck
	var f1 := spot(Vector3(4.5, 8.6, -8.6), Vector3(-2.0, 0, 0.5), Color(1.0, 0.6, 0.22), 30.0, 22.0, 30.0, true, 0.12)
	f1.shadow_blur = 0.4; f1.spot_angle_attenuation = 1.2
	var f2 := spot(Vector3(-1.5, 8.6, -8.6), Vector3(3.5, 0, 3.0), Color(0.15, 0.85, 0.75), 9.0, 22.0, 34.0, true, 0.1)
	f2.shadow_blur = 0.4; f2.spot_angle_attenuation = 1.2
	# low cool back light from the far side: rakes the wet deck toward the play camera so water reads as broad pale sheen
	var bk := spot(Vector3(-16.0, 7.0, -30.0), Vector3(0.0, 0.0, 0.0), Color(0.62, 0.78, 1.0), 26.0, 60.0, 30.0, true, 0.6)
	bk.shadow_blur = 1.0; bk.spot_angle_attenuation = 0.8; bk.spot_attenuation = 0.6
	var rp := ReflectionProbe.new()
	rp.size = Vector3(46, 24, 30)
	rp.position = Vector3(-4, 6, -2)
	rp.origin_offset = Vector3(0, -4.2, 2)
	rp.box_projection = true
	rp.interior = false
	rp.update_mode = ReflectionProbe.UPDATE_ONCE
	rp.intensity = 1.0
	rp.ambient_mode = ReflectionProbe.AMBIENT_DISABLED
	rp.max_distance = 120.0
	# The probe corrupts frames on the software Vulkan device used for captures, so it is opt-in until checked on a GPU.
	if Capture.args.has("probe"): add_child(rp)

func _skyline() -> void:
	kit("crane_gantry", Vector3(-60.0, -9.0, -110.0), 35)
	kit("crane_gantry", Vector3(30.0, -9.0, -150.0), 80)
	kit("crane_gantry", Vector3(-150.0, -9.0, -60.0), 10)
	for p in [Vector3(-60, 40, -110), Vector3(30, 40, -150), Vector3(-150, 40, -60)]:
		omni(p, Color(1.0, 0.85, 0.7), 30.0, 60.0, false, 5.0)
	# distant container walls
	for i in 10:
		_stack(Vector3(-40.0 + i * 6.3, 0, -40.0 - (i % 3) * 3.0), 0, 5 + (i * 7 % 5))
	for i in 8:
		_stack(Vector3(14.0 + (i % 4) * 2.8, 0, -34.0 - (i / 4) * 6.4), 90, 4 + (i % 3))

func _rain() -> void:
	var p := GPUParticles3D.new()
	p.amount = 9000
	p.lifetime = 1.1
	p.preprocess = 2.0
	p.visibility_aabb = AABB(Vector3(-40, -15, -40), Vector3(80, 45, 80))
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(34, 0.5, 34)
	pm.direction = Vector3(0.12, -1, 0.05)
	pm.spread = 2.0
	pm.initial_velocity_min = 19.0
	pm.initial_velocity_max = 24.0
	pm.gravity = Vector3(0, -9.8, 0)
	pm.scale_min = 0.4
	pm.scale_max = 1.3
	p.process_material = pm
	var q := QuadMesh.new()
	q.size = Vector2(0.008, 0.46)
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.albedo_color = Color(0.8, 0.88, 1.0, 0.1)
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.billboard_keep_scale = true
	m.vertex_color_use_as_albedo = false
	m.distance_fade_mode = BaseMaterial3D.DISTANCE_FADE_PIXEL_ALPHA
	m.distance_fade_min_distance = 5.0; m.distance_fade_max_distance = 11.0
	q.material = m
	p.draw_pass_1 = q
	p.transform_align = GPUParticles3D.TRANSFORM_ALIGN_Y_TO_VELOCITY
	p.position = Vector3(-2, 22, 2)
	p.fixed_fps = 60
	add_child(p)
	actors["rain"] = p
	if Capture.args.has("norain"): p.visible = false
	# splashes: short-lived specks kicked up off the deck
	var sp := GPUParticles3D.new()
	sp.amount = 1600
	sp.lifetime = 0.22
	sp.preprocess = 1.0
	sp.visibility_aabb = AABB(Vector3(-30, -1, -30), Vector3(60, 3, 60))
	var sm := ParticleProcessMaterial.new()
	sm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	sm.emission_box_extents = Vector3(24, 0.0, 14)
	sm.direction = Vector3(0, 1, 0)
	sm.spread = 55.0
	sm.initial_velocity_min = 0.6
	sm.initial_velocity_max = 1.6
	sm.gravity = Vector3(0, -9.8, 0)
	sm.scale_min = 0.5; sm.scale_max = 1.4
	sp.process_material = sm
	var sq := QuadMesh.new()
	sq.size = Vector2(0.035, 0.035)
	var smat := StandardMaterial3D.new()
	smat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	smat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	smat.albedo_color = Color(0.85, 0.92, 1.0, 0.22)
	smat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	sq.material = smat
	sp.draw_pass_1 = sq
	sp.position = Vector3(-4, 0.04, -1)
	sp.fixed_fps = 60
	if Capture.args.has("splash"): add_child(sp)  # specks read as hanging squares; off until they are rings on the ground

func _actors() -> void:
	if ResourceLoader.exists(GEN % "char_lasher"):
		var m := kit("char_lasher", Vector3(-3.4, 0, -1.6), 55)
		actors["machine"] = m
		spot(Vector3(-6.5, 7.5, 2.5), Vector3(-3.4, 1.0, -1.6), Color(1.0, 0.86, 0.68), 14.0, 16.0, 26.0, true, 0.25).spot_angle_attenuation = 2.0
		spot(Vector3(-1.0, 6.5, -7.0), Vector3(-3.4, 1.2, -1.6), Color(0.3, 0.85, 1.0), 22.0, 15.0, 24.0, false, 0.3).spot_angle_attenuation = 2.0
		omni(Vector3(-3.0, 1.55, -1.0), Color(1.0, 0.12, 0.08), 0.8, 2.5, false, 0.6)
	if ResourceLoader.exists(GEN % "char_fitter"):
		var f := kit("char_fitter", Vector3(2.6, 0, 1.4), -65)
		actors["player"] = f
		spot(Vector3(5.5, 6.5, 5.0), Vector3(2.6, 1.0, 1.4), Color(1.0, 0.88, 0.72), 12.0, 13.0, 24.0, true, 0.25).spot_angle_attenuation = 2.0
		spot(Vector3(0.5, 5.5, -3.0), Vector3(2.6, 1.2, 1.4), Color(0.35, 0.8, 1.0), 18.0, 12.0, 22.0, false, 0.3).spot_angle_attenuation = 2.0

func _retint(root: Node, from_lo: float, from_hi: float, to: Color) -> void:
	# colour test only: gives one body its own copies of the paints whose hue lies in a range, in a new colour
	if root is MeshInstance3D:
		for i in root.get_surface_override_material_count():
			var m: Material = root.get_surface_override_material(i)
			if m == null: m = root.mesh.surface_get_material(i)
			if m is ShaderMaterial:
				var t = m.get_shader_parameter("tint")
				if t is Color and t.s > 0.45 and t.h >= from_lo and t.h <= from_hi:
					var d: ShaderMaterial = m.duplicate()
					d.set_shader_parameter("tint", to)
					root.set_surface_override_material(i, d)
	for c in root.get_children(): _retint(c, from_lo, from_hi, to)

func _faction_test() -> void:
	var f: String = Capture.args.get("faction", "")
	if f == "b":      # machines take the orange, player goes pale with warm accents left alone
		_retint(actors["machine"], 0.1, 0.2, Color(0.85, 0.3, 0.06))
		_retint(actors["player"], 0.0, 0.1, Color(0.72, 0.74, 0.7))
	elif f == "c":    # player in yellow-green, machines stay utility yellow
		_retint(actors["player"], 0.0, 0.1, Color(0.62, 0.78, 0.12))

func _camera() -> void:
	cam = Camera3D.new()
	add_child(cam)
	cam.current = true
	attrs = CameraAttributesPractical.new()
	attrs.dof_blur_far_enabled = true
	attrs.dof_blur_near_enabled = true
	attrs.dof_blur_amount = 0.07
	cam.attributes = attrs

const FOG_BASE := 0.0055
const SHOTS := {
	"establish": {"target": Vector3(-5.0, 1.5, -3.5), "yaw": 32.0, "pitch": 42.0, "dist": 42.0, "fov": 27.0},
	"duel": {"target": Vector3(-0.6, 0.8, -0.2), "yaw": 24.0, "pitch": 36.0, "dist": 21.0, "fov": 24.0, "fog": 1.3},
	"shops": {"target": Vector3(-12.6, 2.6, -7.6), "yaw": 38.0, "pitch": 11.0, "dist": 17.0, "fov": 36.0, "fog": 0.7},
	"edge": {"target": Vector3(3.0, -1.2, 6.5), "yaw": -34.0, "pitch": 33.0, "dist": 30.0, "fov": 30.0},
	"street": {"target": Vector3(2.0, 3.0, -16.0), "yaw": 8.0, "pitch": 18.0, "dist": 30.0, "fov": 32.0, "fog": 0.7},
}

func _modules_in_frame() -> int:
	var seen := {}
	for c in get_children():
		if c is Node3D and c.has_meta("module") and cam.is_position_in_frustum(c.global_position + Vector3(0, 0.5, 0)):
			seen[c.get_meta("module")] = true
	return seen.size()

func get_shots() -> Dictionary:
	return SHOTS

func _place_cam(target: Vector3, yaw: float, pitch: float, dist: float, fov: float) -> void:
	var y := deg_to_rad(yaw); var p := deg_to_rad(pitch)
	var dir := Vector3(sin(y) * cos(p), sin(p), cos(y) * cos(p))
	cam.position = target + dir * dist
	cam.look_at(target)
	cam.fov = fov
	cam.near = 0.5; cam.far = 600.0
	attrs.dof_blur_far_distance = dist + 14.0
	attrs.dof_blur_far_transition = 30.0
	attrs.dof_blur_near_distance = maxf(1.0, dist - 14.0)
	attrs.dof_blur_near_transition = 8.0

func apply_shot(n: String) -> void:
	var s: Dictionary = SHOTS[n]
	_place_cam(s["target"], s["yaw"], s["pitch"], s["dist"], s["fov"])
	env.volumetric_fog_density = FOG_BASE * float(s.get("fog", 1.0))

func clip_tick(_n: String, f: int) -> void:
	var t := f / 600.0
	var e := t * t * (3.0 - 2.0 * t)
	_place_cam(Vector3(-6.0 + 9.0 * e, 0.6, -1.0 + 0.6 * sin(t * PI)), 52.0 - 26.0 * e, 44.0 - 4.0 * e, 44.0 - 8.0 * e, 26.0)
