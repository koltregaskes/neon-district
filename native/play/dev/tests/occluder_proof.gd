extends Node3D
## Rendered proof that the camera never loses the player behind scenery. The player stand-in is painted a
## flat marker colour and stood behind every occluder in turn. Each position is drawn twice, once as the game
## draws it and once with every occluder removed; the share of marker pixels that survive is the visible
## fraction. Environment: PLAY_OUT (directory), PLAY_MIN_VISIBLE (default 0.6).

const ARENA := "res://play/dev/arenas/grey.arena.json"

func _ready() -> void:
	_run.call_deferred()

func _count(img: Image) -> int:
	var n := 0
	for y in range(0, img.get_height(), 1):
		for x in range(0, img.get_width(), 1):
			var c := img.get_pixel(x, y)
			if c.r - c.g > 0.25 and c.b - c.g > 0.25:
				n += 1
	return n

func _run() -> void:
	var out_dir := OS.get_environment("PLAY_OUT")
	if out_dir != "":
		DirAccess.make_dir_recursive_absolute(out_dir)
	var min_visible := float(OS.get_environment("PLAY_MIN_VISIBLE")) if OS.has_environment("PLAY_MIN_VISIBLE") else 0.6
	var data := SimData.new()
	data.load_all()
	var arena := SimArena.new()
	arena.load_file(ARENA)
	var view: Node3D = (load(arena.scene) as PackedScene).instantiate()
	add_child(view)
	view.call("build", arena)
	var rig := PlayCameraRig.new()
	add_child(rig)
	rig.setup(data, arena)
	rig.shake_enabled = false
	var body: Node3D = (load(data.roster["fitter"]["scene"]) as PackedScene).instantiate()
	add_child(body)
	await get_tree().process_frame
	var marker := StandardMaterial3D.new()
	marker.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	marker.albedo_color = Color(1, 0, 1)
	var stack: Array[Node] = [body]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is MeshInstance3D:
			(n as MeshInstance3D).material_override = marker
			(n as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		for c in n.get_children():
			stack.append(c)
	var boxes: Array[Node3D] = []
	for i in arena.n_boxes:
		boxes.append(view.get_node(arena.box_names[i]) as Node3D)
	var away := rig.ground_forward()
	var right := rig.ground_right()
	var vp := get_viewport().get_visible_rect().size
	var results: Array = []
	var worst := 1.0
	var fails := 0
	var shot := 0
	for i in arena.n_boxes:
		var reach: float = absf(right.x) * arena.bhx[i] + absf(right.z) * arena.bhz[i]
		var depth: float = absf(away.x) * arena.bhx[i] + absf(away.z) * arena.bhz[i]
		for along: float in [-0.6, 0.0, 0.6]:
			for back: float in [0.7, 1.6]:
				var p: Vector3 = Vector3(arena.bx[i], 0, arena.bz[i]) + right * (reach * along) + away * (depth + back)
				if not arena.inside(p, 0.4):
					continue
				p = arena.resolve_circle(p, 0.4)
				body.position = p
				rig.snap(p)
				for k in 40:
					rig.update(1.0 / 60.0, p, p + Vector3(0, 1.2, 3), arena, false)
				if rig.occluding_count() == 0:
					continue          # nothing in the way from here, so nothing to prove
				view.call("set_cutout", rig.holes, rig.foci_n, rig.cut_radius, vp.x / vp.y, rig.cut)
				for b in boxes: b.visible = true
				for k in 3: await get_tree().process_frame
				await RenderingServer.frame_post_draw
				var a_img := get_viewport().get_texture().get_image()
				for b in boxes: b.visible = false
				for k in 3: await get_tree().process_frame
				await RenderingServer.frame_post_draw
				var b_img := get_viewport().get_texture().get_image()
				var na := _count(a_img); var nb := _count(b_img)
				var frac := float(na) / float(maxi(nb, 1))
				worst = minf(worst, frac)
				var ok := nb > 200 and frac >= min_visible
				if not ok: fails += 1
				results.append({"box": arena.box_names[i], "along": along, "back": back, "marker_pixels_drawn": na, "marker_pixels_unblocked": nb, "visible_fraction": snappedf(frac, 0.001), "pass": ok})
				print("OCCLUDER %-9s along=%+.1f back=%.1f visible=%.2f %s" % [arena.box_names[i], along, back, frac, "ok" if ok else "FAIL"])
				if out_dir != "" and along == 0.0 and back == 0.7:
					a_img.save_png(out_dir.path_join("occluder_%02d_%s.png" % [shot, arena.box_names[i]]))
					shot += 1
	for b in boxes: b.visible = true
	print("OCCLUDER cases=%d fails=%d worst_visible=%.2f minimum=%.2f %s" % [results.size(), fails, worst, min_visible, "PASS" if fails == 0 and results.size() >= arena.n_boxes else "FAIL"])
	if out_dir != "":
		var f := FileAccess.open(out_dir.path_join("occluder_proof.json"), FileAccess.WRITE)
		f.store_string(JSON.stringify({"cases": results, "worst_visible_fraction": worst, "minimum": min_visible, "fails": fails}, " "))
	get_tree().quit(0 if fails == 0 and results.size() >= arena.n_boxes else 1)
