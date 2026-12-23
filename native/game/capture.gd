extends Node
## Capture harness. Driven by command-line user args (after "--"):
##   --lookdev=res://path.glb   render 4 angles of one asset under standard lights
##   --stills                    render every still shot the scene declares
##   --shot=NAME                 only that still
##   --clip=NAME --frames=N      fly the named clip camera for N frames (use with --write-movie)
##   --out=DIR                   output directory (absolute or user-relative), default res://out
##   --warm=N                    frames to settle temporal effects before a still (default 24)
## Scenes opt in by exposing get_shots() -> Dictionary and apply_shot(name, cam) / clip_tick(name, frame, cam).

var args := {}
var out_dir := "res://out"
var warm := 24
var active := false

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		var s := a.trim_prefix("--")
		var kv := s.split("=", true, 1)
		args[kv[0]] = kv[1] if kv.size() > 1 else "1"
	if args.is_empty():
		return
	active = true
	out_dir = args.get("out", out_dir)
	warm = int(args.get("warm", warm))
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(out_dir))
	print("CAPTURE method=", RenderingServer.get_current_rendering_method(), " driver=", RenderingServer.get_current_rendering_driver_name(), " adapter=", RenderingServer.get_video_adapter_name(), " size=", get_window().size)
	if RenderingServer.get_current_rendering_method() != "forward_plus":
		push_error("CAPTURE refused: renderer is not forward_plus")
		get_tree().quit(3)
		return
	_run.call_deferred()

func _run() -> void:
	if args.has("lookdev"):
		await _lookdev(args["lookdev"])
	elif args.has("clip"):
		await _clip(args["clip"], int(args.get("frames", "600")))
	else:
		await _stills()
	get_tree().quit(0)

func _scene() -> Node:
	if args.has("scene"):
		var cur := get_tree().current_scene
		if cur == null or cur.scene_file_path != args["scene"]:
			get_tree().change_scene_to_file(args["scene"])
			await get_tree().process_frame
			await get_tree().process_frame
	return get_tree().current_scene

func _save(name: String) -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	var p := ProjectSettings.globalize_path(out_dir.path_join(name + ".png"))
	var err := img.save_png(p)
	print("CAPTURE wrote ", p, " err=", err, " ", img.get_width(), "x", img.get_height())

func _stills() -> void:
	var sc := await _scene()
	if not sc.has_method("get_shots"):
		push_error("scene has no get_shots()"); get_tree().quit(4); return
	var shots: Dictionary = sc.get_shots()
	for n in shots.keys():
		if args.has("shot") and args["shot"] != n:
			continue
		sc.apply_shot(n)
		for i in warm:
			await get_tree().process_frame
		await _save(n)

func _clip(name: String, frames: int) -> void:
	var sc := await _scene()
	for f in frames:
		sc.clip_tick(name, f)
		await get_tree().process_frame

func _lookdev(path: String) -> void:
	var root := Node3D.new()
	get_tree().root.add_child(root)
	var cur := get_tree().current_scene
	if cur: cur.queue_free()
	var res = load(path)
	if res == null:
		push_error("lookdev: cannot load " + path); get_tree().quit(5); return
	var inst: Node3D = res.instantiate()
	root.add_child(inst)
	if inst.has_method("lookdev_pose"): inst.lookdev_pose()
	var n_set := Mat.apply_tree(inst)
	print("CAPTURE lookdev surfaces=", n_set, " unknown=", Mat.unknown)
	var aabb := _aabb(inst)
	var c := aabb.get_center()
	var r: float = maxf(aabb.size.length() * 0.5, 0.05)
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.035, 0.04, 0.05)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.25, 0.3, 0.4)
	env.ambient_light_energy = 0.6
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	env.ssao_enabled = true
	env.glow_enabled = true
	env.ssr_enabled = true
	var we := WorldEnvironment.new(); we.environment = env; root.add_child(we)
	var floor := MeshInstance3D.new()
	var pm := PlaneMesh.new(); pm.size = Vector2(r * 30, r * 30); floor.mesh = pm
	var fm := StandardMaterial3D.new(); fm.albedo_color = Color(0.08, 0.08, 0.09); fm.roughness = 0.6
	floor.material_override = fm; floor.position.y = aabb.position.y; root.add_child(floor)
	var key := DirectionalLight3D.new(); key.light_energy = 2.2; key.light_color = Color(1.0, 0.95, 0.88); key.shadow_enabled = true
	root.add_child(key); key.rotation_degrees = Vector3(-48, 35, 0)
	var rim := OmniLight3D.new(); rim.light_color = Color(0.2, 0.8, 1.0); rim.light_energy = 2.5; rim.omni_range = r * 8
	root.add_child(rim); rim.position = c + Vector3(-r * 1.8, r * 0.8, -r * 1.6)
	var fill := OmniLight3D.new(); fill.light_color = Color(1.0, 0.35, 0.15); fill.light_energy = 1.5; fill.omni_range = r * 8
	root.add_child(fill); fill.position = c + Vector3(r * 1.6, r * 0.3, -r * 1.2)
	var cam := Camera3D.new(); cam.fov = 30; root.add_child(cam); cam.current = true
	var base: String = String(args["lookdev"]).get_file().get_basename()
	var views := {"iso": Vector3(1, 0.95, 1), "front": Vector3(0.15, 0.25, 1), "side": Vector3(1, 0.3, 0.1), "back": Vector3(-0.8, 0.6, -1), "top": Vector3(0.01, 1, 0.2), "close": Vector3(0.7, 0.35, 0.7)}
	for v in views.keys():
		var d: Vector3 = views[v].normalized()
		var dist: float = r / tan(deg_to_rad(cam.fov * 0.5)) * (1.15 if v != "close" else 0.55)
		cam.position = c + d * dist
		cam.look_at(c)
		cam.near = maxf(0.01, dist * 0.02); cam.far = dist * 20
		for i in 6: await get_tree().process_frame
		await _save(base + "_" + v)

func _aabb(n: Node) -> AABB:
	var out := AABB(); var first := true
	for m in n.find_children("*", "VisualInstance3D", true, false) + [n]:
		if m is VisualInstance3D and not (m is Light3D):
			var a: AABB = m.global_transform * m.get_aabb()
			if first: out = a; first = false
			else: out = out.merge(a)
	return out
